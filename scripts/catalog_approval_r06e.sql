-- R06E candidate. Install only after R06B/R06D, verified backup and explicit release approval.
-- Both gates initially OFF. No client RPC may change them. No source modifications.
begin;
create table private.catalog_release_gate_v1 (
 singleton boolean primary key default true check(singleton),
 approvals_enabled boolean not null default false,
 ranges_enabled boolean not null default false,
 check(not ranges_enabled or approvals_enabled)
);
insert into private.catalog_release_gate_v1 default values;
alter table private.catalog_release_gate_v1 enable row level security;
revoke all on private.catalog_release_gate_v1 from public,anon,authenticated;

create table private.catalog_approval_events_v1 (
 id bigint generated always as identity primary key,
 source text not null check(source in ('purchase','offer')),
 observation_id text not null check(observation_id ~ '^[1-9][0-9]{0,18}$'),
 commercial_identity text not null,
 fact_revision text not null check(fact_revision ~ '^[0-9a-f]{64}$'),
 identity_revision text not null check(identity_revision ~ '^[0-9a-f]{64}$'),
 review_event_id bigint not null references private.catalog_review_events_v1(id),
 previous_event_id bigint references private.catalog_approval_events_v1(id),
 decision text not null check(decision in ('approved','revoked')),
 policy_version text not null default 'R06E-v1' check(policy_version='R06E-v1'),
 document text not null check(length(btrim(document)) between 1 and 500),
 locator text not null check(length(btrim(locator)) between 1 and 500),
 reason text not null check(length(btrim(reason)) between 1 and 2000),
 approver uuid not null,
 decided_at timestamptz not null default clock_timestamp()
);
create index catalog_approval_lookup_v1 on private.catalog_approval_events_v1(source,observation_id,id desc);
alter table private.catalog_approval_events_v1 enable row level security;
revoke all on private.catalog_approval_events_v1 from public,anon,authenticated;

