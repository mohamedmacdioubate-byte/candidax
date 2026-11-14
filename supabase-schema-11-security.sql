-- =========================================================================
-- CANDIDAX — Script 11 : DURCISSEMENT DE LA SÉCURITÉ
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 10.
-- Peut être relancé sans danger.
--
-- Corrige :
--  1. Élévation de privilèges : un utilisateur pouvait se déclarer fondateur,
--     changer son forfait ou s'auto-vérifier en modifiant son propre profil.
--  2. Intrusion d'organisation : l'inscription acceptait n'importe quel
--     org_id fourni par le navigateur (accès aux offres/candidatures d'autrui).
--  3. Codes d'invitation lisibles par tout le monde.
--  4. E-mails, téléphones et contacts de tous les profils lisibles par tous.
--  5. Spam de candidatures (limite de débit).
-- Ajoute : journal d'audit infalsifiable, export et suppression des données
-- (RGPD), purge de conservation, limites sur les photos.
-- =========================================================================

-- ---------- Fonctions d'aide (SECURITY DEFINER : contournent la RLS sans récursion) ----------
create or replace function public.is_founder() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_founder from profiles where id = auth.uid()), false);
$$;
create or replace function public.my_org() returns text
language sql stable security definer set search_path = public as $$
  select org_id from profiles where id = auth.uid();
$$;
create or replace function public.applied_to_my_org(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from job_applications a join job_offers o on o.uid = a.offer_uid
    where a.applicant_id = pid and public.same_org(o.owner_id));
$$;

-- ---------- 1) PROFILS : lecture restreinte ----------
drop policy if exists "Lecture publique des profils (nom affiché sur les offres)" on profiles;
drop policy if exists "profil : lecture du sien" on profiles;
create policy "profil : lecture du sien" on profiles for select using (id = auth.uid());
drop policy if exists "profil : lecture fondateur" on profiles;
create policy "profil : lecture fondateur" on profiles for select using (public.is_founder());
drop policy if exists "profil : lecture organisation" on profiles;
create policy "profil : lecture organisation" on profiles for select using (org_id is not null and org_id = public.my_org());
drop policy if exists "profil : lecture publique volontaire" on profiles;
create policy "profil : lecture publique volontaire" on profiles for select using (is_public = true);
drop policy if exists "profil : lecture candidats ayant postulé chez moi" on profiles;
create policy "profil : lecture candidats ayant postulé chez moi" on profiles for select to authenticated using (public.applied_to_my_org(id));

-- Visiteurs non connectés : seulement des colonnes non sensibles (jamais e-mail, téléphone, contact)
revoke select on profiles from anon;
grant select (id, name, role, city, country, headline, bio, skills, is_public, avatar_url, verified_status, created_at) on profiles to anon;

-- Mise à jour : son propre profil, ou n'importe lequel pour le fondateur
drop policy if exists "Un utilisateur modifie son propre profil" on profiles;
create policy "Un utilisateur modifie son propre profil" on profiles for update using (auth.uid() = id) with check (auth.uid() = id);
drop policy if exists "Le fondateur peut modifier n'importe quel profil" on profiles;
create policy "Le fondateur peut modifier n'importe quel profil" on profiles for update using (public.is_founder());

-- Garde-fou : un non-fondateur ne peut JAMAIS modifier ces colonnes sensibles
create or replace function public.profiles_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return new; end if;            -- éditeur SQL / maintenance
  if public.is_founder() then return new; end if;
  new.is_founder := old.is_founder;
  new.email := old.email;
  new.role := old.role;
  new.plan := old.plan;
  new.plan_expires_at := old.plan_expires_at;
  new.trial_started_at := old.trial_started_at;
  if coalesce(current_setting('candidax.allow_org', true), '') <> '1' then
    new.org_id := old.org_id; new.org_role := old.org_role;
  end if;
  if coalesce(current_setting('candidax.allow_role', true), '') <> '1' then
    new.secondary_role := old.secondary_role;
  end if;
  -- vérification : l'utilisateur peut seulement DEMANDER (none/rejected -> pending)
  if new.verified_status is distinct from old.verified_status
     and not (new.verified_status = 'pending' and old.verified_status in ('none','rejected')) then
    new.verified_status := old.verified_status;
  end if;
  return new;
