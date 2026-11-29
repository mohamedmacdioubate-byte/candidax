-- =====================================================================
-- CANDIDAX — Script 22 : durcissement de sécurité (relecture avant lancement)
-- À exécuter en dernier (après 21). Peut être relancé sans risque.
-- =====================================================================

-- 1) Droits sur les tables : on retire tout ce qui n'est pas nécessaire (en plus des règles RLS)
revoke truncate, references, trigger on all tables in schema public from anon, authenticated;
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
-- ... puis on redonne uniquement ce que le site public utilise :
grant select on job_offers to anon;                 -- page de candidature publique (offres actives)
grant insert on job_applications to anon;           -- dépôt de candidature sans compte
grant select (id, name, role, headline, bio, skills, city, country, avatar_url, is_public, verified_status, created_at) on profiles to anon;  -- profils publics volontaires, colonnes non sensibles
-- les futures tables ne seront plus ouvertes à anon par défaut
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;

-- 2) Fonctions de déclencheur : jamais appelables comme des API
revoke execute on function public._app_created_emit(), public._enforce_offers_quota(), public.applications_rate_limit(),
  public.audit_offer_delete(), public.audit_profiles(), public.handle_new_user(), public.profiles_guard()
  from public, anon, authenticated;

-- 3) CV : un candidat peut supprimer son propre CV (la politique comparait au nom du candidat au lieu du chemin du fichier)
drop policy if exists "cvs : suppression" on storage.objects;
create policy "cvs : suppression" on storage.objects for delete to authenticated
  using (bucket_id = 'cvs' and (
    public.is_founder()
    or exists (select 1 from job_applications a where a.cv_path = storage.objects.name and a.applicant_id = auth.uid())
    or exists (select 1 from job_offers o where o.uid::text = (storage.foldername(storage.objects.name))[1] and public.same_org(o.owner_id))));

-- Le candidat peut lire (et donc supprimer) le CV qu'il a déposé avec son compte
drop policy if exists "cvs : lecture par le candidat" on storage.objects;
create policy "cvs : lecture par le candidat" on storage.objects for select to authenticated
  using (bucket_id = 'cvs' and exists (select 1 from job_applications a where a.cv_path = storage.objects.name and a.applicant_id = auth.uid()));
