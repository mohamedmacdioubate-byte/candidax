-- =========================================================================
-- CANDIDAX Enterprise — Script 18 : FORFAITS, FONCTIONNALITÉS, QUOTAS, EXCEPTIONS (côté serveur)
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 17. Peut être relancé sans danger.
-- Logique : entreprise → abonnement → forfait → fonctionnalités → limites (+ exceptions du fondateur)
-- =========================================================================

-- ---------- 1) Catalogue ----------
create table if not exists plans (
  id text primary key check (id ~ '^[a-z0-9_-]{2,30}$'),
  name text not null check (char_length(name) between 1 and 60),
  price numeric check (price is null or price >= 0),
  currency text not null default 'EUR' check (currency ~ '^[A-Z]{3}$'),
  billing_interval text not null default 'month' check (billing_interval in ('month','year')),
  trial_days int not null default 7 check (trial_days between 0 and 90),
  quote_only boolean not null default false,   -- sur devis (pas de paiement en ligne)
  custom boolean not null default false,       -- forfait personnalisé créé par le fondateur
  active boolean not null default true,
  sort int not null default 100,
  stripe_price_id text,
  paypal_plan_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists features (
  key text primary key check (key ~ '^[A-Za-z][A-Za-z0-9_]{1,40}$'),
  module text not null default 'general',
  label text not null,
  description text not null default '',
  kind text not null check (kind in ('boolean','quota')),
  unit text not null default '',
  period text not null default 'none' check (period in ('none','month')),  -- quota remis à zéro chaque mois ?
  addon_price numeric check (addon_price is null or addon_price >= 0),     -- option en supplément
  active boolean not null default true,
  sort int not null default 100
);

create table if not exists plan_features (
  plan_id text not null references plans(id) on update cascade on delete cascade,
  feature_key text not null references features(key) on update cascade on delete cascade,
  enabled boolean not null default false,
  quota int check (quota is null or quota >= -1),     -- -1 = illimité
  primary key (plan_id, feature_key)
);

create table if not exists feature_overrides (
  id bigserial primary key,
  org text not null,
  feature_key text not null references features(key) on delete cascade,
  enabled boolean,           -- null = ne change pas l'accès
  quota int check (quota is null or quota >= -1),
  starts_at timestamptz not null default now(),
  expires_at timestamptz,
  note text not null default '',
  revoked boolean not null default false,
  created_by uuid,
  created_at timestamptz not null default now()
);
create index if not exists feature_overrides_org_idx on feature_overrides(org, feature_key);

create table if not exists feature_usage (
  org text not null,
  feature_key text not null references features(key) on delete cascade,
  period date not null,
  used int not null default 0,
  primary key (org, feature_key, period)
);

create table if not exists plan_versions (
  id bigserial primary key,
  plan_id text not null,
  version int not null,
  snapshot jsonb not null,
  changed_by uuid,
  reason text not null default '',
  created_at timestamptz not null default now(),
  unique (plan_id, version)
);

create table if not exists ai_usage (
  id bigserial primary key,
  org text,
  user_id uuid,
  feature text,
  provider text,
  model text,
  input_tokens int not null default 0,
  output_tokens int not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists ai_usage_idx on ai_usage(created_at, org);

create table if not exists ai_prices (   -- prix saisis par le fondateur (USD / million de tokens) ; vide = coût non calculé
  model_prefix text primary key,
  input_per_mtok numeric not null check (input_per_mtok >= 0),
  output_per_mtok numeric not null check (output_per_mtok >= 0)
);

alter table plans enable row level security;            alter table features enable row level security;
alter table plan_features enable row level security;    alter table feature_overrides enable row level security;
alter table feature_usage enable row level security;    alter table plan_versions enable row level security;
alter table ai_usage enable row level security;         alter table ai_prices enable row level security;
revoke all on plans, features, plan_features, feature_overrides, feature_usage, plan_versions, ai_usage, ai_prices from anon, authenticated;

-- ---------- 2) Données initiales = exactement ce que l'application propose déjà ----------
insert into plans(id, name, price, quote_only, sort) values
  ('starter','Starter',50,false,10), ('pro','Pro',150,false,20), ('premium','Premium',null,true,30)
on conflict (id) do nothing;

insert into features(key, module, label, description, kind, unit, period, sort) values
  ('offersLimit','general','Offres actives','Nombre d''offres actives en même temps','quota','offres','none',10),
  ('cvLimit','general','CV analysés / mois','Volume de CV traités par mois','quota','CV','month',20),
  ('aiRequests','ia','Requêtes IA / mois','Plafond mensuel de requêtes IA (toutes fonctions IA confondues)','quota','requêtes','month',30),
  ('aiSuggestions','ia','Suggestions IA','Suggestion de mots-clés par l''IA','boolean','','none',40),
  ('aiAnalysis','ia','Analyse de CV par IA','Analyse approfondie de la correspondance CV / offre','boolean','','none',50),
  ('aiChatbot','ia','Chatbot IA','Assistant IA conversationnel','boolean','','none',60),
  ('askCandidax','ia','Ask Candidax','Interroger sa base de candidats en langage naturel','boolean','','none',70),
  ('cvScreening','screening','Scoring pondéré / rapports','Scoring pondéré des CV et rapports','boolean','','none',80),
  ('talentPool','sourcing','Vivier de talents et Sourcing','Vivier de talents, redécouverte, Talent Sourcing','boolean','','none',90),
  ('anonymousHiring','screening','Recrutement anonyme','Pipeline anonymisé','boolean','','none',100),
  ('automations','automation','Automatisations (SI/ALORS)','Règles automatiques sur les offres','boolean','','none',110),
  ('videoInterviews','interviews','Entretiens audio/vidéo','Entretiens audio ou vidéo','boolean','','none',120),
  ('advancedStats','analytics','Statistiques avancées','Tableaux de bord et statistiques avancés','boolean','','none',130),
  ('multiCountry','enterprise','Recrutement multi-pays','Offres dans plusieurs pays','boolean','','none',140)
on conflict (key) do nothing;

insert into plan_features(plan_id, feature_key, enabled, quota)
select p.id, f.key,
  case f.kind when 'quota' then true else (case
    when f.key in ('multiCountry','talentPool') then true
    when f.key = 'aiChatbot' then p.id = 'premium'
    else p.id <> 'starter' end) end,
  case f.kind when 'quota' then (case f.key
      when 'offersLimit' then (case p.id when 'starter' then 3 when 'pro' then 10 else -1 end)
      when 'cvLimit' then (case p.id when 'starter' then 50 when 'pro' then 200 else -1 end)
      when 'aiRequests' then (case p.id when 'starter' then 0 when 'pro' then 300 else -1 end) end) end
from plans p cross join features f
on conflict do nothing;

-- Les abonnements acceptent désormais n'importe quel forfait du catalogue
alter table subscriptions drop constraint if exists subscriptions_plan_check;
do $$ begin
  alter table subscriptions add constraint subscriptions_plan_fk foreign key (plan) references plans(id) on update cascade;
exception when duplicate_object then null; end $$;

-- ---------- 3) Calcul des droits (une seule source de vérité) ----------
create or replace function public._ent_org_of(uid uuid) returns text
language sql stable security definer set search_path = public as $$
  select lower(coalesce(org_id, email)) from profiles where id = uid $$;
