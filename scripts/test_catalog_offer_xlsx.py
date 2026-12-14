import hashlib
import tempfile
import unittest
import zipfile
from pathlib import Path
from xml.sax.saxutils import escape
from catalog_offer_xlsx import parse_workbook, read_batch

S = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
P = 'http://schemas.openxmlformats.org/package/2006/relationships'


def workbook(path, *, ref='00123', date='46000', mode='normal', date1904='0'):
    names = ['Histórico', 'Condiciones', 'Control PDF']
    if mode == 'missing': names.pop()
    book = f'<workbook xmlns="{S}" xmlns:r="{R}"><workbookPr date1904="{date1904}"/><sheets>' + ''.join(f'<sheet name="{n}" sheetId="{i}" r:id="rId{i}"/>' for i,n in enumerate(names,1)) + '</sheets></workbook>'
    rel = f'<Relationships xmlns="{P}">' + ''.join(f'<Relationship Id="rId{i}" Type="{R}/worksheet" Target="worksheets/sheet{i}.xml"/>' for i in range(1,len(names)+1)) + '</Relationships>'
    with zipfile.ZipFile(path, 'w') as z:
        z.writestr('xl/workbook.xml',book)
        z.writestr('xl/_rels/workbook.xml.rels',rel)
        z.writestr('xl/sharedStrings.xml', f'<sst xmlns="{S}"><si><r><t>00</t></r><r><t>123</t></r></si></sst>')
        for i in range(1,len(names)+1):
            header = '<row r="4"><c r="A4" t="inlineStr"><is><t>Cabecera</t></is></c></row>'
            body = ''
            if i==1:
                rn=6 if mode=='gap' else 5
                code = f'<c r="D{rn}" t="inlineStr"><is><t>{escape(ref)}</t></is></c>'
                if mode=='numeric_ref': code=f'<c r="D{rn}"><v>123</v></c>'
                if mode=='shared': code=f'<c r="D{rn}" t="s"><v>0</v></c>'
                f = '<f>1+1</f><v>2</v>'
                if mode=='uncached': f='<f>1+1</f><v/>'
                err = ' t="e"' if mode=='error' else ''
                if err: f='<v>#VALUE!</v>'
                extra = f'<c r="Y{rn}"><v>1</v></c>' if mode=='extra' else ''
                body=f'<row r="{rn}">{code}<c r="K{rn}"{err}>{f}</c><c r="P{rn}"><v>{date}</v></c>{extra}</row>'
            z.writestr(f'xl/worksheets/sheet{i}.xml',f'<worksheet xmlns="{S}"><sheetData>{header}{body}</sheetData></worksheet>')


class ReaderTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.x=Path(self.tmp.name)/'synthetic.xlsx';self.p=Path(self.tmp.name)/'synthetic.pdf';self.p.write_bytes(b'%PDF-1.4\n% synthetic\n%%EOF')
    def read(self, **kw):
        workbook(self.x,**kw);return read_batch(self.x,self.p,'TEST')
    def test_hashes(self):
        b=self.read();self.assertEqual(b['sha256'],hashlib.sha256(self.x.read_bytes()).hexdigest());self.assertEqual(b['pdf_sha256'],hashlib.sha256(self.p.read_bytes()).hexdigest())
    def test_reference_date_and_cache(self):
        r=self.read()['history'][1];self.assertEqual(r[3],'00123');self.assertEqual(r[10],2);self.assertEqual(r[15],'2025-12-09');self.assertIsNone(r[16]);self.assertEqual(len(r),24)
    def test_shared_rich_reference(self):self.assertEqual(self.read(mode='shared')['history'][1][3],'00123')
    def test_numeric_reference_rejected(self):
        with self.assertRaisesRegex(ValueError,'Referencia no textual'):self.read(mode='numeric_ref')
    def test_error_rejected(self):
        with self.assertRaisesRegex(ValueError,'Error de celda'):self.read(mode='error')
    def test_uncached_formula_rejected(self):
        with self.assertRaisesRegex(ValueError,'fórmula sin valor'):self.read(mode='uncached')
    def test_1904_rejected(self):
        with self.assertRaisesRegex(ValueError,'distinto de 1900'):self.read(date1904='1')
    def test_fake_leap_day_rejected(self):
        with self.assertRaisesRegex(ValueError,'Fecha no compatible'):self.read(date='60')
    def test_missing_sheet_rejected(self):
        with self.assertRaisesRegex(ValueError,'Faltan hojas'):self.read(mode='missing')
    def test_gap_rejected(self):
        with self.assertRaisesRegex(ValueError,'discontinuas'):self.read(mode='gap')
    def test_extra_column_rejected(self):
        with self.assertRaisesRegex(ValueError,'Columna adicional'):self.read(mode='extra')
    def test_pdf_signature_rejected(self):
        self.p.write_bytes(b'not pdf');
        with self.assertRaisesRegex(ValueError,'Firma'):self.read()

if __name__=='__main__':unittest.main()
