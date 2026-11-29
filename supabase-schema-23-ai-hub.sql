-- =====================================================================
-- CANDIDAX — Script 23 : AI Hub (Gemini, Groq, Mistral, OpenRouter, Ollama)
-- Les clés API sont stockées CHIFFRÉES (AES-256-GCM, secret AI_HUB_SECRET côté Vercel) et ne sont
-- lisibles que par le serveur (service_role). Aucun accès depuis le navigateur.
-- À exécuter après le script 22. Peut être relancé sans risque.
-- =====================================================================
create table if not exists ai_providers (
  id text primary key check (id in ('gemini','groq','mistral','openrouter','ollama')),
  role text not null default 'off' check (role in ('primary','secondary','fallback','off')),
  priority int not null default 50 check (priority between 0 and 99),
  model text not null default '' check (char_length(model) <= 80),
  base_url text not null default '' check (char_length(base_url) <= 300),
  key_enc text,
  key_last4 text,
  mode text not null default 'free' check (mode in ('free','paid_ok')),
  daily_limit int not null default 0 check (daily_limit >= 0),
  monthly_limit int not null default 0 check (monthly_limit >= 0),
  minute_limit int not null default 0 check (minute_limit >= 0),
  blocked_until timestamptz,
  blocked_reason text,
  paid_authorized_at timestamptz,
  paid_authorized_by uuid,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
alter table ai_providers enable row level security;
revoke all on ai_providers from anon, authenticated;

insert into ai_providers(id, role, priority, model, daily_limit, monthly_limit, minute_limit) values
  ('gemini','primary',1,'gemini-2.5-flash',200,5000,10),
  ('groq','secondary',2,'llama-3.3-70b-versatile',500,10000,20),
  ('mistral','fallback',3,'mistral-small-latest',500,10000,20),
  ('openrouter','fallback',4,'meta-llama/llama-3.3-70b-instruct:free',50,1000,10),
  ('ollama','off',5,'llama3.1',0,0,0)
on conflict (id) do nothing;

create table if not exists ai_provider_usage (
  day date not null,
  provider text not null references ai_providers(id) on delete cascade,
  requests int not null default 0,
  ok int not null default 0,
  errors int not null default 0,
  tokens_in bigint not null default 0,
  tokens_out bigint not null default 0,
  last_error text,
  last_error_at timestamptz,
  primary key (day, provider)
);
alter table ai_provider_usage enable row level security;
revoke all on ai_provider_usage from anon, authenticated;

create table if not exists ai_hub_events (
  id bigserial primary key,
  at timestamptz not null default now(),
  provider text,
  kind text not null check (kind in ('error','blocked','unblocked','fallback','config','paid_authorization','test')),
  message text not null,
  user_id uuid
);
create index if not exists ai_hub_events_at on ai_hub_events(at desc);
alter table ai_hub_events enable row level security;
revoke all on ai_hub_events from anon, authenticated;

-- Configuration complète (avec clés chiffrées) : serveur uniquement
create or replace function public.ai_hub_config() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(p) || jsonb_build_object(
    'today', coalesce((select to_jsonb(u) from ai_provider_usage u where u.provider = p.id and u.day = (now() at time zone 'utc')::date), '{}'::jsonb),
    'month_requests', coalesce((select sum(u.requests) from ai_provider_usage u where u.provider = p.id and date_trunc('month', u.day) = date_trunc('month', (now() at time zone 'utc')::date)), 0)
  ) order by p.priority, p.id), '[]'::jsonb) from ai_providers p $$;