revoke execute on function public._ent_org_of(uuid) from public, anon, authenticated;

-- Droit final d'une entreprise pour une fonctionnalité : exception > forfait ; sans abonnement actif = fermé
create or replace function public._entitlement(p_org text, p_key text)
returns table(enabled boolean, quota int, source text)
language plpgsql stable security definer set search_path = public as $$
declare o text := lower(coalesce(p_org, '')); f features%rowtype; s record; pf plan_features%rowtype; ov feature_overrides%rowtype;
  en boolean := false; q int := null; src text := 'none';
begin
  select * into f from features where key = p_key;
  if not found or not f.active then return query select false, 0, 'inactive'::text; return; end if;
  select plan, status, expires_at into s from subscriptions where org = o;
  if found and s.status in ('trial','active') and s.expires_at > now() then
    select * into pf from plan_features where plan_id = s.plan and feature_key = p_key;
    if found then en := pf.enabled; q := pf.quota; src := 'plan'; end if;
  end if;
  select * into ov from feature_overrides where org = o and feature_key = p_key and not revoked
    and starts_at <= now() and (expires_at is null or expires_at > now()) order by created_at desc limit 1;
  if found then
    if ov.enabled is not null then en := ov.enabled; end if;
    if ov.quota is not null then q := ov.quota; end if;
    src := 'override';
  end if;
  if f.kind = 'quota' and q is null then q := 0; end if;
  return query select en, coalesce(q, case when f.kind = 'boolean' then null else 0 end), src;
