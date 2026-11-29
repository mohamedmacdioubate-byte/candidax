-- =====================================================================
-- CANDIDAX — Script 33 : agent « Conditions Guardian »
-- À exécuter APRÈS le script 32. Relançable sans danger.
-- Surveille chaque jour vos conditions et votre confidentialité et vous alerte (jamais de modification automatique :
-- seul le fondateur publie un texte). Contrôles :
--   1. un texte en vigueur existe pour chaque type ;
--   2. texte non relu depuis plus de 365 jours ;
--   3. utilisateurs n'ayant pas accepté la version en vigueur depuis plus de 7 jours ;
--   4. cohérence : moyen de paiement actif (Stripe, PayPal, Orange Money) ou IA active non mentionnés dans les textes ;
--   5. version publiée encore à l'état de « modèle à faire relire ».
-- Limite : ce sont des contrôles automatiques de mots-clés, pas une revue juridique.
-- =====================================================================
create or replace function public._agent_conditions_guardian() returns jsonb
language plpgsql security definer set search_path = public as $$
declare today text := to_char(now() at time zone 'utc', 'YYYY-MM-DD'); n int := 0; k text; d legal_documents; pend int; alltxt text; pm record; aiact boolean;
  procedure_dummy int;
begin
  foreach k in array array['terms','privacy'] loop
    select * into d from legal_documents where kind = k and published order by version desc limit 1;
    if not found then
      n := n + public._notify_founders('legal_guardian', '⚖️ Aucun texte « ' || case k when 'terms' then 'Conditions d''utilisation' else 'Confidentialité' end || ' » n''est publié.', 'legal', 'lg:missing:' || k || ':' || today); continue;
    end if;
    if d.published_at < now() - interval '365 days' then
      n := n + public._notify_founders('legal_guardian', '⚖️ ' || d.title || ' v' || d.version || ' n''a pas été relue depuis plus d''un an.', 'legal', 'lg:old:' || d.id); end if;
    if d.body ilike '%MODÈLE À FAIRE RELIRE%' then
      n := n + public._notify_founders('legal_guardian', '⚖️ ' || d.title || ' v' || d.version || ' est encore le modèle de départ : faites-la relire et publiez votre version.', 'legal', 'lg:template:' || d.id || ':' || to_char(now() at time zone 'utc', 'IYYY-IW')); end if;
    select count(*) into pend from profiles p where not exists (select 1 from legal_acceptances a where a.user_id = p.id and a.doc_id = d.id) and p.created_at < d.published_at;
    if pend > 0 and d.published_at < now() - interval '7 days' then
      n := n + public._notify_founders('legal_guardian', '⚖️ ' || pend || ' utilisateur(s) n''ont pas accepté ' || d.title || ' v' || d.version || ' (publiée il y a plus de 7 jours).', 'legal', 'lg:pending:' || d.id || ':' || to_char(now() at time zone 'utc', 'IYYY-IW')); end if;
  end loop;
  select string_agg(lower(body), ' ') into alltxt from (select distinct on (kind) body from legal_documents where published order by kind, version desc) x;
  alltxt := coalesce(alltxt, '');
  for pm in select id from payment_methods where enabled loop
    if (pm.id = 'stripe' and alltxt not like '%stripe%' and alltxt not like '%paiement%') or (pm.id = 'orange_money_manual' and alltxt not like '%orange%' and alltxt not like '%paiement%')
       or (pm.id = 'paypal' and alltxt not like '%paypal%' and alltxt not like '%paiement%') then
      n := n + public._notify_founders('legal_guardian', '⚖️ Le moyen de paiement « ' || pm.id || ' » est actif mais vos textes ne parlent pas de paiement.', 'legal', 'lg:pay:' || pm.id || ':' || to_char(now() at time zone 'utc', 'IYYY-IW'));
    end if;
  end loop;
  select exists (select 1 from ai_providers where role <> 'off') into aiact;
  if aiact and alltxt not like '%intelligence artificielle%' and alltxt not like '% ia %' then
    n := n + public._notify_founders('legal_guardian', '⚖️ Des fournisseurs d''IA sont actifs mais vos textes ne mentionnent pas l''intelligence artificielle.', 'legal', 'lg:ai:' || to_char(now() at time zone 'utc', 'IYYY-IW'));
  end if;
  return jsonb_build_object('alerts', n);