create or replace function public.ai_hub_save(p_id text, p_patch jsonb, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare cur ai_providers%rowtype; msg text := '';
begin
  select * into cur from ai_providers where id = p_id;
  if not found then raise exception 'fournisseur_inconnu'; end if;
  if p_patch ? 'role' then
    if p_patch->>'role' not in ('primary','secondary','fallback','off') then raise exception 'role_invalide'; end if;
    cur.role := p_patch->>'role'; msg := msg || 'rôle=' || cur.role || ' ';
  end if;
  if p_patch ? 'priority' then cur.priority := least(greatest((p_patch->>'priority')::int, 0), 99); end if;
  if p_patch ? 'model' then
    if coalesce(p_patch->>'model','') !~ '^[A-Za-z0-9._:/\-]{1,80}$' then raise exception 'modele_invalide'; end if;
    cur.model := p_patch->>'model'; msg := msg || 'modèle=' || cur.model || ' ';
  end if;
  if p_patch ? 'base_url' then
    if coalesce(p_patch->>'base_url','') <> '' and (p_patch->>'base_url') !~ '^https://[A-Za-z0-9.-]+(:[0-9]{2,5})?(/[^\s]*)?$' then raise exception 'url_invalide'; end if;
    cur.base_url := coalesce(p_patch->>'base_url',''); msg := msg || 'url mise à jour ';
  end if;
  if p_patch ? 'daily_limit' then cur.daily_limit := least(greatest((p_patch->>'daily_limit')::int, 0), 100000000); end if;
  if p_patch ? 'monthly_limit' then cur.monthly_limit := least(greatest((p_patch->>'monthly_limit')::int, 0), 100000000); end if;
  if p_patch ? 'minute_limit' then cur.minute_limit := least(greatest((p_patch->>'minute_limit')::int, 0), 100000); end if;
  if p_patch ? 'key_enc' then
    cur.key_enc := nullif(p_patch->>'key_enc',''); cur.key_last4 := case when cur.key_enc is null then null else left(coalesce(p_patch->>'key_last4',''), 4) end;
    msg := msg || case when cur.key_enc is null then 'clé supprimée ' else 'clé remplacée ' end;
  end if;
  if p_patch ? 'mode' then
    if p_patch->>'mode' not in ('free','paid_ok') then raise exception 'mode_invalide'; end if;
    if p_patch->>'mode' = 'paid_ok' and cur.mode <> 'paid_ok' then
      cur.paid_authorized_at := now(); cur.paid_authorized_by := p_user;
      insert into ai_hub_events(provider, kind, message, user_id) values (p_id, 'paid_authorization', 'Usage payant AUTORISÉ explicitement par le fondateur', p_user);
    elsif p_patch->>'mode' = 'free' and cur.mode <> 'free' then
      cur.paid_authorized_at := null; cur.paid_authorized_by := null;
      insert into ai_hub_events(provider, kind, message, user_id) values (p_id, 'paid_authorization', 'Retour au mode gratuit (plafonds appliqués)', p_user);
    end if;
    cur.mode := p_patch->>'mode';
  end if;
  update ai_providers set role = cur.role, priority = cur.priority, model = cur.model, base_url = cur.base_url, key_enc = cur.key_enc,
    key_last4 = cur.key_last4, mode = cur.mode, daily_limit = cur.daily_limit, monthly_limit = cur.monthly_limit, minute_limit = cur.minute_limit,
    paid_authorized_at = cur.paid_authorized_at, paid_authorized_by = cur.paid_authorized_by, updated_at = now(), updated_by = p_user
  where id = p_id;
  insert into ai_hub_events(provider, kind, message, user_id) values (p_id, 'config', left(trim(msg), 300), p_user);
end $$;

-- Enregistre le résultat d'un appel : consommation, erreur, éventuel blocage
create or replace function public.ai_hub_record(p_provider text, p_ok boolean, p_in int, p_out int, p_error text,
                                                p_block_until timestamptz, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare d date := (now() at time zone 'utc')::date;
begin
  insert into ai_provider_usage(day, provider, requests, ok, errors, tokens_in, tokens_out, last_error, last_error_at)
  values (d, p_provider, 1, case when p_ok then 1 else 0 end, case when p_ok then 0 else 1 end, greatest(coalesce(p_in,0),0), greatest(coalesce(p_out,0),0),
          case when p_ok then null else left(p_error, 300) end, case when p_ok then null else now() end)
  on conflict (day, provider) do update set requests = ai_provider_usage.requests + 1,
    ok = ai_provider_usage.ok + excluded.ok, errors = ai_provider_usage.errors + excluded.errors,
    tokens_in = ai_provider_usage.tokens_in + excluded.tokens_in, tokens_out = ai_provider_usage.tokens_out + excluded.tokens_out,
    last_error = coalesce(excluded.last_error, ai_provider_usage.last_error), last_error_at = coalesce(excluded.last_error_at, ai_provider_usage.last_error_at);
  if not p_ok then
    insert into ai_hub_events(provider, kind, message) values (p_provider, 'error', left(coalesce(p_error,'Erreur'), 300));
  end if;
  if p_block_until is not null then
    update ai_providers set blocked_until = p_block_until, blocked_reason = left(p_reason, 200) where id = p_provider;
    insert into ai_hub_events(provider, kind, message) values (p_provider, 'blocked', left(coalesce(p_reason,'Bloqué'),200) || ' (jusqu''à ' || to_char(p_block_until at time zone 'utc','DD/MM HH24:MI') || ' UTC)');
  elsif p_ok then
    update ai_providers set blocked_until = null, blocked_reason = null where id = p_provider and blocked_until is not null and blocked_until <= now();
  end if;
  if random() < 0.02 then
    delete from ai_hub_events where at < now() - interval '30 days';
    delete from ai_provider_usage where day < (now() at time zone 'utc')::date - 90;
  end if;
end $$;

create or replace function public.ai_hub_event(p_provider text, p_kind text, p_message text, p_user uuid default null) returns void
language sql security definer set search_path = public as $$
  insert into ai_hub_events(provider, kind, message, user_id) values (p_provider, p_kind, left(p_message, 300), p_user) $$;

create or replace function public.ai_hub_unblock(p_provider text, p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update ai_providers set blocked_until = null, blocked_reason = null where id = p_provider;
  insert into ai_hub_events(provider, kind, message, user_id) values (p_provider, 'unblocked', 'Déblocage manuel par le fondateur', p_user);
end $$;

create or replace function public.ai_hub_stats(p_days int default 14) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'usage', coalesce((select jsonb_agg(to_jsonb(u) order by u.day desc, u.provider) from ai_provider_usage u
                       where u.day >= (now() at time zone 'utc')::date - least(greatest(p_days,1),90)), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(to_jsonb(e) - 'user_id' order by e.at desc) from (select * from ai_hub_events order by at desc limit 60) e), '[]'::jsonb)) $$;

revoke execute on function public.ai_hub_config(), public.ai_hub_save(text,jsonb,uuid), public.ai_hub_record(text,boolean,int,int,text,timestamptz,text),
  public.ai_hub_event(text,text,text,uuid), public.ai_hub_unblock(text,uuid), public.ai_hub_stats(int) from public, anon, authenticated;
grant execute on function public.ai_hub_config(), public.ai_hub_save(text,jsonb,uuid), public.ai_hub_record(text,boolean,int,int,text,timestamptz,text),
  public.ai_hub_event(text,text,text,uuid), public.ai_hub_unblock(text,uuid), public.ai_hub_stats(int) to service_role;