end $$;
revoke execute on function public._entitlement(text,text) from public, anon, authenticated;

create or replace function public.my_entitlements()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); res jsonb := '{}'; f record; e record; u int; s record;
begin
  if auth.uid() is null then return '{}'::jsonb; end if;
  select plan, status, expires_at into s from subscriptions where org = o;
  for f in select * from features where active order by sort loop
    select * into e from public._entitlement(o, f.key);
    u := case when f.kind = 'quota' and f.period = 'month'
      then coalesce((select used from feature_usage where org = o and feature_key = f.key and period = date_trunc('month', now())::date), 0)
      when f.key = 'offersLimit' then (select count(*)::int from job_offers jo join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = o and jo.status = 'active')
      else 0 end;
    res := res || jsonb_build_object(f.key, jsonb_build_object('enabled', e.enabled, 'quota', e.quota, 'used', u, 'source', e.source, 'kind', f.kind, 'label', f.label, 'unit', f.unit));
  end loop;
  return jsonb_build_object('plan', s.plan, 'status', s.status, 'expires_at', s.expires_at, 'features', res);
end $$;

create or replace function public.has_feature(p_key text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select enabled from public._entitlement(public.my_org(), p_key)), false) $$;

-- Consomme un quota mensuel (ou vérifie l'accès) ; refuse avec un message précis
create or replace function public.use_feature(p_key text, p_amount int default 1)
returns int language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); e record; f features%rowtype; per date := date_trunc('month', now())::date; v_used int;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if p_amount is null or p_amount < 1 or p_amount > 1000 then raise exception 'invalid_amount'; end if;
  select * into f from features where key = p_key and active;
  if not found then raise exception 'unknown_feature'; end if;
  select * into e from public._entitlement(o, p_key);
  if not e.enabled then raise exception 'feature_locked:%', p_key; end if;
  if f.kind = 'quota' and f.period = 'month' and e.quota <> -1 then
    insert into feature_usage(org, feature_key, period, used) values (o, p_key, per, 0) on conflict do nothing;
    update feature_usage fu set used = fu.used + p_amount where fu.org = o and fu.feature_key = p_key and fu.period = per and fu.used + p_amount <= e.quota
      returning fu.used into v_used;
    if v_used is null then raise exception 'quota_exceeded:%', p_key; end if;
    return e.quota - v_used;
  end if;
  return -1;
end $$;

-- Contrôle IA : fonctionnalité du forfait + plafond mensuel de requêtes. Les fondateurs sont exemptés.
create or replace function public.use_ai(p_feature text) returns int
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if public.is_founder() then return -1; end if;
  if p_feature is not null and p_feature not in ('aiSuggestions','aiAnalysis','aiChatbot','askCandidax') then raise exception 'unknown_feature'; end if;
  if p_feature is not null then perform public.use_feature(p_feature, 0 + 1) ; end if;   -- accès (boolean : aucun compteur)
  return public.use_feature('aiRequests', 1);
end $$;

-- Journal de consommation IA (appelé par le serveur uniquement)
create or replace function public.log_ai_usage(p_user uuid, p_feature text, p_provider text, p_model text, p_in int, p_out int)
returns void language sql security definer set search_path = public as $$
  insert into ai_usage(org, user_id, feature, provider, model, input_tokens, output_tokens)
  values (public._ent_org_of(p_user), p_user, left(p_feature, 40), left(p_provider, 20), left(p_model, 64), greatest(coalesce(p_in,0),0), greatest(coalesce(p_out,0),0)) $$;
revoke execute on function public.log_ai_usage(uuid,text,text,text,int,int) from public, anon, authenticated;
grant execute on function public.log_ai_usage(uuid,text,text,text,int,int) to service_role;

