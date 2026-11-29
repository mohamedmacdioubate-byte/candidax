-- ============================================================
-- CANDIDAX — Script 28 : statut réel des agents (dernière exécution, échecs, retards)
-- À exécuter après le script 27. Idempotent.
-- ============================================================
create table if not exists agent_runs (
  id bigserial primary key,
  agent text not null,
  at timestamptz not null default now(),
  ok boolean not null,
  ms int not null default 0,
  detail text not null default ''
);
create index if not exists agent_runs_idx on agent_runs(agent, at desc);
alter table agent_runs enable row level security;
revoke all on agent_runs from anon, authenticated;

create or replace function public._agent_log(p_agent text, p_ok boolean, p_ms int, p_detail text) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into agent_runs(agent, ok, ms, detail) values (left(p_agent, 40), coalesce(p_ok, false), least(greatest(coalesce(p_ms, 0), 0), 3600000), left(coalesce(p_detail, ''), 300));
  delete from agent_runs where at < now() - interval '60 days';
end $$;
revoke all on function public._agent_log(text, boolean, int, text) from public, anon, authenticated;

create or replace function public.agent_log(p_agent text, p_ok boolean, p_ms int, p_detail text) returns void
language sql security definer set search_path = public as $$ select public._agent_log(p_agent, p_ok, p_ms, p_detail) $$;
revoke all on function public.agent_log(text, boolean, int, text) from public, anon, authenticated;
grant execute on function public.agent_log(text, boolean, int, text) to service_role;

-- Les agents SQL sont désormais isolés : l'échec de l'un ne bloque pas les autres, et chaque exécution est enregistrée.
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

-- Tableau de bord fondateur : un état réel par agent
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
      (8, 'weekly', 'Analyste hebdomadaire', 192, 'chaque lundi à 7 h UTC')) reg(ord, agent, label, hours, sched)
    left join lateral (select * from agent_runs x where x.agent = reg.agent order by at desc limit 1) l on true), '[]'::jsonb);
end $$;
revoke execute on function public.founder_agent_status() from public, anon;
grant execute on function public.founder_agent_status() to authenticated;
