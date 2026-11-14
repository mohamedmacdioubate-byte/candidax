-- =========================================================================
-- CANDIDAX — Script 12 : ABONNEMENTS CÔTÉ SERVEUR
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 11.
-- Peut être relancé sans danger.
--
-- Avant : l'état des abonnements vivait dans le navigateur (modifiable).
-- Maintenant : table protégée. Seul le fondateur peut activer, renouveler ou
-- révoquer. Une entreprise ne peut démarrer qu'UN essai (durée fixée ici).
-- =========================================================================

create table if not exists subscriptions (
  org text primary key,
  plan text not null default 'starter' check (plan in ('starter','pro','premium')),
  status text not null default 'trial' check (status in ('trial','active','revoked')),
  started_at timestamptz not null default now(),
  expires_at timestamptz not null,
  trial_days int,
  updated_at timestamptz not null default now()
);
alter table subscriptions enable row level security;

drop policy if exists "abonnement : lecture organisation ou fondateur" on subscriptions;
create policy "abonnement : lecture organisation ou fondateur" on subscriptions
  for select to authenticated using (org = lower(coalesce(public.my_org(), '')) or public.is_founder());
-- Aucune politique insert/update/delete : toute écriture passe par les fonctions ci-dessous.
revoke insert, update, delete on subscriptions from anon, authenticated;
revoke all on subscriptions from anon;

-- Fondateur : activer / renouveler / démarrer un essai pour une organisation
create or replace function public.founder_set_subscription(p_org text, p_plan text, p_status text, p_days int)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(trim(coalesce(p_org, '')));
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if o = '' or length(o) > 200 then raise exception 'Organisation invalide'; end if;
  if p_plan not in ('starter','pro','premium') then raise exception 'Forfait invalide'; end if;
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

create or replace function public.founder_revoke_subscription(p_org text)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(trim(coalesce(p_org, '')));
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  update subscriptions set status = 'revoked', expires_at = now(), updated_at = now() where org = o;
  perform public.log_event('subscription.revoke', o);
end $$;

create or replace function public.founder_delete_subscription(p_org text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  delete from subscriptions where org = lower(trim(coalesce(p_org, '')));
  perform public.log_event('subscription.delete', p_org);
end $$;

-- Entreprise : démarrer SON essai (une seule fois par organisation, 7 jours fixés ici)
create or replace function public.start_my_trial(p_plan text)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), ''));
begin
  if auth.uid() is null or o = '' then raise exception 'Connexion requise'; end if;
  if p_plan not in ('starter','pro','premium') then raise exception 'Forfait invalide'; end if;
  if exists (select 1 from subscriptions where org = o) then
    raise exception 'Un abonnement ou un essai existe déjà pour cette organisation';
  end if;
  insert into subscriptions(org, plan, status, expires_at, trial_days)
  values (o, p_plan, 'trial', now() + interval '7 days', 7);
  perform public.log_event('trial.start', o, jsonb_build_object('plan', p_plan));
end $$;

revoke execute on function public.founder_set_subscription(text,text,text,int), public.founder_revoke_subscription(text),
  public.founder_delete_subscription(text), public.start_my_trial(text) from public, anon;
grant execute on function public.founder_set_subscription(text,text,text,int), public.founder_revoke_subscription(text),
  public.founder_delete_subscription(text), public.start_my_trial(text) to authenticated;
