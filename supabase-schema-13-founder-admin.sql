-- =========================================================================
-- CANDIDAX — Script 13 : ADMINISTRATION FONDATEUR (suspendre / supprimer)
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 12.
-- Peut être relancé sans danger.
--
-- Ajoute : suspension réelle d'un compte (connexion bloquée côté Supabase Auth),
-- suppression d'un compte par le fondateur, et statistiques exactes de la plateforme.
-- =========================================================================

create table if not exists account_status (
  uid uuid primary key,
  suspended boolean not null default false,
  reason text,
  at timestamptz not null default now()
);
alter table account_status enable row level security;
drop policy if exists "statut : lecture du sien ou fondateur" on account_status;
create policy "statut : lecture du sien ou fondateur" on account_status
  for select to authenticated using (uid = auth.uid() or public.is_founder());
revoke insert, update, delete on account_status from anon, authenticated;
revoke all on account_status from anon;

create or replace function public.founder_set_suspended(target uuid, flag boolean, why text default null)
returns void language plpgsql security definer set search_path = public, auth as $$
declare t profiles%rowtype;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select * into t from profiles where id = target;
  if t.id is null then raise exception 'Compte introuvable'; end if;
  if t.id = auth.uid() or t.is_founder then raise exception 'Ce compte ne peut pas être suspendu'; end if;
  insert into account_status(uid, suspended, reason, at) values (target, flag, left(why, 200), now())
  on conflict (uid) do update set suspended = excluded.suspended, reason = excluded.reason, at = now();
  -- Blocage réel de la connexion (Supabase Auth) + fermeture des sessions ouvertes
  update auth.users set banned_until = case when flag then 'infinity'::timestamptz else null end where id = target;
  if flag then
    begin delete from auth.refresh_tokens where user_id = target::text; exception when others then null; end;
    begin delete from auth.sessions where user_id = target; exception when others then null; end;
  end if;
  perform public.log_event(case when flag then 'account.suspend' else 'account.reactivate' end, t.email);
end $$;

-- Suppression d'un compte par le fondateur : renvoie les chemins des CV à effacer du stockage
create or replace function public.founder_delete_account(target uuid)
returns text[] language plpgsql security definer set search_path = public, auth as $$
declare t profiles%rowtype; paths text[];
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select * into t from profiles where id = target;
  if t.id is null then raise exception 'Compte introuvable'; end if;
  if t.id = auth.uid() or t.is_founder then raise exception 'Ce compte ne peut pas être supprimé'; end if;
  select coalesce(array_agg(cv_path) filter (where cv_path <> ''), '{}') into paths from (
    select cv_path from job_applications where applicant_id = target
    union all
    select a.cv_path from job_applications a join job_offers o on o.uid = a.offer_uid where o.owner_id = target) s;
  perform public.log_event('account.delete', t.email);
  delete from job_applications where applicant_id = target;
  delete from job_offers where owner_id = target;
  delete from subscriptions where org = lower(t.email);
  delete from account_status where uid = target;
  delete from auth.users where id = target;       -- supprime aussi le profil (cascade)
  return paths;
end $$;

-- Statistiques exactes (le tableau de bord ne dépend plus du navigateur)
create or replace function public.founder_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return jsonb_build_object(
    'entreprises', (select count(*) from profiles where role = 'entreprise' and not is_founder),
    'candidats', (select count(*) from profiles where role = 'candidat'),
    'suspendus', (select count(*) from account_status where suspended),
    'offres', (select count(*) from job_offers),
    'candidatures', (select count(*) from job_applications));
end $$;

revoke execute on function public.founder_set_suspended(uuid,boolean,text), public.founder_delete_account(uuid), public.founder_stats() from public, anon;
grant execute on function public.founder_set_suspended(uuid,boolean,text), public.founder_delete_account(uuid), public.founder_stats() to authenticated;
