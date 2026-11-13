-- =========================================================================
-- CANDIDAX — Script 10 : Candidax Apply (offres, candidatures, CV partagés)
-- À exécuter dans Supabase > SQL Editor. Sans danger si relancé.
-- =========================================================================

-- Vrai partage entre appareils : l'entreprise publie ses offres, les
-- candidats les voient, les candidatures (lien, QR code ou plateforme)
-- arrivent chez l'entreprise propriétaire — et seulement chez elle.

-- Fonction : "ce propriétaire d'offre fait-il partie de MON organisation ?"
create or replace function public.same_org(owner uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select owner = auth.uid()
      or exists (
        select 1 from profiles a join profiles b on a.org_id = b.org_id
        where a.id = owner and b.id = auth.uid()
      );
$$;

-- 1) OFFRES PUBLIQUES (lisibles par tous : page de candidature, liste candidats)
create table if not exists job_offers (
  uid uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  company text not null,
  country text not null default '',
  title text not null,
  description text not null default '',
  deadline date,
  status text not null default 'active' check (status in ('active','paused','closed')),
  criteria jsonb not null default '[]',
  brand jsonb not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint job_offers_len check (char_length(title) <= 200 and char_length(description) <= 8000)
);
alter table job_offers enable row level security;
drop policy if exists "job_offers lecture publique" on job_offers;
create policy "job_offers lecture publique" on job_offers for select using (true);
drop policy if exists "job_offers creation" on job_offers;
create policy "job_offers creation" on job_offers for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists "job_offers modification" on job_offers;
create policy "job_offers modification" on job_offers for update to authenticated using (public.same_org(owner_id)) with check (public.same_org(owner_id));
drop policy if exists "job_offers suppression" on job_offers;
create policy "job_offers suppression" on job_offers for delete to authenticated using (public.same_org(owner_id));

-- 2) DONNÉES PRIVÉES DE L'OFFRE (grille de points, candidats, tests…) — organisation seulement
create table if not exists offer_data (
  uid uuid primary key references job_offers(uid) on delete cascade,
  owner_id uuid not null references auth.users(id) on delete cascade,
  data jsonb not null default '{}',
  updated_at timestamptz not null default now()
);
alter table offer_data enable row level security;
drop policy if exists "offer_data organisation" on offer_data;
create policy "offer_data organisation" on offer_data for all to authenticated
  using (public.same_org(owner_id)) with check (public.same_org(owner_id));

-- 3) CANDIDATURES
create table if not exists job_applications (
  id uuid primary key default gen_random_uuid(),
  offer_uid uuid not null references job_offers(uid) on delete cascade,
  applicant_id uuid references auth.users(id) on delete set null,
  number text not null,
  name text not null,
  email text not null,
  phone text not null default '',
  education text not null default '',
  experience text not null default '',
  skills text not null default '',
  cover_letter text not null default '',
  cv_text text not null default '',
  cv_path text not null default '',
  consent boolean not null,
  source text not null default 'lien',
  created_at timestamptz not null default now(),
  constraint app_consent check (consent = true),
  constraint app_len check (
    char_length(name) between 1 and 200 and char_length(email) between 3 and 320
    and char_length(cv_text) <= 200000 and char_length(cover_letter) <= 10000
    and char_length(education) <= 4000 and char_length(experience) <= 8000 and char_length(skills) <= 3000)
);
create unique index if not exists job_applications_unique on job_applications (offer_uid, lower(email));
create index if not exists job_applications_offer on job_applications (offer_uid, created_at);
alter table job_applications enable row level security;

drop policy if exists "candidature : dépôt" on job_applications;
create policy "candidature : dépôt" on job_applications for insert to anon, authenticated
  with check (
    consent
    and (applicant_id is null or applicant_id = auth.uid())
    and exists (select 1 from job_offers o where o.uid = offer_uid and o.status = 'active'
                and (o.deadline is null or o.deadline >= current_date))
  );
drop policy if exists "candidature : lecture entreprise" on job_applications;
create policy "candidature : lecture entreprise" on job_applications for select to authenticated
  using (exists (select 1 from job_offers o where o.uid = offer_uid and public.same_org(o.owner_id)));
drop policy if exists "candidature : lecture candidat" on job_applications;
create policy "candidature : lecture candidat" on job_applications for select to authenticated
  using (applicant_id = auth.uid());

-- 4) STOCKAGE DES CV (PDF, privé, 5 Mo max)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('cvs', 'cvs', false, 5242880, array['application/pdf'])
on conflict (id) do update set public = false, file_size_limit = 5242880, allowed_mime_types = array['application/pdf'];

drop policy if exists "cvs : dépôt sur offre active" on storage.objects;
create policy "cvs : dépôt sur offre active" on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'cvs' and exists (
    select 1 from job_offers o where o.uid::text = (storage.foldername(name))[1] and o.status = 'active'));
drop policy if exists "cvs : lecture entreprise" on storage.objects;
create policy "cvs : lecture entreprise" on storage.objects for select to authenticated
  using (bucket_id = 'cvs' and exists (
    select 1 from job_offers o where o.uid::text = (storage.foldername(name))[1] and public.same_org(o.owner_id)));
