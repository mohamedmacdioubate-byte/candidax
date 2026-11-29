-- =====================================================================
-- CANDIDAX — Script 20 : Intégrations (Étape C)
--   • API publique en lecture seule, protégée par clés (stockées hachées)
--   • Webhooks sortants signés, avec file d'envoi, nouvelles tentatives et journal
--   • Règles d'automatisation au niveau de l'organisation
-- À exécuter APRÈS les scripts 18 et 19. Peut être relancé sans risque.
-- Le fondateur contrôle l'accès : fonctionnalités publicApi, webhooks, workflowRules
-- (Super Admin → Forfaits & Fonctionnalités).
-- =====================================================================

-- ---------- 1) Fonctionnalités au catalogue ----------
insert into features(key, module, label, description, kind, unit, period, sort) values
  ('publicApi','integrations','API publique (clés)','Lecture des offres et candidatures par clé API (lecture seule)','boolean','','none',200),
  ('webhooks','integrations','Webhooks sortants','Notifications signées envoyées vers vos outils','boolean','','none',210),
  ('workflowRules','automation','Règles d''automatisation','Règles SI/ALORS au niveau de l''organisation (tâches, webhooks)','boolean','','none',220)
on conflict (key) do nothing;

insert into plan_features(plan_id, feature_key, enabled, quota)
select p.id, f.key, (p.id <> 'starter'), null
from plans p cross join features f
where f.key in ('publicApi','webhooks','workflowRules')
on conflict do nothing;

-- ---------- 2) Clés API ----------
create table if not exists api_keys (
  id uuid primary key default gen_random_uuid(),
  org text not null,
  name text not null check (char_length(name) between 1 and 80),
  key_prefix text not null,
  key_hash text not null unique,
  scopes text[] not null default array['offers:read','applications:read'],
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  last_used_at timestamptz,
  revoked_at timestamptz
);
create index if not exists api_keys_org_idx on api_keys(org);
alter table api_keys enable row level security;
drop policy if exists api_keys_select on api_keys;
create policy api_keys_select on api_keys for select to authenticated
  using (org = lower(coalesce(public.my_org(), '')));
revoke all on api_keys from anon, authenticated;
-- le hachage n'est jamais lisible depuis le navigateur
grant select (id, org, name, key_prefix, scopes, created_at, last_used_at, revoked_at) on api_keys to authenticated;

create table if not exists api_key_hits (
  key_id uuid not null references api_keys(id) on delete cascade,
  bucket timestamptz not null,
  n int not null default 0,
  primary key (key_id, bucket)
);
alter table api_key_hits enable row level security;
revoke all on api_key_hits from anon, authenticated;

-- Création : la clé est générée ICI, affichée une seule fois, seul son hachage SHA-256 est conservé
create or replace function public.create_api_key(p_name text, p_scopes text[] default array['offers:read','applications:read'])
returns jsonb language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); k text; sc text[]; nb int; kid uuid;
begin
  if auth.uid() is null or o = '' then raise exception 'non_autorise'; end if;
  if not public.has_feature('publicApi') then raise exception 'feature_locked'; end if;
  if coalesce(char_length(trim(p_name)),0) not between 1 and 80 then raise exception 'nom_invalide'; end if;
  sc := coalesce(p_scopes, array[]::text[]);
  if cardinality(sc) = 0 or not (sc <@ array['offers:read','applications:read']) then raise exception 'portee_invalide'; end if;
  select count(*) into nb from api_keys where org = o and revoked_at is null;
  if nb >= 5 then raise exception 'limite_cles'; end if;
  k := 'cdx_live_' || replace(gen_random_uuid()::text,'-','') || replace(gen_random_uuid()::text,'-','');
  insert into api_keys(org, name, key_prefix, key_hash, scopes)
  values (o, trim(p_name), left(k, 13), encode(sha256(convert_to(k,'utf8')),'hex'), sc) returning id into kid;
  return jsonb_build_object('id', kid, 'key', k, 'prefix', left(k, 13));
end $$;