end;
$$;
drop trigger if exists profiles_guard_trg on profiles;
create trigger profiles_guard_trg before update on profiles for each row execute function public.profiles_guard();

-- ---------- 2) INSCRIPTION : l'organisation est décidée par le serveur ----------
create table if not exists org_invites (
  id bigint generated always as identity primary key,
  org_id text not null, code text not null unique,
  created_by uuid references profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table org_invites enable row level security;
drop policy if exists "Un code est lisible par tous (nécessaire pour rejoindre)" on org_invites;
drop policy if exists "invitation : lecture par l'organisation" on org_invites;
create policy "invitation : lecture par l'organisation" on org_invites for select to authenticated using (org_id = public.my_org());
-- création uniquement via create_invite() (codes aléatoires forts, propriétaire seulement)
drop policy if exists "Un membre de l'organisation peut créer un code pour SON organisation" on org_invites;
drop policy if exists "invitation : suppression par l'organisation" on org_invites;
drop policy if exists "Un membre de l'organisation peut révoquer un code de SON organisation" on org_invites;
create policy "invitation : suppression par l'organisation" on org_invites for delete to authenticated using (org_id = public.my_org());

create or replace function public.create_invite() returns text
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; c text;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.org_id is null then raise exception 'Non autorisé'; end if;
  if coalesce(me.org_role,'owner') <> 'owner' then raise exception 'Seul le propriétaire peut inviter'; end if;
  c := upper(substr(replace(gen_random_uuid()::text,'-',''),1,12));
  insert into org_invites(org_id, code, created_by) values (me.org_id, c, me.id);
  insert into audit_logs(actor, actor_email, action, target) values (me.id, me.email, 'org.invite_created', me.org_id);
  return c;
end;
$$;
create or replace function public.check_invite(c text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from org_invites where code = upper(trim(c)));
$$;

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare inv text; o text; r text;
begin
  inv := nullif(upper(trim(coalesce(new.raw_user_meta_data->>'invite_code',''))),'');
  if inv is not null then
    select org_id into o from org_invites where code = inv;
    if o is null then raise exception 'Code d''invitation invalide'; end if;
    r := 'recruteur';
  else
    o := new.email; r := 'owner';                           -- JAMAIS lu depuis le navigateur
  end if;
  insert into public.profiles (id, email, name, role, country, city, phone, org_id, org_role, language)
  values (new.id, new.email,
    left(coalesce(new.raw_user_meta_data->>'name',''), 200),
    case when new.raw_user_meta_data->>'role' = 'entreprise' then 'entreprise' else 'candidat' end,
    left(new.raw_user_meta_data->>'country', 80), left(new.raw_user_meta_data->>'city', 120), left(new.raw_user_meta_data->>'phone', 40),
    o, r,
    case when new.raw_user_meta_data->>'language' in ('fr','en','zh','it','de','ja','ko') then new.raw_user_meta_data->>'language' else 'fr' end);
  return new;
end;
$$;

-- Ajouter un second rôle (candidat + entreprise sur le même e-mail) : contrôlé côté serveur
create or replace function public.add_secondary_role(wanted text) returns void
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null then raise exception 'Non connecté'; end if;
  if wanted not in ('candidat','entreprise') or wanted = me.role then raise exception 'Rôle invalide'; end if;
  perform set_config('candidax.allow_role','1',true);
  perform set_config('candidax.allow_org','1',true);
  update profiles set secondary_role = wanted,
         org_id = case when wanted = 'entreprise' and org_id is null then email else org_id end,
         org_role = case when wanted = 'entreprise' and org_id is null then 'owner' else org_role end
   where id = me.id;
  insert into audit_logs(actor, actor_email, action, target) values (me.id, me.email, 'account.second_role', wanted);
end;
$$;

-- Connaître les rôles d'un e-mail AVANT connexion (sans exposer le reste du profil)
create or replace function public.account_roles(em text) returns table(role text, secondary_role text)
language sql stable security definer set search_path = public as $$
  select p.role, p.secondary_role from profiles p where lower(p.email) = lower(em) limit 1;
$$;

-- ---------- 3) JOURNAL D'AUDIT (lecture fondateur uniquement, écriture via fonctions) ----------
create table if not exists audit_logs (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid, actor_email text, action text not null, target text, meta jsonb not null default '{}'
);
create index if not exists audit_logs_at on audit_logs (at desc);
alter table audit_logs enable row level security;
drop policy if exists "audit : lecture fondateur" on audit_logs;
create policy "audit : lecture fondateur" on audit_logs for select to authenticated using (public.is_founder());
revoke insert, update, delete on audit_logs from anon, authenticated;

