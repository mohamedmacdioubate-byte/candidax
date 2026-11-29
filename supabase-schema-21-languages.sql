-- =====================================================================
-- CANDIDAX — Script 21 : langues supplémentaires (espagnol, portugais, arabe)
-- À exécuter APRÈS le script 14. Peut être relancé sans risque.
-- =====================================================================
alter table ui_translations drop constraint if exists ui_translations_lang_check;
alter table ui_translations add constraint ui_translations_lang_check
  check (lang in ('en','zh','it','de','ja','ko','es','pt','ar'));

create or replace function public.founder_save_translations(p_lang text, p_items jsonb)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0; k text; v text;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if p_lang not in ('en','zh','it','de','ja','ko','es','pt','ar') then raise exception 'Langue invalide'; end if;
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

-- Langue du profil : accepte aussi es / pt / ar
do $$ declare c text; begin
  for c in select conname from pg_constraint where conrelid = 'public.profiles'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%language%' loop
    execute format('alter table public.profiles drop constraint %I', c);
  end loop;
  alter table public.profiles add constraint profiles_language_check
    check (language in ('fr','en','zh','it','de','ja','ko','es','pt','ar'));
end $$;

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
    case when new.raw_user_meta_data->>'language' in ('fr','en','zh','it','de','ja','ko','es','pt','ar') then new.raw_user_meta_data->>'language' else 'fr' end);
  return new;
end;
$$;