create or replace function public.revoke_api_key(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update api_keys set revoked_at = now()
  where id = p_id and org = lower(coalesce(public.my_org(), '')) and revoked_at is null;
end $$;

-- Vérification d'une clé (serveur uniquement) : clé valide + droit actif + 60 requêtes / minute
create or replace function public.api_key_check(p_hash text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k api_keys%rowtype; n int; en boolean;
begin
  select * into k from api_keys where key_hash = p_hash and revoked_at is null;
  if not found then return jsonb_build_object('ok', false, 'error', 'invalid_key'); end if;
  select e.enabled into en from public._entitlement(k.org, 'publicApi') e;
  if not coalesce(en, false) then return jsonb_build_object('ok', false, 'error', 'feature_locked'); end if;
  insert into api_key_hits(key_id, bucket, n) values (k.id, date_trunc('minute', now()), 1)
  on conflict (key_id, bucket) do update set n = api_key_hits.n + 1 returning api_key_hits.n into n;
  if random() < 0.01 then delete from api_key_hits where bucket < now() - interval '1 hour'; end if;
  if n > 60 then return jsonb_build_object('ok', false, 'error', 'rate_limited'); end if;
  if k.last_used_at is null or k.last_used_at < now() - interval '1 minute' then
    update api_keys set last_used_at = now() where id = k.id;
  end if;
  return jsonb_build_object('ok', true, 'org', k.org, 'scopes', to_jsonb(k.scopes), 'key_id', k.id);
end $$;

create or replace function public.api_offers(p_org text, p_limit int default 50, p_offset int default 0) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x), '[]'::jsonb) from (
    select jsonb_build_object('id', o.uid, 'title', o.title, 'company', o.company, 'country', o.country,
             'status', o.status, 'deadline', o.deadline, 'created_at', o.created_at,
             'applications_count', (select count(*) from job_applications a where a.offer_uid = o.uid)) x
    from job_offers o join profiles p on p.id = o.owner_id
    where lower(coalesce(p.org_id, p.email)) = lower(p_org)
    order by o.created_at desc
    limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)) s $$;

create or replace function public.api_applications(p_org text, p_offer uuid default null, p_since timestamptz default null,
                                                   p_limit int default 50, p_offset int default 0) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x), '[]'::jsonb) from (
    select jsonb_build_object('id', a.id, 'number', a.number, 'offer_id', a.offer_uid, 'offer_title', o.title,
             'name', a.name, 'email', a.email, 'phone', a.phone, 'education', a.education, 'experience', a.experience,
             'skills', a.skills, 'source', a.source, 'created_at', a.created_at,
             'stage', (select c->>'stage' from jsonb_array_elements(
                         case when jsonb_typeof(od.data->'candidates') = 'array' then od.data->'candidates' else '[]'::jsonb end) c
                       where c->>'appId' = a.id::text limit 1)) x
    from job_applications a
    join job_offers o on o.uid = a.offer_uid
    join profiles p on p.id = o.owner_id
    left join offer_data od on od.uid = o.uid
    where lower(coalesce(p.org_id, p.email)) = lower(p_org)
      and (p_offer is null or a.offer_uid = p_offer)
      and (p_since is null or a.created_at >= p_since)
    order by a.created_at desc
    limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)) s $$;

