-- ============================================================
-- CANDIDAX — Script 25 : agent « AI Hub » + consommation IA par fonctionnalité
-- À exécuter après les scripts 23 et 24. Idempotent.
-- ============================================================

-- Agent quotidien : alerte le fondateur (notification dans l'app) si un fournisseur est bloqué,
-- proche de son plafond du jour, ou si plus aucune IA n'est disponible.
create or replace function public._agent_ai_hub() returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; d text := to_char(now() at time zone 'utc', 'YYYY-MM-DD'); alerts int := 0; usable int := 0; used int; n int; cap int;
begin
  for r in select * from ai_providers where role <> 'off' order by priority loop
    used := coalesce((select requests from ai_provider_usage where day = (now() at time zone 'utc')::date and provider = r.id), 0);
    -- plafond effectif : valeur du fondateur, sinon plafond gratuit par défaut (identique à api/_hub.js)
    cap := case when r.daily_limit > 0 then r.daily_limit when r.mode = 'paid_ok' then 0
               else case r.id when 'gemini' then 200 when 'groq' then 500 when 'mistral' then 500 when 'openrouter' then 50 else 0 end end;
    if r.blocked_until is not null and r.blocked_until > now() then
      insert into notifications(account_id, type, message, link, dedupe)
      select p.id, 'ai_hub', left('⛔ IA « ' || r.id || ' » bloquée : ' || coalesce(r.blocked_reason, 'erreur'), 400), 'aihub', 'aihub:blocked:' || r.id || ':' || d
      from profiles p where p.is_founder on conflict do nothing;
      get diagnostics n = row_count; alerts := alerts + n;
    else
      usable := usable + 1;
      if cap > 0 and used >= cap * 0.8 then
        insert into notifications(account_id, type, message, link, dedupe)
        select p.id, 'ai_hub', left('🟡 IA « ' || r.id || ' » : ' || used || ' / ' || cap || ' requêtes aujourd''hui (80 % du plafond).', 400), 'aihub', 'aihub:near:' || r.id || ':' || d
        from profiles p where p.is_founder on conflict do nothing;
        get diagnostics n = row_count; alerts := alerts + n;
      end if;
    end if;
  end loop;
  if usable = 0 then
    insert into notifications(account_id, type, message, link, dedupe)
    select p.id, 'ai_hub', '🚨 Aucune IA n''est disponible (tous les fournisseurs actifs sont bloqués ou désactivés).', 'aihub', 'aihub:none:' || d
    from profiles p where p.is_founder on conflict do nothing;
    get diagnostics n = row_count; alerts := alerts + n;
  end if;
  return jsonb_build_object('alerts', alerts, 'usable', usable);
end $$;
revoke execute on function public._agent_ai_hub() from public, anon, authenticated;

-- Même fonction qu'au script 16, avec l'agent AI Hub en plus (jamais bloquant)
create or replace function public.agents_daily_run()
returns jsonb language plpgsql security definer set search_path = public as $$
declare b jsonb; s jsonb; h jsonb := '{}'::jsonb;
begin
  b := public._agent_billing(); s := public._agent_scan();
  begin h := public._agent_ai_hub(); exception when others then h := jsonb_build_object('error', true); end;
  delete from notifications where read and created_at < now() - interval '90 days';
  delete from client_errors where status in ('resolved','ignored','auto_fixed') and last_seen < now() - interval '60 days';
  return jsonb_build_object('billing', b, 'moderation', s, 'ai_hub', h, 'at', now());
end $$;
revoke execute on function public.agents_daily_run() from public, anon, authenticated;
grant execute on function public.agents_daily_run() to service_role;

-- Consommation par fonctionnalité et par fournisseur (jetons uniquement)
create or replace function public.ai_hub_by_feature(p_days int default 30) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('feature', f, 'provider', pv, 'requests', c, 'tokens_in', ti, 'tokens_out', tout) order by c desc), '[]'::jsonb) from (
    select coalesce(nullif(feature, ''), 'inconnue') as f, coalesce(provider, '?') as pv, count(*)::int as c,
           coalesce(sum(input_tokens), 0) as ti, coalesce(sum(output_tokens), 0) as tout
    from ai_usage where created_at > now() - make_interval(days => least(greatest(p_days, 1), 90))
    group by 1, 2 order by c desc limit 60) t $$;
revoke execute on function public.ai_hub_by_feature(int) from public, anon, authenticated;
grant execute on function public.ai_hub_by_feature(int) to service_role;