-- ---------- 4) Quota d'offres actives imposé par la base (impossible à contourner depuis le navigateur) ----------
create or replace function public._enforce_offers_quota() returns trigger
language plpgsql security definer set search_path = public as $$
declare o text; e record; n int;
begin
  if auth.uid() is null or public.is_founder() then return new; end if;
  if new.status <> 'active' then return new; end if;
  o := public._ent_org_of(new.owner_id);
  select * into e from public._entitlement(o, 'offersLimit');
  if not coalesce(e.enabled, false) then raise exception 'subscription_required'; end if;
  if e.quota <> -1 then
    select count(*) into n from job_offers jo join profiles p on p.id = jo.owner_id
      where lower(coalesce(p.org_id, p.email)) = o and jo.status = 'active';
    if n >= e.quota then raise exception 'quota_exceeded:offersLimit'; end if;
  end if;
  return new;
end $$;
drop trigger if exists job_offers_quota on job_offers;
create trigger job_offers_quota before insert on job_offers for each row execute function public._enforce_offers_quota();

-- ---------- 5) Catalogue lisible par les entreprises (affichage des forfaits) ----------
create or replace function public.get_catalog() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'plans', coalesce((select jsonb_agg(to_jsonb(p) - 'stripe_price_id' - 'paypal_plan_id' order by sort) from plans p where active), '[]'),
    'features', coalesce((select jsonb_agg(to_jsonb(f) order by sort) from features f where active), '[]'),
    'plan_features', coalesce((select jsonb_agg(to_jsonb(x)) from plan_features x join plans p on p.id = x.plan_id where p.active), '[]')) $$;

-- ---------- 6) Fonctions du fondateur ----------
create or replace function public._plan_snapshot(pid text, why text) returns void
language plpgsql security definer set search_path = public as $$
declare v int;
begin
  select coalesce(max(version), 0) + 1 into v from plan_versions where plan_id = pid;
  insert into plan_versions(plan_id, version, snapshot, changed_by, reason)
  values (pid, v, jsonb_build_object('plan', (select to_jsonb(p) from plans p where id = pid),
          'features', coalesce((select jsonb_object_agg(feature_key, jsonb_build_object('enabled', enabled, 'quota', quota)) from plan_features where plan_id = pid), '{}')),
          auth.uid(), left(coalesce(why, ''), 200));
end $$;
revoke execute on function public._plan_snapshot(text,text) from public, anon, authenticated;

create or replace function public.founder_catalog() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return jsonb_build_object(
    'plans', coalesce((select jsonb_agg(to_jsonb(p) order by sort) from plans p), '[]'),
    'features', coalesce((select jsonb_agg(to_jsonb(f) order by sort) from features f), '[]'),
    'plan_features', coalesce((select jsonb_agg(to_jsonb(x)) from plan_features x), '[]'),
    'subs_by_plan', coalesce((select jsonb_object_agg(plan, c) from (select plan, count(*) c from subscriptions where status in ('trial','active') and expires_at > now() group by plan) s), '{}'));
end $$;