-- Latest source version must be uniquely dated and current at time of approval.
-- Casefolded manufacturer/reference are only collision keys, never silently merge variants.
create function private.catalog_approval_get_v1(p_source text,p_id text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare o record;r record;a record;state text;g record;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 if coalesce(p_source,'') not in ('purchase','offer') or coalesce(p_id,'') !~ '^[1-9][0-9]{0,18}$' then raise exception 'Identidad inválida' using errcode='22023';end if;
 select * into o from private.catalog_review_observations_v1 where source=p_source and observation_id=p_id;
 if not found then raise exception 'Observación inexistente' using errcode='P0002';end if;
 select * into r from private.catalog_review_events_v1 where source=p_source and observation_id=p_id order by id desc limit 1;
 select * into a from private.catalog_approval_events_v1 where source=p_source and observation_id=p_id order by id desc limit 1;
 select * into g from private.catalog_release_gate_v1 where singleton;
 state:=case when a.id is null then 'pending' when a.decision='revoked' then 'revoked'
 when a.review_event_id is distinct from r.id or a.fact_revision is distinct from o.fact_revision or a.identity_revision is distinct from o.identity_revision
 or r.decision is distinct from 'reviewed' or o.source_eligible is distinct from true
 or not coalesce(private.catalog_review_evidence_shape_v1(r.evidence,'reviewed'),false)
 or o.observation_date is null or o.observation_date>(clock_timestamp() at time zone 'Europe/Madrid')::date
 or (o.source='offer' and (o.fact->>'valid_until' is null or (o.fact->>'valid_until')::date<(clock_timestamp() at time zone 'Europe/Madrid')::date))
 then 'stale' else 'approved' end;
 return jsonb_build_object('state',state,'latest_approval_id',coalesce(a.id,0)::text,'review_event_id',coalesce(r.id,0)::text,
 'fact_revision',o.fact_revision,'identity_revision',o.identity_revision,
 'approval_writes_enabled',coalesce(g.approvals_enabled,false),'ranges_enabled',coalesce(g.ranges_enabled,false),
 'last_decision',case when a.id is null then null else jsonb_build_object('decision',a.decision,'document',a.document,'locator',a.locator,'reason',a.reason,'decided_at',a.decided_at) end,
 'estimate_ready',false);
end $$;
revoke all on function private.catalog_approval_get_v1(text,text) from public,anon,authenticated;
grant execute on function private.catalog_approval_get_v1(text,text) to authenticated;
create function public.catalog_approval_get_v1(p_source text,p_id text) returns jsonb
language sql stable security invoker set search_path='' as $$select private.catalog_approval_get_v1(p_source,p_id)$$;
revoke all on function public.catalog_approval_get_v1(text,text) from public,anon,authenticated;
grant execute on function public.catalog_approval_get_v1(text,text) to authenticated;

create function private.catalog_approval_append_v1(p_source text,p_id text,p_fact_revision text,p_identity_revision text,p_review_event bigint,p_expected_approval bigint,p_decision text,p_document text,p_locator text,p_reason text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare o record;r record;a record;g record;new_id bigint;today date:=(clock_timestamp() at time zone 'Europe/Madrid')::date;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501';end if;
 select * into g from private.catalog_release_gate_v1 where singleton for share;
 -- Revocation remains possible for an existing approval even if new approvals are disabled.
 if p_decision='approved' and not coalesce(g.approvals_enabled,false) then raise exception 'Aprobación desactivada' using errcode='55000';end if;
 if coalesce(p_source,'') not in ('purchase','offer') or coalesce(p_id,'') !~ '^[1-9][0-9]{0,18}$'
 or coalesce(p_fact_revision,'') !~ '^[0-9a-f]{64}$' or coalesce(p_identity_revision,'') !~ '^[0-9a-f]{64}$'
 or p_review_event is null or p_review_event<=0 or p_expected_approval is null or p_expected_approval<0
 or coalesce(p_decision,'') not in ('approved','revoked')
 or coalesce(length(btrim(p_document)),0) not between 1 and 500 or coalesce(length(btrim(p_locator)),0) not between 1 and 500
 or coalesce(length(btrim(p_reason)),0) not between 1 and 2000 then raise exception 'Decisión inválida' using errcode='22023';end if;
 -- Same lock as the review writer. Review and approval of one observation cannot race.
 perform pg_advisory_xact_lock(hashtextextended('catalog-review-v1:'||p_source||':'||p_id,0));
 select * into o from private.catalog_review_observations_v1 where source=p_source and observation_id=p_id;
 if not found then raise exception 'Observación inexistente' using errcode='P0002';end if;
 select * into r from private.catalog_review_events_v1 where source=p_source and observation_id=p_id order by id desc limit 1;
 select * into a from private.catalog_approval_events_v1 where source=p_source and observation_id=p_id order by id desc limit 1;
 if o.fact_revision is distinct from p_fact_revision or o.identity_revision is distinct from p_identity_revision
 or r.id is distinct from p_review_event or coalesce(a.id,0)<>p_expected_approval then raise exception 'Evidencia modificada: recargar' using errcode='40001';end if;
 if p_decision='revoked' then
  if a.id is null or a.decision<>'approved' then raise exception 'No hay aprobación que revocar' using errcode='22023';end if;
 else
  if r.decision is distinct from 'reviewed' or r.fact_revision is distinct from o.fact_revision or r.identity_revision is distinct from o.identity_revision
  or not coalesce(private.catalog_review_evidence_shape_v1(r.evidence,'reviewed'),false)
  or o.source_eligible is distinct from true or o.observation_date is null or o.observation_date>today or o.commercial_identity is null
  or jsonb_typeof(o.fact->'net') is distinct from 'number' or (o.fact->>'net')::numeric<=0
  or (p_source='offer' and (r.evidence->>'unit' is distinct from o.fact->>'unit' or o.fact->>'valid_until' is null or (o.fact->>'valid_until')::date<today))
  then raise exception 'No existe revisión documental vigente y elegible' using errcode='22023';end if;
  if exists(select 1 from private.catalog_review_observations_v1 s where s.source=o.source and s.commercial_identity=o.commercial_identity and (s.observation_date is null or (s.observation_id<>o.observation_id and s.observation_date>=o.observation_date and s.observation_date<=today))) then raise exception 'No es una observación última inequívoca' using errcode='22023';end if;
  if not exists(select 1 from private.catalog_review_candidates_v1 c where c.subcategory=r.evidence->>'subcategory' and c.browse_value is not null and c.profile_state in ('incompleto','perfil_minimo_completo') and (case when c.source='compra' then 'purchase' else 'offer' end)=o.source and (case when c.source='compra' then 'commercial:'||c.id else c.id end)=o.commercial_identity) then raise exception 'Candidato no navegable o categoría discordante' using errcode='22023';end if;
 end if;
 insert into private.catalog_approval_events_v1(source,observation_id,commercial_identity,fact_revision,identity_revision,review_event_id,previous_event_id,decision,document,locator,reason,approver)
 values(o.source,o.observation_id,o.commercial_identity,o.fact_revision,o.identity_revision,r.id,a.id,p_decision,btrim(p_document),btrim(p_locator),btrim(p_reason),auth.uid()) returning id into new_id;
 return jsonb_build_object('approval_id',new_id::text,'decision',p_decision,'estimate_ready',false);
end $$;
revoke all on function private.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) from public,anon,authenticated;
grant execute on function private.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) to authenticated;
create function public.catalog_approval_append_v1(p_source text,p_id text,p_fact_revision text,p_identity_revision text,p_review_event bigint,p_expected_approval bigint,p_decision text,p_document text,p_locator text,p_reason text)
returns jsonb language sql security invoker set search_path='' as $$select private.catalog_approval_append_v1(p_source,p_id,p_fact_revision,p_identity_revision,p_review_event,p_expected_approval,p_decision,p_document,p_locator,p_reason)$$;
revoke all on function public.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) from public,anon,authenticated;
grant execute on function public.catalog_approval_append_v1(text,text,text,text,bigint,bigint,text,text,text,text) to authenticated;
commit;