create or replace function public.log_event(act text, tgt text default null, m jsonb default '{}') returns void
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; recent int;
begin
  if auth.uid() is null then return; end if;
  select * into me from profiles where id = auth.uid();
  select count(*) into recent from audit_logs where actor = auth.uid() and at > now() - interval '1 minute';
  if recent > 120 then return; end if;
  insert into audit_logs(actor, actor_email, action, target, meta)
  values (auth.uid(), me.email, left(act,80), left(tgt,200), case when length(coalesce(m::text,'')) > 2000 then '{}'::jsonb else coalesce(m,'{}') end);
end;
$$;

-- Journalisation serveur (impossible à contourner depuis le navigateur)
create or replace function public.audit_profiles() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.is_founder is distinct from old.is_founder then
    insert into audit_logs(actor, actor_email, action, target, meta) values (auth.uid(), (select email from profiles where id = auth.uid()), 'founder.flag_changed', new.email, jsonb_build_object('to', new.is_founder));
  end if;
  if new.verified_status is distinct from old.verified_status then
    insert into audit_logs(actor, actor_email, action, target, meta) values (auth.uid(), (select email from profiles where id = auth.uid()), 'verification.'||new.verified_status, new.email, '{}');
  end if;
  if new.plan is distinct from old.plan or new.org_id is distinct from old.org_id then
    insert into audit_logs(actor, actor_email, action, target, meta) values (auth.uid(), (select email from profiles where id = auth.uid()), 'profile.plan_or_org_changed', new.email, jsonb_build_object('plan', new.plan, 'org', new.org_id));
  end if;
  return new;
end;
$$;
drop trigger if exists audit_profiles_trg on profiles;
create trigger audit_profiles_trg after update on profiles for each row execute function public.audit_profiles();

create or replace function public.audit_offer_delete() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into audit_logs(actor, actor_email, action, target, meta) values (auth.uid(), (select email from profiles where id = auth.uid()), 'offer.deleted', old.uid::text, jsonb_build_object('title', old.title));
  return old;
end;
$$;
drop trigger if exists audit_offer_delete_trg on job_offers;
create trigger audit_offer_delete_trg after delete on job_offers for each row execute function public.audit_offer_delete();

-- ---------- 4) ANTI-SPAM des candidatures ----------
create or replace function public.applications_rate_limit() returns trigger
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  select count(*) into n from job_applications where offer_uid = new.offer_uid and created_at > now() - interval '1 minute';
  if n >= 25 then raise exception 'Trop de candidatures en peu de temps, réessayez dans une minute.'; end if;
  return new;
end;
$$;
drop trigger if exists applications_rate_limit_trg on job_applications;
create trigger applications_rate_limit_trg before insert on job_applications for each row execute function public.applications_rate_limit();

