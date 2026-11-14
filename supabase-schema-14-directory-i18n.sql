-- =========================================================================
-- CANDIDAX — Script 14 : ANNUAIRE FONDATEUR + TRADUCTIONS PARTAGÉES
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 13.
-- Peut être relancé sans danger.
-- =========================================================================

-- 1) Compteurs par compte (offres publiées / candidatures) pour le fondateur
create or replace function public.founder_directory_counts()
returns table(email text, offers bigint, apps bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return query
    select p.email,
           (select count(*) from job_offers o where o.owner_id = p.id),
           (select count(*) from job_applications a where a.applicant_id = p.id)
    from profiles p where not p.is_founder;
end $$;

-- 2) Traductions de l'interface partagées entre tous les appareils
create table if not exists ui_translations (
  lang text not null check (lang in ('en','zh','it','de','ja','ko')),
  src text not null check (length(src) <= 600),
  txt text not null check (length(txt) <= 900),
  updated_at timestamptz not null default now(),
  primary key (lang, src)
);
alter table ui_translations enable row level security;
drop policy if exists "traductions : lecture" on ui_translations;
create policy "traductions : lecture" on ui_translations for select to authenticated using (true);
revoke insert, update, delete on ui_translations from anon, authenticated;
revoke all on ui_translations from anon;

create or replace function public.founder_save_translations(p_lang text, p_items jsonb)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0; k text; v text;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if p_lang not in ('en','zh','it','de','ja','ko') then raise exception 'Langue invalide'; end if;
  if jsonb_typeof(p_items) <> 'object' then raise exception 'Format invalide'; end if;
  for k, v in select key, value #>> '{}' from jsonb_each(p_items) loop
    exit when n >= 300;
    if k is null or v is null or length(k) > 600 or length(v) > 900 or length(trim(v)) = 0 then continue; end if;
    insert into ui_translations(lang, src, txt) values (p_lang, k, v)
    on conflict (lang, src) do update set txt = excluded.txt, updated_at = now();
    n := n + 1;
  end loop;
  return n;
end $$;

revoke execute on function public.founder_directory_counts(), public.founder_save_translations(text, jsonb) from public, anon;
grant execute on function public.founder_directory_counts(), public.founder_save_translations(text, jsonb) to authenticated;