end $$;
revoke execute on function public._agent_conditions_guardian() from public, anon, authenticated;

create or replace function public.agents_daily_run()
returns jsonb language plpgsql security definer set search_path = public as $$
declare b jsonb := '{}'::jsonb; s jsonb := '{}'::jsonb; h jsonb := '{}'::jsonb; t timestamptz; late int := 0;
begin
  t := clock_timestamp();
  begin b := public._agent_billing(); perform public._agent_log('billing', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then b := jsonb_build_object('error', true); perform public._agent_log('billing', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin s := public._agent_scan(); perform public._agent_log('moderation', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then s := jsonb_build_object('error', true); perform public._agent_log('moderation', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin h := public._agent_ai_hub(); perform public._agent_log('ai_hub', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then h := jsonb_build_object('error', true); perform public._agent_log('ai_hub', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin perform public._agent_manual_payments(); perform public._agent_log('manual_payments', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then perform public._agent_log('manual_payments', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin perform public._agent_conditions_guardian(); perform public._agent_log('conditions_guardian', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then perform public._agent_log('conditions_guardian', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin
    delete from notifications where read and created_at < now() - interval '90 days';
    delete from client_errors where status in ('resolved','ignored','auto_fixed') and last_seen < now() - interval '60 days';
    perform public._agent_log('cleanup', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then perform public._agent_log('cleanup', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  -- Surveillance : alerte le fondateur si un agent a échoué à sa dernière exécution (une alerte par agent et par jour)
  begin
    insert into notifications(account_id, type, message, link, dedupe)
    select p.id, 'agent_status', left('❌ Agent « ' || r.agent || ' » en échec : ' || r.detail, 400), 'agents', 'agentfail:' || r.agent || ':' || to_char(now() at time zone 'utc', 'YYYY-MM-DD')
    from (select distinct on (agent) agent, ok, detail from agent_runs order by agent, at desc) r, profiles p
    where not r.ok and p.is_founder on conflict do nothing;
  exception when others then null; end;
  return jsonb_build_object('billing', b, 'moderation', s, 'ai_hub', h, 'at', now());
end $$;
revoke execute on function public.agents_daily_run() from public, anon, authenticated;
grant execute on function public.agents_daily_run() to service_role;

create or replace function public.founder_agent_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'agent', reg.agent, 'label', reg.label, 'expected_hours', reg.hours, 'schedule', reg.sched,
      'last_at', l.at, 'last_ok', l.ok, 'last_detail', l.detail, 'last_ms', l.ms,
      'last_ok_at', (select max(at) from agent_runs x where x.agent = reg.agent and x.ok),
      'runs', (select count(*) from agent_runs x where x.agent = reg.agent and x.at > now() - interval '7 days'),
      'fails', (select count(*) from agent_runs x where x.agent = reg.agent and not x.ok and x.at > now() - interval '7 days'))
      order by reg.ord)
    from (values
      (1, 'billing', 'Facturation', 26, 'chaque jour à 7 h UTC'),
      (2, 'moderation', 'Modération', 26, 'chaque jour à 7 h UTC'),
      (3, 'ai_hub', 'AI Hub (alertes)', 26, 'chaque jour à 7 h UTC'),
      (4, 'cleanup', 'Nettoyage', 26, 'chaque jour à 7 h UTC'),
      (5, 'webhooks', 'Webhooks (intégrations)', 26, 'chaque jour à 7 h UTC'),
      (6, 'digest', 'Résumé e-mail aux entreprises', 26, 'chaque jour à 7 h UTC'),
      (7, 'perf', 'Performances / Santé', 26, 'chaque jour à 7 h UTC'),
      (9, 'manual_payments', 'Paiements Orange Money (expirations)', 26, 'chaque jour à 7 h UTC'),
      (10, 'conditions_guardian', 'Conditions Guardian (textes légaux)', 26, 'chaque jour à 7 h UTC'),
      (8, 'weekly', 'Analyste hebdomadaire', 192, 'chaque lundi à 7 h UTC')) reg(ord, agent, label, hours, sched)
    left join lateral (select * from agent_runs x where x.agent = reg.agent order by at desc limit 1) l on true), '[]'::jsonb);
end $$;
revoke execute on function public.founder_agent_status() from public, anon;
grant execute on function public.founder_agent_status() to authenticated;
