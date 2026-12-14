-- Synthetic read-only tests of the exact snapshot revision formulas.
with fixtures(scenario,source,observation_id,commercial_identity,observation_date,source_eligible,fact) as (
 values
 ('base','purchase','1','commercial:1','2026-12-10'::date,true,'{"net":10,"description":"SYNTHETIC"}'::jsonb),
 ('base','purchase','2','commercial:1','2026-12-11'::date,true,'{"net":12}'::jsonb),
 ('reordered','purchase','2','commercial:1','2026-12-11'::date,true,'{"net":12}'::jsonb),
 ('reordered','purchase','1','commercial:1','2026-12-10'::date,true,'{"description":"SYNTHETIC","net":10}'::jsonb),
 ('price_change','purchase','1','commercial:1','2026-12-10'::date,true,'{"net":11,"description":"SYNTHETIC"}'::jsonb),
 ('price_change','purchase','2','commercial:1','2026-12-11'::date,true,'{"net":12}'::jsonb),
 ('blocked_change','purchase','1','commercial:1','2026-12-10'::date,true,'{"net":10,"description":"SYNTHETIC"}'::jsonb),
 ('blocked_change','purchase','2','commercial:1','2026-12-11'::date,false,'{"net":12}'::jsonb),
 ('new_row','purchase','1','commercial:1','2026-12-10'::date,true,'{"net":10,"description":"SYNTHETIC"}'::jsonb),
 ('new_row','purchase','2','commercial:1','2026-12-11'::date,true,'{"net":12}'::jsonb),
 ('new_row','purchase','3','commercial:1','2026-12-12'::date,false,'{"net":14}'::jsonb),
 ('undated','purchase','1','commercial:1',null::date,true,'{"net":10,"description":"SYNTHETIC"}'::jsonb),
 ('undated','purchase','2','commercial:1','2026-12-11'::date,true,'{"net":12}'::jsonb),
 ('offer','offer','1','commercial:1','2026-12-10'::date,true,'{"net":10,"description":"SYNTHETIC"}'::jsonb),
 ('offer_condition_a','offer','1','commercial:1','2026-12-10'::date,true,'{"net":10,"condition_revision":"A"}'::jsonb),
 ('offer_condition_b','offer','1','commercial:1','2026-12-10'::date,true,'{"net":10,"condition_revision":"B"}'::jsonb)
), revisions as (
 select fixtures.*,encode(sha256(convert_to(jsonb_build_array(source,observation_id,commercial_identity,observation_date,source_eligible,fact)::text,'UTF8')),'hex') fact_revision from fixtures
), identity_revisions as (
 select scenario,source,commercial_identity,encode(sha256(convert_to(jsonb_agg(jsonb_build_array(observation_id,fact_revision) order by observation_id)::text,'UTF8')),'hex') identity_revision from revisions group by scenario,source,commercial_identity
), results as (
 select r.*,i.identity_revision from revisions r join identity_revisions i using(scenario,source,commercial_identity)
), comparisons as (
 select test_name,(case when expect_same then a.fact_revision=b.fact_revision else a.fact_revision<>b.fact_revision end)
 and (case when expect_identity_same then a.identity_revision=b.identity_revision else a.identity_revision<>b.identity_revision end) passed
 from (values
 ('canonical key order and row order','base','reordered','1',true,true),
 ('price modification invalidates','base','price_change','1',false,false),
 ('unmodified sibling still invalidates identity','base','price_change','2',true,false),
 ('blocked eligibility invalidates','base','blocked_change','2',false,false),
 ('newer blocked row invalidates identity','base','new_row','1',true,false),
 ('undated change invalidates','base','undated','1',false,false),
 ('source is part of revision','base','offer','1',false,false),
 ('new commercial conditions invalidate','offer_condition_a','offer_condition_b','1',false,false)
 ) x(test_name,scenario_a,scenario_b,observation_id,expect_same,expect_identity_same)
 join results a on a.scenario=x.scenario_a and a.observation_id=x.observation_id
 join results b on b.scenario=x.scenario_b and b.observation_id=x.observation_id
)
select count(*) cases,count(*) filter(where passed) passed,coalesce(array_agg(test_name) filter(where not passed),array[]::text[]) failures from comparisons;