create or replace function public.founder_save_plan(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare pid text := lower(trim(p->>'id'));
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  insert into plans(id, name, price, currency, billing_interval, trial_days, quote_only, custom, active, sort, stripe_price_id, paypal_plan_id)
  values (pid, left(coalesce(p->>'name', pid), 60), nullif(p->>'price','')::numeric, coalesce(nullif(p->>'currency',''), 'EUR'),
          coalesce(nullif(p->>'billing_interval',''), 'month'), coalesce(nullif(p->>'trial_days','')::int, 7), coalesce((p->>'quote_only')::boolean, false),
          true, coalesce((p->>'active')::boolean, true), coalesce(nullif(p->>'sort','')::int, 100), nullif(p->>'stripe_price_id',''), nullif(p->>'paypal_plan_id',''))
  on conflict (id) do update set name = excluded.name, price = excluded.price, currency = excluded.currency,
    billing_interval = excluded.billing_interval, trial_days = excluded.trial_days, quote_only = excluded.quote_only,
    active = excluded.active, sort = excluded.sort, stripe_price_id = excluded.stripe_price_id, paypal_plan_id = excluded.paypal_plan_id, updated_at = now();
  -- un nouveau forfait reçoit toutes les fonctionnalités, désactivées
  insert into plan_features(plan_id, feature_key, enabled, quota)
  select pid, key, false, case when kind = 'quota' then 0 end from features on conflict do nothing;
  perform public._plan_snapshot(pid, 'Forfait modifié');
  perform public.log_event('plan.save', pid, p - 'id');
end $$;

create or replace function public.founder_delete_plan(p_id text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if exists (select 1 from subscriptions where plan = p_id) then raise exception 'Ce forfait a des abonnements : désactivez-le plutôt que de le supprimer.'; end if;
  perform public._plan_snapshot(p_id, 'Forfait supprimé');
  delete from plans where id = p_id;
  perform public.log_event('plan.delete', p_id);
end $$;

create or replace function public.founder_set_plan_feature(p_plan text, p_key text, p_enabled boolean, p_quota int default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  insert into plan_features(plan_id, feature_key, enabled, quota) values (p_plan, p_key, p_enabled, p_quota)
  on conflict (plan_id, feature_key) do update set enabled = excluded.enabled, quota = excluded.quota;
  perform public._plan_snapshot(p_plan, 'Fonctionnalité ' || p_key);
  perform public.log_event('plan.feature', p_plan, jsonb_build_object('feature', p_key, 'enabled', p_enabled, 'quota', p_quota));
end $$;

create or replace function public.founder_save_feature(p_key text, p_label text, p_desc text, p_active boolean, p_addon numeric default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  update features set label = left(p_label, 80), description = left(coalesce(p_desc,''), 300), active = p_active, addon_price = p_addon where key = p_key;
  perform public.log_event('feature.save', p_key, jsonb_build_object('active', p_active));
end $$;

create or replace function public.founder_add_override(p_org text, p_key text, p_enabled boolean, p_quota int, p_expires timestamptz, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if not exists (select 1 from features where key = p_key) then raise exception 'Fonctionnalité inconnue'; end if;
  if p_enabled is null and p_quota is null then raise exception 'Indiquez un accès ou un quota'; end if;
  insert into feature_overrides(org, feature_key, enabled, quota, expires_at, note, created_by)
  values (lower(trim(p_org)), p_key, p_enabled, p_quota, p_expires, left(coalesce(p_note,''), 300), auth.uid());
  perform public.log_event('override.add', lower(trim(p_org)), jsonb_build_object('feature', p_key, 'enabled', p_enabled, 'quota', p_quota, 'expires', p_expires));
end $$;

create or replace function public.founder_revoke_override(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  update feature_overrides set revoked = true where id = p_id;
  perform public.log_event('override.revoke', p_id::text);
end $$;

create or replace function public.founder_list_overrides(p_org text default null)
returns table(id bigint, org text, feature_key text, enabled boolean, quota int, starts_at timestamptz, expires_at timestamptz, note text, revoked boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return query select o.id, o.org, o.feature_key, o.enabled, o.quota, o.starts_at, o.expires_at, o.note, o.revoked, o.created_at
    from feature_overrides o where p_org is null or o.org = lower(trim(p_org)) order by o.created_at desc limit 200;
end $$;

create or replace function public.founder_plan_versions(p_plan text) returns setof plan_versions
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return query select * from plan_versions where plan_id = p_plan order by version desc limit 30;
end $$;

create or replace function public.founder_ai_usage() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare m timestamptz := date_trunc('month', now());
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return jsonb_build_object(
    'month_requests', (select count(*) from ai_usage where created_at >= m),
    'month_input', (select coalesce(sum(input_tokens),0) from ai_usage where created_at >= m),
    'month_output', (select coalesce(sum(output_tokens),0) from ai_usage where created_at >= m),
    'by_org', coalesce((select jsonb_agg(x order by (x->>'requests')::int desc) from (
        select jsonb_build_object('org', coalesce(org,'(candidat / inconnu)'), 'requests', count(*), 'input', sum(input_tokens), 'output', sum(output_tokens),
          'cost_usd', (select round(sum((a2.input_tokens * pr.input_per_mtok + a2.output_tokens * pr.output_per_mtok) / 1000000.0), 4)
                       from ai_usage a2 join ai_prices pr on a2.model like pr.model_prefix || '%' where a2.created_at >= m and a2.org is not distinct from a.org)) x
        from ai_usage a where created_at >= m group by org limit 20) t), '[]'),
    'prices', coalesce((select jsonb_agg(to_jsonb(p)) from ai_prices p), '[]'));
end $$;

create or replace function public.founder_set_ai_price(p_prefix text, p_in numeric, p_out numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  insert into ai_prices values (left(trim(p_prefix), 64), p_in, p_out)
  on conflict (model_prefix) do update set input_per_mtok = excluded.input_per_mtok, output_per_mtok = excluded.output_per_mtok;
end $$;

-- Accès aux fonctions
revoke execute on function public.my_entitlements(), public.has_feature(text), public.use_feature(text,int), public.use_ai(text), public.get_catalog(),
  public.founder_catalog(), public.founder_save_plan(jsonb), public.founder_delete_plan(text), public.founder_set_plan_feature(text,text,boolean,int),
  public.founder_save_feature(text,text,text,boolean,numeric), public.founder_add_override(text,text,boolean,int,timestamptz,text),
  public.founder_revoke_override(bigint), public.founder_list_overrides(text), public.founder_plan_versions(text),
  public.founder_ai_usage(), public.founder_set_ai_price(text,numeric,numeric) from public, anon;
grant execute on function public.my_entitlements(), public.has_feature(text), public.use_feature(text,int), public.use_ai(text), public.get_catalog(),
  public.founder_catalog(), public.founder_save_plan(jsonb), public.founder_delete_plan(text), public.founder_set_plan_feature(text,text,boolean,int),
  public.founder_save_feature(text,text,text,boolean,numeric), public.founder_add_override(text,text,boolean,int,timestamptz,text),
  public.founder_revoke_override(bigint), public.founder_list_overrides(text), public.founder_plan_versions(text),
  public.founder_ai_usage(), public.founder_set_ai_price(text,numeric,numeric) to authenticated;
-- use_ai est aussi appelée avec le jeton de l'utilisateur par le serveur : authenticated suffit.

-- Les anciens contrôles « plan in (starter, pro, premium) » des fonctions de paiement suivent le catalogue
create or replace function public.stripe_apply_subscription(
  p_org text, p_plan text, p_status text, p_expires timestamptz,
  p_customer text, p_subscription text, p_stripe_status text, p_cancel boolean, p_trial_days int)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(trim(coalesce(p_org, '')));
begin
  if o = '' or length(o) > 200 then raise exception 'Organisation invalide'; end if;
  if not exists (select 1 from plans where id = p_plan) then raise exception 'Forfait invalide'; end if;
  if p_status not in ('trial','active','revoked') then raise exception 'Statut invalide'; end if;
  insert into subscriptions(org, plan, status, started_at, expires_at, trial_days, updated_at,
                            stripe_customer, stripe_subscription, stripe_status, cancel_at_period_end, source)
  values (o, p_plan, p_status, now(), p_expires, case when p_status = 'trial' then p_trial_days end, now(),
          p_customer, p_subscription, p_stripe_status, coalesce(p_cancel, false), 'stripe')
  on conflict (org) do update set plan = excluded.plan, status = excluded.status, expires_at = excluded.expires_at,
    trial_days = coalesce(excluded.trial_days, subscriptions.trial_days),
    stripe_customer = excluded.stripe_customer, stripe_subscription = excluded.stripe_subscription,
    stripe_status = excluded.stripe_status, cancel_at_period_end = excluded.cancel_at_period_end, source = 'stripe', updated_at = now();
  perform public.log_event('stripe.sync', o, jsonb_build_object('plan', p_plan, 'status', p_status, 'stripe', p_stripe_status));
end $$;

create or replace function public.paypal_apply_subscription(
  p_org text, p_plan text, p_status text, p_expires timestamptz,
  p_paypal_sub text, p_paypal_status text, p_cancel boolean, p_trial_days int)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(trim(coalesce(p_org, '')));
begin
  if o = '' or length(o) > 200 then raise exception 'Organisation invalide'; end if;
  if not exists (select 1 from plans where id = p_plan) then raise exception 'Forfait invalide'; end if;
  if p_status not in ('trial','active','revoked') then raise exception 'Statut invalide'; end if;
  insert into subscriptions(org, plan, status, started_at, expires_at, trial_days, updated_at,
                            paypal_subscription, stripe_status, cancel_at_period_end, source)
  values (o, p_plan, p_status, now(), p_expires, case when p_status = 'trial' then p_trial_days end, now(),
          p_paypal_sub, p_paypal_status, coalesce(p_cancel, false), 'paypal')
  on conflict (org) do update set plan = excluded.plan, status = excluded.status, expires_at = excluded.expires_at,
    trial_days = coalesce(excluded.trial_days, subscriptions.trial_days),
    paypal_subscription = excluded.paypal_subscription, stripe_status = excluded.stripe_status,
    cancel_at_period_end = excluded.cancel_at_period_end, source = 'paypal', updated_at = now();
  perform public.log_event('paypal.sync', o, jsonb_build_object('plan', p_plan, 'status', p_status, 'paypal', p_paypal_status));
end $$;

-- Identifiants de paiement d'un forfait (Stripe / PayPal), lisibles par l'utilisateur connecté pour lancer un paiement
create or replace function public.plan_payment_ids(p_plan text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('stripe_price_id', stripe_price_id, 'paypal_plan_id', paypal_plan_id) from plans where id = p_plan and active and not quote_only $$;
revoke execute on function public.plan_payment_ids(text) from public, anon;
grant execute on function public.plan_payment_ids(text) to authenticated;

-- Recherche d'un forfait à partir de l'identifiant Stripe/PayPal (webhooks, serveur uniquement)
create or replace function public.plan_for_stripe_price(p_id text) returns text
language sql stable security definer set search_path = public as $$ select id from plans where stripe_price_id = p_id limit 1 $$;
create or replace function public.plan_for_paypal(p_id text) returns text
language sql stable security definer set search_path = public as $$ select id from plans where paypal_plan_id = p_id limit 1 $$;
revoke execute on function public.plan_for_stripe_price(text), public.plan_for_paypal(text) from public, anon, authenticated;
grant execute on function public.plan_for_stripe_price(text), public.plan_for_paypal(text) to service_role;

-- Les anciennes fonctions d'abonnement suivent désormais le catalogue du fondateur
create or replace function public.founder_set_subscription(p_org text, p_plan text, p_status text, p_days int)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(trim(coalesce(p_org, '')));
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if o = '' or length(o) > 200 then raise exception 'Organisation invalide'; end if;
  if not exists (select 1 from plans where id = p_plan) then raise exception 'Forfait invalide'; end if;
  if p_status not in ('trial','active') then raise exception 'Statut invalide'; end if;
  if p_days is null or p_days < 1 or p_days > 3650 then raise exception 'Durée invalide'; end if;
  insert into subscriptions(org, plan, status, started_at, expires_at, trial_days, updated_at)
  values (o, p_plan, p_status, now(), now() + make_interval(days => p_days),
          case when p_status = 'trial' then p_days end, now())
  on conflict (org) do update set plan = excluded.plan, status = excluded.status,
    started_at = excluded.started_at, expires_at = excluded.expires_at,
    trial_days = excluded.trial_days, updated_at = now();
  perform public.log_event('subscription.set', o, jsonb_build_object('plan', p_plan, 'status', p_status, 'days', p_days));
end $$;

-- Essai : seulement sur un forfait public (pas « sur devis »), durée fixée par le fondateur dans le forfait
create or replace function public.start_my_trial(p_plan text)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); pl plans%rowtype;
begin
  if auth.uid() is null or o = '' then raise exception 'Connexion requise'; end if;
  select * into pl from plans where id = p_plan and active;
  if not found or pl.quote_only then raise exception 'Forfait invalide'; end if;
  if pl.trial_days < 1 then raise exception 'Ce forfait n''a pas d''essai gratuit'; end if;
  if exists (select 1 from subscriptions where org = o) then
    raise exception 'Un abonnement ou un essai existe déjà pour cette organisation';
  end if;
  insert into subscriptions(org, plan, status, expires_at, trial_days)
  values (o, p_plan, 'trial', now() + make_interval(days => pl.trial_days), pl.trial_days);
  perform public.log_event('trial.start', o, jsonb_build_object('plan', p_plan));
end $$;
