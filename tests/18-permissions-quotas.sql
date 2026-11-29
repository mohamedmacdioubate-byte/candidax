-- ⚠️ TEST DESTRUCTIF : à exécuter UNIQUEMENT sur une base de test locale (il vide les tables). Jamais sur la production.
-- Vérifie : isolation entre entreprises, quotas, exceptions, changement de forfait, accès fondateur.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate subscriptions; truncate feature_overrides; truncate feature_usage; truncate ai_usage; truncate plan_versions;
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
\set C '55555555-5555-4555-8555-555555555555'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"A","role":"entreprise"}'),(:'B','b@x.com','{"name":"B","role":"entreprise"}'),(:'C','c@x.com','{"name":"C","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','starter','trial',now()+interval '5 days'),('b@x.com','pro','active',now()+interval '20 days');
\echo [1] A (starter) : droits
set role authenticated; select set_config('request.jwt.claim.sub',:'A',false) \gset
select (public.my_entitlements()->'features'->'offersLimit')::text, (public.my_entitlements()->'features'->'aiSuggestions'->>'enabled'), (public.my_entitlements()->'features'->'aiRequests'->>'quota');
\echo [2] A : 3 offres ok, la 4e refusee
insert into job_offers(owner_id,company,title) values (:'A','Acme','o1'),(:'A','Acme','o2'),(:'A','Acme','o3');
insert into job_offers(owner_id,company,title) values (:'A','Acme','o4');
\echo [3] C (sans abonnement) ne peut pas creer offre
select set_config('request.jwt.claim.sub',:'C',false) \gset
insert into job_offers(owner_id,company,title) values (:'C','Cc','x');
\echo [4] B (pro) : analyse IA ok, chatbot refuse
select set_config('request.jwt.claim.sub',:'B',false) \gset
select public.use_ai('aiAnalysis');
select public.use_ai('aiChatbot');
\echo [5] A : suggestions IA refusees (starter)
select set_config('request.jwt.claim.sub',:'A',false) \gset
select public.use_ai('aiSuggestions');
\echo [6] A tente ajouter exception ou lire tables (refus attendus)
select public.founder_add_override('a@x.com','aiSuggestions',true,null,null,'hack');
select count(*) from feature_overrides;
select * from plans;
\echo [7] Fondateur accorde suggestions IA + 2 requetes a A
select set_config('request.jwt.claim.sub',:'F',false) \gset
select public.founder_add_override('a@x.com','aiSuggestions',true,null,now()+interval '1 day','geste commercial');
select public.founder_add_override('a@x.com','aiRequests',null,2,now()+interval '1 day','quota temporaire');
select set_config('request.jwt.claim.sub',:'A',false) \gset
select 'restant '||public.use_ai('aiSuggestions');
select 'restant '||public.use_ai('aiSuggestions');
select public.use_ai('aiSuggestions');
\echo [8] exception expiree => retour aux regles du forfait
reset role; update feature_overrides set expires_at = now() - interval '1 hour';
set role authenticated; select set_config('request.jwt.claim.sub',:'A',false) \gset
select public.use_ai('aiSuggestions');
\echo [9] fondateur : nouveau forfait gold, versions, suppression
select set_config('request.jwt.claim.sub',:'F',false) \gset
select public.founder_save_plan('{"id":"gold","name":"Gold","price":300,"currency":"GNF"}');
select public.founder_set_plan_feature('gold','aiAnalysis',true,null);
select public.founder_set_plan_feature('gold','offersLimit',true,20);
select count(*)||' versions de gold' from public.founder_plan_versions('gold');
reset role; update subscriptions set plan='gold' where org='b@x.com';
set role authenticated; select set_config('request.jwt.claim.sub',:'F',false) \gset
select public.founder_delete_plan('gold');
select public.founder_delete_plan('premium');
\echo [10] changement de forfait en temps reel : B passe sur gold => offersLimit 20, aiChatbot ferme
select set_config('request.jwt.claim.sub',:'B',false) \gset
select (public.my_entitlements()->>'plan'), (public.my_entitlements()->'features'->'offersLimit'->>'quota'), (public.my_entitlements()->'features'->'aiChatbot'->>'enabled');
\echo [11] le fondateur releve la limite starter : A peut creer la 4e offre
select set_config('request.jwt.claim.sub',:'F',false) \gset
select public.founder_set_plan_feature('starter','offersLimit',true,5);
select set_config('request.jwt.claim.sub',:'A',false) \gset
insert into job_offers(owner_id,company,title) values (:'A','Acme','o4');
select count(*)||' offres' from job_offers where owner_id=:'A';
\echo [12] fondateur exempte du quota, rapport IA
select set_config('request.jwt.claim.sub',:'F',false) \gset
select public.use_ai('aiChatbot');
reset role; select public.log_ai_usage(:'B','aiAnalysis','anthropic','claude-x',1000,500); 
set role authenticated; select set_config('request.jwt.claim.sub',:'F',false) \gset
select public.founder_set_ai_price('claude-',3,15);
select public.founder_ai_usage()::text;
select set_config('request.jwt.claim.sub',:'A',false) \gset
select public.founder_ai_usage();