-- ---------- 3) Webhooks sortants ----------
create table if not exists webhook_endpoints (
  id uuid primary key default gen_random_uuid(),
  org text not null,
  url text not null check (char_length(url) <= 300 and url ~ '^https://'),
  secret text not null,
  events text[] not null,
  active boolean not null default true,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists webhook_endpoints_org_idx on webhook_endpoints(org);
alter table webhook_endpoints enable row level security;
drop policy if exists webhook_endpoints_select on webhook_endpoints;
create policy webhook_endpoints_select on webhook_endpoints for select to authenticated
  using (org = lower(coalesce(public.my_org(), '')));
revoke all on webhook_endpoints from anon, authenticated;
grant select (id, org, url, events, active, created_at) on webhook_endpoints to authenticated; -- jamais le secret

create table if not exists webhook_events (
  id bigserial primary key,
  org text not null,
  type text not null,
  payload jsonb not null,
  created_at timestamptz not null default now()
);
alter table webhook_events enable row level security;
revoke all on webhook_events from anon, authenticated;

create table if not exists webhook_deliveries (
  id bigserial primary key,
  event_id bigint not null references webhook_events(id) on delete cascade,
  endpoint_id uuid not null references webhook_endpoints(id) on delete cascade,
  org text not null,
  type text not null,
  status text not null default 'pending' check (status in ('pending','ok','failed')),
  attempts int not null default 0,
  next_attempt_at timestamptz not null default now(),
  last_status int,
  last_error text,
  delivered_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists webhook_deliveries_due on webhook_deliveries(status, next_attempt_at);
create index if not exists webhook_deliveries_org on webhook_deliveries(org, created_at desc);
alter table webhook_deliveries enable row level security;
drop policy if exists webhook_deliveries_select on webhook_deliveries;
create policy webhook_deliveries_select on webhook_deliveries for select to authenticated
  using (org = lower(coalesce(public.my_org(), '')));
revoke all on webhook_deliveries from anon, authenticated;
grant select (id, endpoint_id, org, type, status, attempts, last_status, last_error, delivered_at, created_at) on webhook_deliveries to authenticated;

create or replace function public._webhook_events_allowed() returns text[]
language sql immutable as $$ select array['application.created','candidate.stage_changed','automation.triggered'] $$;

create or replace function public.create_webhook(p_url text, p_events text[]) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); u text := trim(coalesce(p_url, '')); host text; nb int; s text; eid uuid;
begin
  if auth.uid() is null or o = '' then raise exception 'non_autorise'; end if;
  if not public.has_feature('webhooks') then raise exception 'feature_locked'; end if;
  if u !~ '^https://[A-Za-z0-9.-]+(:[0-9]{2,5})?(/[^\s]*)?$' or char_length(u) > 300 then raise exception 'url_invalide'; end if;
  host := lower(substring(u from '^https://([A-Za-z0-9.-]+)'));
  if host in ('localhost') or host ~ '\.(local|internal|localhost|lan)$' or host !~ '\.'
     or host ~ '^[0-9.]+$' then raise exception 'url_interdite'; end if;
  if p_events is null or cardinality(p_events) = 0 or not (p_events <@ public._webhook_events_allowed()) then raise exception 'evenement_invalide'; end if;
  select count(*) into nb from webhook_endpoints where org = o;
  if nb >= 5 then raise exception 'limite_webhooks'; end if;
  s := 'whsec_' || replace(gen_random_uuid()::text,'-','') || replace(gen_random_uuid()::text,'-','');
  insert into webhook_endpoints(org, url, secret, events) values (o, u, s, p_events) returning id into eid;
  return jsonb_build_object('id', eid, 'secret', s);
end $$;

create or replace function public.delete_webhook(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin delete from webhook_endpoints where id = p_id and org = lower(coalesce(public.my_org(), '')); end $$;

create or replace function public.set_webhook_active(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin update webhook_endpoints set active = p_active where id = p_id and org = lower(coalesce(public.my_org(), '')); end $$;

-- Moteur interne : crée l'évènement et une livraison par point d'accès concerné
create or replace function public._emit(p_org text, p_type text, p_payload jsonb, p_only uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare en boolean; eid bigint; n int;
begin
  select e.enabled into en from public._entitlement(p_org, 'webhooks') e;
  if not coalesce(en, false) then return 0; end if;
  if not exists (select 1 from webhook_endpoints w where w.org = lower(p_org) and w.active
                 and ((p_only is not null and w.id = p_only) or (p_only is null and p_type = any(w.events)))) then return 0; end if;
  insert into webhook_events(org, type, payload) values (lower(p_org), p_type, p_payload) returning id into eid;
  insert into webhook_deliveries(event_id, endpoint_id, org, type)
  select eid, w.id, w.org, p_type from webhook_endpoints w
  where w.org = lower(p_org) and w.active
    and ((p_only is not null and w.id = p_only) or (p_only is null and p_type = any(w.events)));
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function public._emit(text, text, jsonb, uuid) from public, anon, authenticated;

-- Évènements émis par l'application (changement d'étape, règle déclenchée) — 300 / heure / organisation
create or replace function public.enqueue_event(p_type text, p_payload jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), ''));
begin
  if auth.uid() is null or o = '' then raise exception 'non_autorise'; end if;
  if p_type not in ('candidate.stage_changed','automation.triggered') then raise exception 'evenement_invalide'; end if;
  if char_length(coalesce(p_payload, '{}'::jsonb)::text) > 4000 then raise exception 'charge_trop_grande'; end if;
  if (select count(*) from webhook_events where org = o and created_at > now() - interval '1 hour') >= 300 then raise exception 'limite_evenements'; end if;
  return public._emit(o, p_type, coalesce(p_payload, '{}'::jsonb));
end $$;

create or replace function public.send_test_webhook(p_id uuid) returns int
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), ''));
begin
  if not exists (select 1 from webhook_endpoints where id = p_id and org = o) then raise exception 'introuvable'; end if;
  return public._emit(o, 'ping', jsonb_build_object('message', 'Test CANDIDAX'), p_id);
end $$;

-- Nouvelle candidature => évènement (jamais bloquant pour le dépôt de candidature)
create or replace function public._app_created_emit() returns trigger
language plpgsql security definer set search_path = public as $$
declare org text; t text;
begin
  begin
    select lower(coalesce(p.org_id, p.email)), o.title into org, t
    from job_offers o join profiles p on p.id = o.owner_id where o.uid = new.offer_uid;
    if org is not null then
      perform public._emit(org, 'application.created', jsonb_build_object(
        'id', new.id, 'number', new.number, 'offer_id', new.offer_uid, 'offer_title', t,
        'name', new.name, 'email', new.email, 'source', new.source, 'created_at', new.created_at));
    end if;
  exception when others then null;
  end;
  return new;
end $$;
drop trigger if exists app_created_emit_trg on job_applications;
create trigger app_created_emit_trg after insert on job_applications for each row execute function public._app_created_emit();