-- ---------- 5) DROITS RGPD : export, suppression, conservation ----------
create or replace function public.export_my_data() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null then raise exception 'Non connecté'; end if;
  insert into audit_logs(actor, actor_email, action) values (me.id, me.email, 'rgpd.export');
  return jsonb_build_object(
    'exporte_le', now(),
    'profil', to_jsonb(me) - 'is_founder',
    'candidatures_deposees', coalesce((select jsonb_agg(to_jsonb(a)) from job_applications a where a.applicant_id = me.id), '[]'),
    'offres_publiees', coalesce((select jsonb_agg(to_jsonb(o)) from job_offers o where o.owner_id = me.id), '[]'));
end;
$$;

-- Chemins des CV du compte (le navigateur les supprime du stockage AVANT la suppression du compte)
create or replace function public.my_cv_paths() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(cv_path) filter (where cv_path <> ''), '{}')
  from (select cv_path from job_applications where applicant_id = auth.uid()
        union all
        select a.cv_path from job_applications a join job_offers o on o.uid = a.offer_uid where o.owner_id = auth.uid()) s;
$$;

create or replace function public.delete_my_account() returns void
language plpgsql security definer set search_path = public, auth as $$
declare me profiles%rowtype;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null then raise exception 'Non connecté'; end if;
  if me.is_founder then raise exception 'Le compte fondateur ne peut pas être supprimé ici'; end if;
  insert into audit_logs(actor, actor_email, action) values (null, me.email, 'rgpd.account_deleted');
  delete from job_applications where applicant_id = me.id;
  delete from job_offers where owner_id = me.id;
  delete from auth.users where id = me.id;                  -- supprime aussi le profil (cascade)
end;
$$;

-- Politique de conservation : le fondateur purge les candidatures plus anciennes que N jours
create or replace function public.purge_old_applications(days int) returns text[]
language plpgsql security definer set search_path = public as $$
declare paths text[]; n int;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if days < 30 then raise exception 'Durée minimale : 30 jours'; end if;
  select coalesce(array_agg(cv_path) filter (where cv_path <> ''), '{}') into paths from job_applications where created_at < now() - make_interval(days => days);
  delete from job_applications where created_at < now() - make_interval(days => days);
  get diagnostics n = row_count;
  insert into audit_logs(actor, actor_email, action, meta) values (auth.uid(), (select email from profiles where id = auth.uid()), 'rgpd.purge', jsonb_build_object('days', days, 'deleted', n));
  return paths;
end;
$$;

-- Suppression des fichiers CV : le candidat (les siens), l'organisation propriétaire, le fondateur (purge)
drop policy if exists "cvs : suppression" on storage.objects;
create policy "cvs : suppression" on storage.objects for delete to authenticated using (
  bucket_id = 'cvs' and (
    public.is_founder()
    or exists (select 1 from job_applications a where a.cv_path = name and a.applicant_id = auth.uid())
    or exists (select 1 from job_offers o where o.uid::text = (storage.foldername(name))[1] and public.same_org(o.owner_id))));

-- ---------- 6) PHOTOS DE PROFIL : taille et types limités ----------
update storage.buckets set file_size_limit = 2097152, allowed_mime_types = array['image/jpeg','image/png','image/webp'] where id = 'avatars';

-- ---------- Droits d'exécution : seulement ce qui est nécessaire ----------
revoke execute on function public.export_my_data(), public.delete_my_account(), public.my_cv_paths(), public.create_invite(), public.add_secondary_role(text),
  public.log_event(text,text,jsonb), public.purge_old_applications(int) from public, anon;
grant execute on function public.export_my_data(), public.delete_my_account(), public.my_cv_paths(), public.create_invite(), public.add_secondary_role(text),
  public.log_event(text,text,jsonb), public.purge_old_applications(int) to authenticated;
grant execute on function public.check_invite(text), public.account_roles(text) to anon, authenticated;
