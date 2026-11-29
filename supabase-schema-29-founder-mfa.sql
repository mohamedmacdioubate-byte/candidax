-- =====================================================================
-- CANDIDAX — Script 29 : double authentification (MFA) du fondateur, appliquée par la base
-- À exécuter APRÈS le script 28. Relançable sans danger.
--
-- Principe : tant que l'application de la MFA est « désactivée », rien ne change pour vous
-- (aucun risque de blocage). Dès que vous avez enrôlé votre application d'authentification
-- (écran de l'application Founder) et que vous cliquez sur « Rendre la MFA obligatoire »,
-- la base refuse TOUTES les fonctions fondateur pour une session sans MFA (niveau aal1).
-- Le retour en arrière ne se fait que depuis l'éditeur SQL (voir LANCEMENT.md).
-- =====================================================================

create table if not exists platform_settings (
  key text primary key check (key ~ '^[a-z0-9_]{1,60}$'),
  value text not null check (char_length(value) <= 300),
  updated_at timestamptz not null default now()
);
alter table platform_settings enable row level security;
revoke all on platform_settings from anon, authenticated;
insert into platform_settings(key, value) values ('founder_require_mfa', 'false') on conflict (key) do nothing;

-- Empreinte des facteurs MFA du compte (liste triée des identifiants de facteurs TOTP validés)
create or replace function public._mfa_factor_set(p_user uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(string_agg(id::text, ',' order by id::text), '') from auth.mfa_factors
  where user_id = p_user and factor_type = 'totp' and status = 'verified' $$;
revoke execute on function public._mfa_factor_set(uuid) from public, anon, authenticated;

create or replace function public._mfa_enforced() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select value = 'true' from platform_settings where key = 'founder_require_mfa'), false) $$;
revoke execute on function public._mfa_enforced() from public, anon, authenticated;

-- is_founder() : drapeau du profil ET, si la MFA est obligatoire, session de niveau aal2 (MFA validée)
create or replace function public.is_founder() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_founder from profiles where id = auth.uid()), false)
     and (not public._mfa_enforced()
          or (coalesce(auth.jwt() ->> 'aal', '') = 'aal2'
              -- anti-ajout/remplacement de facteur : un facteur enrôlé APRÈS l'imposition (par quelqu'un qui n'a que le mot de passe)
              -- change l'empreinte et n'ouvre pas l'accès. Ajouter un appareil de secours se fait depuis l'éditeur SQL.
              and public._mfa_factor_set(auth.uid()) = coalesce((select value from platform_settings where key = 'founder_factor_set'), '#')));
$$;

-- État de sécurité du compte fondateur (appelable en aal1 : sert à afficher l'écran d'enrôlement)
create or replace function public.founder_security_state() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare flagged boolean;
begin
  select coalesce(is_founder, false) into flagged from profiles where id = auth.uid();
  if not coalesce(flagged, false) then return jsonb_build_object('is_founder', false); end if;
  return jsonb_build_object(
    'is_founder', true,
    'aal', coalesce(auth.jwt() ->> 'aal', 'aal1'),
    'mfa_enforced', public._mfa_enforced(),
    'server_accepts', public.is_founder(),
    'has_verified_factor', exists (select 1 from auth.mfa_factors where user_id = auth.uid() and factor_type = 'totp' and status = 'verified'));
end $$;

-- Rend la MFA obligatoire : exige une session aal2 ET un facteur vérifié (impossible de se bloquer par erreur)
create or replace function public.founder_enforce_mfa() returns void
language plpgsql security definer set search_path = public as $$
begin
  if not coalesce((select is_founder from profiles where id = auth.uid()), false) then raise exception 'Réservé au fondateur'; end if;
  if coalesce(auth.jwt() ->> 'aal', '') <> 'aal2' then raise exception 'mfa_requise : validez d''abord un code de votre application d''authentification'; end if;
  if not exists (select 1 from auth.mfa_factors where user_id = auth.uid() and factor_type = 'totp' and status = 'verified') then raise exception 'aucun_facteur : enrôlez votre application d''authentification'; end if;
  insert into platform_settings(key, value) values ('founder_factor_set', public._mfa_factor_set(auth.uid()))
  on conflict (key) do update set value = excluded.value, updated_at = now();
  insert into platform_settings(key, value) values ('founder_require_mfa', 'true')
  on conflict (key) do update set value = 'true', updated_at = now();
  perform public.log_event('founder.mfa_enforced', null);
end $$;

-- Journal des accès à l'application Founder (connexion, refus, enrôlement) — liste blanche, limité à 20 / heure / compte
create or replace function public.log_founder_access(p_event text) returns void
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is null then return; end if;
  if p_event not in ('founder.login', 'founder.denied', 'founder.mfa_enrolled', 'founder.mfa_failed') then return; end if;
  select count(*) into n from audit_logs where actor = auth.uid() and action like 'founder.%' and at > now() - interval '1 hour';
  if n >= 20 then return; end if;
  perform public.log_event(p_event, null, jsonb_build_object('aal', coalesce(auth.jwt() ->> 'aal', 'aal1')));
end $$;

revoke execute on function public.founder_security_state(), public.founder_enforce_mfa(), public.log_founder_access(text) from public, anon;
grant execute on function public.founder_security_state(), public.founder_enforce_mfa(), public.log_founder_access(text) to authenticated;
