-- ⚠️ TEST base de test uniquement. Script 37 : parcours de démarrage + mesure d'usage.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate subscriptions;
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"A","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
update platform_settings set value='false' where key='founder_require_mfa';
\echo [1] nouvelle entreprise : 0 etape faite sur 6
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select (public.my_onboarding()->>'done')||'/'||(public.my_onboarding()->>'total'); reset role;
\echo [2] profil complete + offre creee -> 2 etapes
update profiles set phone='622000000', country='Guinée', city='Conakry' where email='a@x.com';
insert into offers(company_id,company_name,title,keywords,active,org_id) values (:'A','A','Dev','[]',true,'a@x.com');
set role authenticated; select public.my_onboarding()->>'done'; reset role;
\echo [3] evenement apply_link_opened -> etape partage ; doublon ignore ; nom inconnu ignore
set role authenticated; select public.track_event('apply_link_opened'); select public.track_event('apply_link_opened'); select public.track_event('hack'); reset role;
select count(*) from usage_events;
set role authenticated; select public.my_onboarding()->>'done'; reset role;
\echo [4] abonnement actif -> etape plan
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','pro','active',now()+interval '30 days');
set role authenticated; select public.my_onboarding()->>'done'; reset role;
\echo [5] aucun acces direct a la table ; fondateur non compte
set role authenticated; select count(*) from usage_events; reset role;
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.track_event('app_open'); reset role;
select count(*) from usage_events where user_id=:'F';
\echo [6] entreprise ne lit pas le tableau fondateur ; fondateur oui
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.founder_growth(30); reset role;
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select (public.founder_growth(30)->>'signups')||' inscrits, '||(public.founder_growth(30)->>'with_offer')||' avec offre, '||(public.founder_growth(30)->>'paying')||' payants'; reset role;
