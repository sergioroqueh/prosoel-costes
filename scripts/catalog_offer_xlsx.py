"""Private XLSX reader for R03B. No network, database or third-party dependency."""
import argparse
import datetime as dt
import hashlib
import io
import json
import math
import posixpath
import re
import sys
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

NS = '{http://schemas.openxmlformats.org/spreadsheetml/2006/main}'
REL = '{http://schemas.openxmlformats.org/officeDocument/2006/relationships}'
PKG = '{http://schemas.openxmlformats.org/package/2006/relationships}'
SHEETS = {'Histórico': ('history', 24, (15, 16), (3,)),
          'Condiciones': ('conditions', 10, (6, 7), (1,)),
          'Control PDF': ('control', 14, (1, 7), ())}
MAX_XLSX = 20 * 1024 * 1024
MAX_PDF = 100 * 1024 * 1024
MAX_XML = 80 * 1024 * 1024


def read_bytes(path, limit):
    with Path(path).open('rb') as f:
        data = f.read(limit + 1)
    if not data or len(data) > limit:
        raise ValueError('Archivo vacío o demasiado grande')
    return data


def date_iso(value):
    if value is None or value == '':
        return None
    if type(value) is int or (type(value) is float and value.is_integer()):
        if 61 <= value <= 100000:
            return (dt.date(1899, 12, 30) + dt.timedelta(days=int(value))).isoformat()
    if isinstance(value, str) and re.fullmatch(r'\d{4}-\d{2}-\d{2}', value):
        return dt.date.fromisoformat(value).isoformat()
    raise ValueError('Fecha no compatible con Excel 1900')


def parse_workbook(data):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        files = z.infolist()
        if len(files) > 2000 or sum(f.file_size for f in files) > MAX_XML:
            raise ValueError('XLSX descomprimido demasiado grande')
        if len({f.filename for f in files}) != len(files):
            raise ValueError('Entradas ZIP duplicadas')

        def xml(path):
            content = z.read(path)
            if re.search(br'<!\s*(DOCTYPE|ENTITY)', content.replace(b'\x00', b''), re.I):
                raise ValueError('DTD/entidades no permitidas')
            return ET.fromstring(content)

        book = xml('xl/workbook.xml')
        prop = book.find(NS + 'workbookPr')
        if prop is not None and prop.get('date1904', '0') not in ('0', 'false'):
            raise ValueError('Sistema de fechas distinto de 1900')
        relationships = {}
        for item in xml('xl/_rels/workbook.xml.rels').findall(PKG + 'Relationship'):
            if item.get('TargetMode') == 'External':
                continue
            target = item.get('Target', '')
            path = posixpath.normpath(target.lstrip('/') if target.startswith('/') else 'xl/' + target)
            if path.startswith('xl/') and item.get('Type', '').endswith('/worksheet'):
                relationships[item.get('Id')] = path
        shared = []
        if 'xl/sharedStrings.xml' in z.namelist():
            for si in xml('xl/sharedStrings.xml').findall(NS + 'si'):
                shared.append(''.join(n.text or '' for n in si.iter(NS + 't')))

        def value(cell):
            kind = cell.get('t', 'n')
            v = cell.find(NS + 'v')
            formula = cell.find(NS + 'f') is not None
            if kind == 'e' or (formula and (v is None or v.text is None)):
                raise ValueError('Error de celda o fórmula sin valor cacheado')
            if kind == 'inlineStr':
                return ''.join(t.text or '' for t in cell.iter(NS + 't'))
            if v is None or v.text is None:
                return None
            if kind == 's':
                i = int(v.text)
                if i < 0 or i >= len(shared):
                    raise ValueError('Índice de texto inválido')
                return shared[i]
            if kind in ('str', 'd'):
                return v.text
            if kind == 'n':
                n = float(v.text)
                if not math.isfinite(n):
                    raise ValueError('Número no finito')
                return int(n) if n.is_integer() else n
            raise ValueError('Tipo de celda no admitido')

        result = {}
        for sheet in book.findall(NS + 'sheets/' + NS + 'sheet'):
            name = sheet.get('name')
            if name not in SHEETS:
                continue
            key, width, dates, refs = SHEETS[name]
            if key in result or sheet.get(REL + 'id') not in relationships:
                raise ValueError('Hoja duplicada o relación inválida: ' + name)
            rows = {}
            for row in xml(relationships[sheet.get(REL + 'id')]).findall(NS + 'sheetData/' + NS + 'row'):
                rn = int(row.get('r', '0'))
                if rn < 4:
                    continue
                if rn > 10004 or rn in rows:
                    raise ValueError('Fila fuera de rango o duplicada')
                values, seen = [None] * width, set()
                for cell in row.findall(NS + 'c'):
                    addr = cell.get('r', '')
                    m = re.fullmatch(r'([A-Z]{1,3})([1-9]\d*)', addr)
                    if not m or int(m[2]) != rn or addr in seen:
                        raise ValueError('Dirección de celda inválida o duplicada')
                    seen.add(addr)
                    col = 0
                    for ch in m[1]:
                        col = col * 26 + ord(ch) - 64
                    try:
                        val = value(cell)
                        if col > width:
                            if val is not None and val != '':
                                raise ValueError('Columna adicional con contenido')
                            continue
                        if rn > 4 and col - 1 in refs and val not in (None, '') and not isinstance(val, str):
                            raise ValueError('Referencia no textual; no se reconstruyen ceros')
                        if rn > 4 and col - 1 in dates:
                            val = date_iso(val)
                        values[col - 1] = val
                    except (ValueError, IndexError, OverflowError) as e:
                        raise ValueError(f'{name}!{addr}: {e}') from e
                if any(v is not None and v != '' for v in values):
                    rows[rn] = values
            if not rows or min(rows) != 4 or len(rows) != max(rows) - 3:
                raise ValueError('Cabecera o filas discontinuas: ' + name)
            result[key] = [rows[n] for n in range(4, max(rows) + 1)]
        if set(result) != {s[0] for s in SHEETS.values()}:
            raise ValueError('Faltan hojas obligatorias')
        return result


def read_batch(xlsx, pdf, provider):
    x, p = read_bytes(xlsx, MAX_XLSX), read_bytes(pdf, MAX_PDF)
    if not x.startswith(b'PK\x03\x04') or not p.startswith(b'%PDF-'):
        raise ValueError('Firma de archivo no reconocida')
    provider = provider.strip()
    if not provider or len(provider) > 100:
        raise ValueError('Proveedor inválido')
    return {'provider': provider, 'filename': Path(xlsx).name,
            'sha256': hashlib.sha256(x).hexdigest(),
            'pdf_sha256': hashlib.sha256(p).hexdigest(), **parse_workbook(x)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('xlsx', type=Path)
    parser.add_argument('pdf', type=Path)
    parser.add_argument('--provider', default='ON-ELEC')
    args = parser.parse_args()
    try:
        json.dump(read_batch(args.xlsx, args.pdf, args.provider), sys.stdout,
                  ensure_ascii=True, allow_nan=False, separators=(',', ':'))
        sys.stdout.write('\n')
    except (ValueError, OSError, KeyError, zipfile.BadZipFile, ET.ParseError, RuntimeError) as exc:
        print('STOP: ' + str(exc), file=sys.stderr)
        return 2
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
