-- ⚠️ TEST base de test uniquement. Script 36 : catalogue des fonctionnalités + quota membres + audit.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate subscriptions;
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"A","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
update platform_settings set value='false' where key='founder_require_mfa';
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','starter','active',now()+interval '30 days');
\echo [1] nouvelles fonctionnalites ouvertes par defaut (3 par forfait) ; comportement conserve
select count(*) from plan_features where feature_key in ('teamMembers','applyLink','emailDigest') and enabled;
select count(*) from plans;
\echo [2] entreprise ne peut pas lire audit fondateur
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.founder_features_audit(); reset role;
\echo [3] audit fondateur : total, serveur, interface
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_features_audit()->'summary'; reset role;
\echo [4] quota membres illimite : invitations OK
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select length(public.create_invite()); select length(public.create_invite()); reset role;
\echo [5] le fondateur fixe 2 membres pour starter : 1 membre + 1 invitation = plein
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_set_plan_feature('starter','teamMembers',true,2); reset role;
delete from org_invites;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select length(public.create_invite()); select public.create_invite(); reset role;
\echo [6] teamMembers retire du forfait : invitation refusee
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_set_plan_feature('starter','teamMembers',false,2); reset role;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.create_invite(); reset role;
\echo [7] resume e-mail : retire du forfait -> aucune ligne ; remis -> sans erreur
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_set_plan_feature('starter','emailDigest',false,null); reset role;
select public.notif_digest_claim() = '[]'::jsonb;
\echo [8] entreprise ne peut pas modifier le catalogue
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.founder_set_plan_feature('starter','applyLink',false,null); reset role;
