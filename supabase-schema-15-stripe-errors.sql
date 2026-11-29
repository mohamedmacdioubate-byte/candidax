-- =========================================================================
-- CANDIDAX — Script 15 : PAIEMENT STRIPE AUTOMATIQUE + AGENT DE SUIVI DES ERREURS
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 14.
-- Peut être relancé sans danger.
-- =========================================================================

-- ---------- 1) Stripe : colonnes et application côté serveur ----------
alter table subscriptions add column if not exists stripe_customer text;
alter table subscriptions add column if not exists stripe_subscription text;
alter table subscriptions add column if not exists stripe_status text;
alter table subscriptions add column if not exists cancel_at_period_end boolean not null default false;
alter table subscriptions add column if not exists source text not null default 'manual';
create index if not exists subscriptions_stripe_customer_idx on subscriptions(stripe_customer);

-- Appelée UNIQUEMENT par le webhook (clé service_role). Jamais par un navigateur.
create or replace function public.stripe_apply_subscription(
  p_org text, p_plan text, p_status text, p_expires timestamptz,
  p_customer text, p_subscription text, p_stripe_status text, p_cancel boolean, p_trial_days int)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(trim(coalesce(p_org, '')));
begin
  if o = '' or length(o) > 200 then raise exception 'Organisation invalide'; end if;
  if p_plan not in ('starter','pro','premium') then raise exception 'Forfait invalide'; end if;
  if p_status not in ('trial','active','revoked') then raise exception 'Statut invalide'; end if;
  insert into subscriptions(org, plan, status, started_at, expires_at, trial_days, updated_at,
                            stripe_customer, stripe_subscription, stripe_status, cancel_at_period_end, source)
  values (o, p_plan, p_status, now(), p_expires, case when p_status = 'trial' then p_trial_days end, now(),
          p_customer, p_subscription, p_stripe_status, coalesce(p_cancel, false), 'stripe')
  on conflict (org) do update set plan = excluded.plan, status = excluded.status,
    expires_at = excluded.expires_at,
    trial_days = coalesce(excluded.trial_days, subscriptions.trial_days),
    stripe_customer = excluded.stripe_customer, stripe_subscription = excluded.stripe_subscription,
    stripe_status = excluded.stripe_status, cancel_at_period_end = excluded.cancel_at_period_end,
    source = 'stripe', updated_at = now();
  perform public.log_event('stripe.sync', o, jsonb_build_object('plan', p_plan, 'status', p_status, 'stripe', p_stripe_status));
end $$;
revoke execute on function public.stripe_apply_subscription(text,text,text,timestamptz,text,text,text,boolean,int) from public, anon, authenticated;
grant execute on function public.stripe_apply_subscription(text,text,text,timestamptz,text,text,text,boolean,int) to service_role;

-- Retrouver l'organisation d'un client Stripe (webhook, quand les métadonnées manquent)
create or replace function public.stripe_org_for_customer(p_customer text)
returns text language sql security definer set search_path = public stable as $$
  select org from subscriptions where stripe_customer = p_customer limit 1 $$;
revoke execute on function public.stripe_org_for_customer(text) from public, anon, authenticated;
grant execute on function public.stripe_org_for_customer(text) to service_role;

-- Entreprise : lire l'identifiant client Stripe de SON organisation (portail de gestion)
create or replace function public.my_stripe_customer()
returns text language sql security definer set search_path = public stable as $$
  select stripe_customer from subscriptions where org = lower(coalesce(public.my_org(), '')) limit 1 $$;
revoke execute on function public.my_stripe_customer() from public, anon;
grant execute on function public.my_stripe_customer() to authenticated;

