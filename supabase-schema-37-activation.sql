-- =====================================================================
-- CANDIDAX — Script 37 : activation et mesure d'usage (sans service tiers : tout reste dans VOTRE base)
-- À exécuter APRÈS le script 36. Relançable sans danger.
-- • Parcours de démarrage de l'entreprise, calculé à partir de ses VRAIES données (jamais de case cochée à la main).
-- • Événements d'usage minimaux (liste blanche, 1 par jour et par utilisateur) : aucun contenu de CV ni donnée de candidat.
-- • Tableau « Activation & rétention » pour le fondateur.
-- =====================================================================
create table if not exists usage_events (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  org text,
  name text not null check (name in ('app_open','apply_link_opened','onboarding_dismissed','onboarding_done')),
  day date not null default current_date,
  created_at timestamptz not null default now(),
  unique (user_id, name, day)
);
create index if not exists usage_events_day_idx on usage_events(day, name);
alter table usage_events enable row level security;
revoke all on usage_events from anon, authenticated;

create or replace function public.track_event(p_name text) returns void
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype;
begin
  if auth.uid() is null then return; end if;
  if p_name not in ('app_open','apply_link_opened','onboarding_dismissed','onboarding_done') then return; end if;
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.role <> 'entreprise' or coalesce(me.is_founder, false) then return; end if;
  insert into usage_events(user_id, org, name) values (me.id, lower(coalesce(me.org_id, me.email)), p_name) on conflict do nothing;
end $$;

-- Étapes de démarrage de l'entreprise connectée (toutes déduites des données réelles)
create or replace function public.my_onboarding() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me profiles%rowtype; o text; s record; steps jsonb; n_off int; n_pub int; n_app int; n_manual int; n_team int; dismissed boolean; done_n int;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.role <> 'entreprise' then return jsonb_build_object('applicable', false); end if;
  o := lower(coalesce(me.org_id, me.email));
  select count(*) into n_off from offers where lower(coalesce(org_id, '')) = o or company_id = me.id;
  select count(*) into n_pub from job_offers jo join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = o and jo.status = 'active';
  select count(*) into n_app from job_applications a join job_offers jo on jo.uid = a.offer_uid join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = o;
  select count(*) into n_manual from offer_data d join profiles p on p.id = d.owner_id
    where lower(coalesce(p.org_id, p.email)) = o and jsonb_typeof(d.data -> 'candidates') = 'array' and jsonb_array_length(d.data -> 'candidates') > 0;
  select count(*) into n_team from profiles where lower(coalesce(org_id, '')) = o;
  select plan, status, expires_at into s from subscriptions where org = o;
  dismissed := exists (select 1 from usage_events where user_id = me.id and name = 'onboarding_dismissed');
  steps := jsonb_build_array(
    jsonb_build_object('key', 'profile',   'done', coalesce(me.phone, '') <> '' and coalesce(me.country, '') <> '' and coalesce(me.city, '') <> '', 'target', 'settings'),
    jsonb_build_object('key', 'offer',     'done', n_off > 0 or n_pub > 0, 'target', 'offers'),
    jsonb_build_object('key', 'share',     'done', exists (select 1 from usage_events where user_id = me.id and name = 'apply_link_opened') or n_app > 0, 'target', 'offers'),
    jsonb_build_object('key', 'candidate', 'done', n_app > 0 or n_manual > 0, 'target', 'offers'),
    jsonb_build_object('key', 'team',      'done', n_team > 1 or exists (select 1 from org_invites where org_id = me.org_id), 'target', 'settings', 'optional', true),
    jsonb_build_object('key', 'plan',      'done', coalesce(s.status = 'active' and s.expires_at > now(), false), 'target', 'abos'));
  select count(*) into done_n from jsonb_array_elements(steps) e where (e ->> 'done')::boolean;
  return jsonb_build_object('applicable', true, 'steps', steps, 'done', done_n, 'total', jsonb_array_length(steps), 'dismissed', dismissed, 'trial', coalesce(s.status = 'trial', false));
end $$;

-- Tableau fondateur : entonnoir d'activation, rétention, entreprises à risque
create or replace function public.founder_growth(p_days int default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d int := least(greatest(coalesce(p_days, 30), 7), 365); res jsonb;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  with orgs as (
    select lower(coalesce(org_id, email)) as org, min(created_at) as created from profiles where role = 'entreprise' and not is_founder group by 1
  ), recent as (select * from orgs where created > now() - make_interval(days => d)),
  step as (
    select r.org, r.created,
      exists (select 1 from offers x where lower(coalesce(x.org_id, '')) = r.org) or exists (select 1 from job_offers jo join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = r.org) as has_offer,
      exists (select 1 from job_applications a join job_offers jo on jo.uid = a.offer_uid join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = r.org) as has_app,
      exists (select 1 from subscriptions s where s.org = r.org and s.status = 'active' and s.expires_at > now()) as paying
    from recent r)
  select jsonb_build_object(
    'days', d,
    'signups', (select count(*) from recent),
    'with_offer', (select count(*) from step where has_offer),
    'with_application', (select count(*) from step where has_app),
    'paying', (select count(*) from step where paying),
    'stalled', (select count(*) from step where not has_offer and created < now() - interval '7 days'),
    'weekly_active', (select count(distinct user_id) from usage_events where name = 'app_open' and day >= current_date - 6),
    'prev_weekly_active', (select count(distinct user_id) from usage_events where name = 'app_open' and day between current_date - 13 and current_date - 7),
    'monthly_active', (select count(distinct user_id) from usage_events where name = 'app_open' and day >= current_date - 29),
    'trials_ending', (select count(*) from subscriptions where status = 'trial' and expires_at between now() and now() + interval '3 days'),
    'expired_unpaid', (select count(*) from subscriptions where status in ('trial','active') and expires_at < now() and expires_at > now() - interval '30 days'),
    'stalled_list', coalesce((select jsonb_agg(x) from (select org, created from step where not has_offer and created < now() - interval '7 days' order by created desc limit 20) x), '[]'),
    'tracking_since', (select min(created_at) from usage_events)
  ) into res;
  return res;
end $$;

revoke execute on function public.track_event(text), public.my_onboarding(), public.founder_growth(int) from public, anon;
grant execute on function public.track_event(text), public.my_onboarding(), public.founder_growth(int) to authenticated;