-- File d'envoi (serveur) : réserve des livraisons dues ; bail de 10 min pour éviter les doubles envois
create or replace function public.webhook_claim(p_org text default null, p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  if p_org is null and random() < 0.05 then
    delete from webhook_events where created_at < now() - interval '30 days';
  end if;
  with picked as (
    select d.id from webhook_deliveries d join webhook_endpoints w on w.id = d.endpoint_id
    where d.status = 'pending' and d.next_attempt_at <= now() and w.active
      and (p_org is null or d.org = lower(p_org))
    order by d.id limit least(greatest(p_limit,1), 50) for update of d skip locked),
  upd as (
    update webhook_deliveries d set attempts = d.attempts + 1, next_attempt_at = now() + interval '10 minutes'
    from picked where d.id = picked.id returning d.*)
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'attempts', u.attempts, 'type', u.type, 'url', w.url,
           'secret', w.secret, 'payload', e.payload, 'created_at', e.created_at)), '[]'::jsonb) into r
  from upd u join webhook_endpoints w on w.id = u.endpoint_id join webhook_events e on e.id = u.event_id;
  return r;
end $$;

create or replace function public.webhook_report(p_id bigint, p_ok boolean, p_status int, p_error text) returns void
language plpgsql security definer set search_path = public as $$
declare a int;
begin
  select attempts into a from webhook_deliveries where id = p_id;
  if p_ok then
    update webhook_deliveries set status = 'ok', last_status = p_status, last_error = null, delivered_at = now() where id = p_id;
  elsif a >= 5 then
    update webhook_deliveries set status = 'failed', last_status = p_status, last_error = left(coalesce(p_error,''), 300) where id = p_id;
  else
    update webhook_deliveries set last_status = p_status, last_error = left(coalesce(p_error,''), 300),
      next_attempt_at = now() + make_interval(mins => a * a * 5) where id = p_id;
  end if;
end $$;

-- ---------- 4) Règles d'automatisation (organisation) ----------
create table if not exists automation_rules (
  id uuid primary key default gen_random_uuid(),
  org text not null,
  name text not null check (char_length(name) between 1 and 120),
  active boolean not null default true,
  trigger text not null check (trigger in ('application.created','candidate.stage_changed')),
  conditions jsonb not null default '{}' check (char_length(conditions::text) <= 1000),
  action text not null check (action in ('create_task','emit_webhook')),
  params jsonb not null default '{}' check (char_length(params::text) <= 1000),
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists automation_rules_org on automation_rules(org);
alter table automation_rules enable row level security;
drop policy if exists automation_rules_select on automation_rules; drop policy if exists automation_rules_insert on automation_rules;
drop policy if exists automation_rules_update on automation_rules; drop policy if exists automation_rules_delete on automation_rules;
create policy automation_rules_select on automation_rules for select to authenticated using (org = lower(coalesce(public.my_org(), '')));
create policy automation_rules_insert on automation_rules for insert to authenticated
  with check (org = lower(coalesce(public.my_org(), '')) and public.has_feature('workflowRules') and created_by = auth.uid());
create policy automation_rules_update on automation_rules for update to authenticated
  using (org = lower(coalesce(public.my_org(), '')) and public.has_feature('workflowRules'))
  with check (org = lower(coalesce(public.my_org(), '')));
create policy automation_rules_delete on automation_rules for delete to authenticated
  using (org = lower(coalesce(public.my_org(), '')));
revoke all on automation_rules from anon;
grant select, insert, update, delete on automation_rules to authenticated;

-- Les tâches créées par une règle sont dédoublonnées (plusieurs navigateurs ouverts = une seule tâche)
alter table tasks add column if not exists rule_key text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'tasks_org_rule_key_uq') then
    alter table tasks add constraint tasks_org_rule_key_uq unique (org, rule_key);
  end if;
end $$;

-- ---------- 5) Droits d'exécution ----------
revoke execute on function public.api_key_check(text), public.api_offers(text,int,int),
  public.api_applications(text,uuid,timestamptz,int,int), public.webhook_claim(text,int),
  public.webhook_report(bigint,boolean,int,text) from public, anon, authenticated;
grant execute on function public.api_key_check(text), public.api_offers(text,int,int),
  public.api_applications(text,uuid,timestamptz,int,int), public.webhook_claim(text,int),
  public.webhook_report(bigint,boolean,int,text) to service_role;
revoke execute on function public.create_api_key(text,text[]), public.revoke_api_key(uuid), public.create_webhook(text,text[]),
  public.delete_webhook(uuid), public.set_webhook_active(uuid,boolean), public.enqueue_event(text,jsonb),
  public.send_test_webhook(uuid) from public, anon;
grant execute on function public.create_api_key(text,text[]), public.revoke_api_key(uuid), public.create_webhook(text,text[]),
  public.delete_webhook(uuid), public.set_webhook_active(uuid,boolean), public.enqueue_event(text,jsonb),
  public.send_test_webhook(uuid) to authenticated;
