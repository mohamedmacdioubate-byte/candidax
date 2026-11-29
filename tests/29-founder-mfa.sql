-- ⚠️ TEST DESTRUCTIF léger : base de test uniquement (modifie platform_settings, auth.mfa_factors).
-- Simule des jetons Supabase via request.jwt.claim.sub et request.jwt.claims (aal1 / aal2).
\pset tuples_only on
\set ON_ERROR_STOP off
\set F '11111111-1111-4111-8111-111111111111'
\set E '22222222-2222-4222-8222-222222222222'
insert into auth.users(id,email) values (:'F','founder@x.com'),(:'E','ent@x.com') on conflict do nothing;
update profiles set is_founder=true where id=:'F';
update profiles set is_founder=false where id=:'E';
update platform_settings set value='false' where key='founder_require_mfa';
delete from auth.mfa_factors;
\echo [1] MFA non imposee : comportement inchange (aal1 accepte)
select set_config('request.jwt.claim.sub',:'F',false) \gset
select set_config('request.jwt.claims','{"aal":"aal1"}',false) \gset
set role authenticated; select public.is_founder(); reset role;
\echo [2] impossible d imposer la MFA en aal1, ni sans facteur verifie (aucun auto-blocage)
set role authenticated; select public.founder_enforce_mfa(); reset role;
select set_config('request.jwt.claims','{"aal":"aal2"}',false) \gset
set role authenticated; select public.founder_enforce_mfa(); reset role;
\echo [3] etat : pas de facteur
set role authenticated; select public.founder_security_state(); reset role;
\echo [4] facteur verifie + aal2 : imposition acceptee
insert into auth.mfa_factors(user_id,factor_type,status) values (:'F','totp','verified');
set role authenticated; select public.founder_enforce_mfa(); reset role;
select value from platform_settings where key='founder_require_mfa';
\echo [5] MFA imposee : aal2 OK, aal1 REFUSE (fonctions fondateur incluses)
set role authenticated; select public.is_founder(); select public.founder_stats() is not null as stats_aal2; reset role;
select set_config('request.jwt.claims','{"aal":"aal1"}',false) \gset
set role authenticated; select public.is_founder(); select public.founder_stats(); select public.founder_catalog(); reset role;
\echo [5b] attaquant avec le mot de passe : enrole un 2e facteur puis valide (aal2) => REFUSE ; remplacement du facteur => REFUSE
select set_config('request.jwt.claims','{"aal":"aal2"}',false) \gset
insert into auth.mfa_factors(id,user_id,factor_type,status) values ('99999999-0000-4000-8000-000000000001',:'F','totp','verified');
set role authenticated; select public.is_founder(); select public.founder_stats(); reset role;
delete from auth.mfa_factors where id='99999999-0000-4000-8000-000000000001';
set role authenticated; select public.is_founder() as retour_normal; reset role;
update auth.mfa_factors set id='99999999-0000-4000-8000-000000000002' where user_id=:'F';
set role authenticated; select public.is_founder() as facteur_remplace; select public.founder_security_state()->>'server_accepts' as etat; reset role;
-- remise en etat (l\'ancien identifiant est perdu : on reenregistre depuis l\'editeur SQL)
update platform_settings set value=public._mfa_factor_set(:'F') where key='founder_factor_set';
set role authenticated; select public.is_founder() as reenregistre; reset role;
select set_config('request.jwt.claims','{"aal":"aal1"}',false) \gset
\echo [6] aal1 : l etat reste lisible (ecran de connexion MFA) et dit mfa_enforced
set role authenticated; select public.founder_security_state(); reset role;
\echo [7] non-fondateur (meme aal2) : jamais fondateur, etat minimal, pas d imposition
select set_config('request.jwt.claim.sub',:'E',false) \gset
select set_config('request.jwt.claims','{"aal":"aal2"}',false) \gset
set role authenticated; select public.is_founder(); select public.founder_security_state(); select public.founder_enforce_mfa(); select public.founder_stats(); reset role;
\echo [8] non-fondateur ne peut pas desactiver la MFA ni lire les reglages
set role authenticated; update platform_settings set value='false'; select count(*) from platform_settings; reset role;
select value from platform_settings where key='founder_require_mfa';
\echo [9] journal d acces : liste blanche
select set_config('request.jwt.claim.sub',:'F',false) \gset
select set_config('request.jwt.claims','{"aal":"aal2"}',false) \gset
set role authenticated; select public.log_founder_access('founder.login'); select public.log_founder_access('hack'); reset role;
select action||' aal='||(meta->>'aal') from audit_logs where action like 'founder.%' order by at desc limit 3;
\echo [10] service_role/éditeur SQL (auth.uid null) : retour arriere possible
update platform_settings set value='false' where key='founder_require_mfa';
select value from platform_settings where key='founder_require_mfa';
delete from auth.mfa_factors; select set_config('request.jwt.claims','',false);