-- ---------- 2) Agent de suivi des erreurs ----------
create table if not exists client_errors (
  id bigserial primary key,
  fingerprint text not null,
  kind text not null default 'js',           -- js | promise | api | sync | other
  message text not null,
  source text,
  page text,
  app_version text,
  user_agent text,
  user_id uuid,
  count int not null default 1,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  status text not null default 'open' check (status in ('open','auto_fixed','resolved','ignored')),
  auto_action text,                          -- réparation automatique tentée
  ai_diagnosis text
);
create unique index if not exists client_errors_fp_idx on client_errors(fingerprint);
alter table client_errors enable row level security;
revoke all on client_errors from anon, authenticated;

-- limitation : 40 signalements / heure / utilisateur
create table if not exists client_error_rate (
  user_id uuid not null, bucket timestamptz not null, n int not null default 0,
  primary key (user_id, bucket));
alter table client_error_rate enable row level security;
revoke all on client_error_rate from anon, authenticated;

create or replace function public.log_client_error(
  p_fingerprint text, p_kind text, p_message text, p_source text, p_page text,
  p_version text, p_ua text, p_auto_action text)
returns void language plpgsql security definer set search_path = public as $$
declare b timestamptz := date_trunc('hour', now()); n int; fp text := left(coalesce(p_fingerprint, ''), 80);
begin
  if auth.uid() is null then return; end if;
  if fp = '' then return; end if;
  insert into client_error_rate(user_id, bucket, n) values (auth.uid(), b, 1)
  on conflict (user_id, bucket) do update set n = client_error_rate.n + 1 returning client_error_rate.n into n;
  if n > 40 then return; end if;
  delete from client_error_rate where bucket < now() - interval '2 days';
  insert into client_errors(fingerprint, kind, message, source, page, app_version, user_agent, user_id, status, auto_action)
  values (fp, left(coalesce(p_kind, 'js'), 20), left(coalesce(p_message, ''), 500), left(p_source, 300),
          left(p_page, 100), left(p_version, 40), left(p_ua, 200), auth.uid(),
          case when p_auto_action is not null and p_auto_action <> '' then 'auto_fixed' else 'open' end,
          nullif(left(p_auto_action, 120), ''))
  on conflict (fingerprint) do update set
    count = client_errors.count + 1, last_seen = now(),
    auto_action = coalesce(nullif(left(p_auto_action, 120), ''), client_errors.auto_action),
    status = case when client_errors.status = 'resolved' and now() - client_errors.last_seen > interval '0 seconds'
                  then 'open' else client_errors.status end;
end $$;
revoke execute on function public.log_client_error(text,text,text,text,text,text,text,text) from public, anon;
grant execute on function public.log_client_error(text,text,text,text,text,text,text,text) to authenticated;

create or replace function public.founder_list_errors(p_status text default null)
returns table(id bigint, fingerprint text, kind text, message text, source text, page text, app_version text,
              count int, first_seen timestamptz, last_seen timestamptz, status text, auto_action text, ai_diagnosis text)
language plpgsql security definer set search_path = public stable as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return query select e.id, e.fingerprint, e.kind, e.message, e.source, e.page, e.app_version, e.count,
    e.first_seen, e.last_seen, e.status, e.auto_action, e.ai_diagnosis
    from client_errors e where p_status is null or e.status = p_status
    order by (e.status = 'open') desc, e.last_seen desc limit 200;
end $$;

create or replace function public.founder_set_error(p_id bigint, p_status text, p_diag text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if p_status not in ('open','auto_fixed','resolved','ignored') then raise exception 'Statut invalide'; end if;
  update client_errors set status = p_status, ai_diagnosis = coalesce(left(p_diag, 4000), ai_diagnosis) where id = p_id;
end $$;

create or replace function public.founder_clear_errors()
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  delete from client_errors where status in ('resolved','ignored','auto_fixed') and last_seen < now() - interval '1 day';
end $$;

revoke execute on function public.founder_list_errors(text), public.founder_set_error(bigint,text,text),
  public.founder_clear_errors() from public, anon;
grant execute on function public.founder_list_errors(text), public.founder_set_error(bigint,text,text),
  public.founder_clear_errors() to authenticated;
