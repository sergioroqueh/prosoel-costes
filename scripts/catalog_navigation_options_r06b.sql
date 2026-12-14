-- R06B candidate: pilot-only browse values with types preserved. No price data.
begin;
create function private.catalog_navigation_options_v1(p_subcategory text,p_source text default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare answer jsonb;
begin
 if not private.catalog_offer_pilot_v1() then raise exception 'Catálogo: acceso denegado' using errcode='42501'; end if;
 if p_subcategory is null or p_subcategory not in ('downlight','panel','pantalla_estanca','campana','proyector','emergencia','magnetotermico','diferencial','combinado','energia','tubo_corrugado','tubo_rigido','fusible','contactor','bandeja','enchufe','conectividad','tierra')
 or (p_source is not null and p_source not in ('compra','oferta')) then raise exception 'Filtros inválidos' using errcode='22023'; end if;
 with options as (
 select browse_value,count(*)::integer candidate_count
 from private.catalog_review_candidates_v1
 where subcategory=p_subcategory and browse_value is not null and (p_source is null or source=p_source)
 group by browse_value order by browse_value limit 501
 )
 select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(o) order by browse_value),'[]'::jsonb),'truncated',count(*)>500,'estimate_ready',false)
 into answer from options o;
 if (answer->>'truncated')::boolean then
  answer:=jsonb_set(answer,'{items}',(select jsonb_agg(value order by ordinality) from jsonb_array_elements(answer->'items') with ordinality where ordinality<=500));
 end if;
 return answer;
end $$;
revoke all on function private.catalog_navigation_options_v1(text,text) from public,anon,authenticated;
grant execute on function private.catalog_navigation_options_v1(text,text) to authenticated;
create function public.catalog_navigation_options_v1(p_subcategory text,p_source text default null)
returns jsonb language sql stable security invoker set search_path='' as $$select private.catalog_navigation_options_v1(p_subcategory,p_source)$$;
revoke all on function public.catalog_navigation_options_v1(text,text) from public,anon,authenticated;
grant execute on function public.catalog_navigation_options_v1(text,text) to authenticated;
commit;
