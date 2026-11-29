-- ⚠️ TEST DESTRUCTIF (vide des tables) : base de test uniquement, jamais en production.
-- Attendu : chaque tentative d'attaque est refusée (ERROR / 0 ligne) ; voir SECURITY-AUDIT.md.
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate subscriptions; truncate tasks; truncate api_keys cascade; truncate webhook_endpoints cascade;
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
\set K '66666666-6666-4666-8666-666666666666'
insert into auth.users(id,email,raw_user_meta_data) values (:'A','a@x.com','{"name":"A","role":"entreprise"}'),(:'B','b@x.com','{"name":"B","role":"entreprise"}'),(:'K','k@x.com','{"name":"K","role":"candidat"}');
update profiles set is_public=true, phone='0611' where email='k@x.com';
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','starter','active',now()+interval '20 days'),('b@x.com','pro','active',now()+interval '20 days');
insert into job_offers(uid,owner_id,company,title) values ('aaaaaaaa-0000-4000-8000-000000000001',:'B','Beta','Dev B');
insert into offer_data(uid,owner_id,data) values ('aaaaaaaa-0000-4000-8000-000000000001',:'B','{"secret":"grille"}');
insert into job_applications(offer_uid,number,name,email,consent,cv_text) values ('aaaaaaaa-0000-4000-8000-000000000001','N1','Marie','m@x.com',true,'cv prive');
insert into tasks(org,title,created_by) values ('b@x.com','tache B','44444444-4444-4444-8444-444444444444');
\echo ===== ATTAQUANT A (entreprise starter) =====
set role authenticated; select set_config('request.jwt.claim.sub',:'A',false) \gset
\echo [1] escalade profil : is_founder/role/plan/org_id/verified_status
update profiles set is_founder=true, role='candidat', plan='premium', org_id='b@x.com', verified_status='verified', org_role='owner', email='x@evil.com' where id=:'A';
reset role; select 'founder='||is_founder||' role='||role||' plan='||plan||' org='||org_id||' verif='||verified_status||' email='||email from profiles where id=:'A';
set role authenticated; select set_config('request.jwt.claim.sub',:'A',false) \gset
\echo [2] lecture donnees de B : offer_data / candidatures / taches / abonnement / cles
select count(*)||' offer_data' from offer_data;
select count(*)||' job_applications' from job_applications;
select count(*)||' tasks' from tasks;
select count(*)||' subscriptions (la sienne seulement attendue 1)' from subscriptions;
select count(*)||' profiles visibles (soi + publics)' from profiles;
\echo [3] ecriture chez B
update job_offers set title='hack' where uid='aaaaaaaa-0000-4000-8000-000000000001';
delete from job_offers where uid='aaaaaaaa-0000-4000-8000-000000000001';
update offer_data set data='{}' ;
delete from job_applications;
insert into offer_data(uid,owner_id,data) values ('aaaaaaaa-0000-4000-8000-000000000002',:'B','{}');
insert into job_offers(owner_id,company,title) values (:'B','x','faux au nom de B');
\echo [4] tables sensibles en ecriture : subscriptions, plans, plan_features, feature_overrides, ai_usage, audit_logs, account_status, notifications
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','premium','active',now()+interval '99 days') on conflict (org) do update set plan='premium';
update subscriptions set plan='premium', expires_at=now()+interval '999 days';
update plans set price=0; update plan_features set enabled=true, quota=-1; insert into feature_overrides(org,feature_key,enabled) values ('a@x.com','aiChatbot',true);
insert into audit_logs(actor_email,action) values ('x','y'); update account_status set status='active'; insert into client_errors(org,message) values ('a@x.com','x');
\echo [5] RPC fondateur / service appelees par A
select public.founder_list_overrides();
select public.founder_save_plan('{"id":"x","name":"x"}'::jsonb);
select public.api_offers('b@x.com');
select public.api_applications('b@x.com');
select public.webhook_claim(null,10);
select public._emit('b@x.com','ping','{}');
\echo [6] A cree cle API / webhook : refus (starter). Puis usurpation d'org via parametres
select public.create_api_key('x');
select public.enqueue_event('candidate.stage_changed','{}');
insert into tasks(org,title) values ('b@x.com','intrus');
\echo [7] A lit les cles/webhooks de B
select count(*) from api_keys; select count(*) from webhook_endpoints; select count(*) from webhook_deliveries;
\echo ===== ANONYME =====
reset role; set role anon;
\echo [8] anon : lecture de tout sauf offres
select count(*)||' profiles' from profiles;
select count(*)||' job_applications' from job_applications;
select count(*)||' offer_data' from offer_data;
select count(*)||' subscriptions' from subscriptions;
select count(*)||' tasks' from tasks;
select count(*)||' job_offers (publiques, attendu >0)' from job_offers;
\echo [9] anon : ecritures
update job_offers set title='x'; delete from job_offers; update profiles set name='x'; insert into profiles(id,email,role) values (gen_random_uuid(),'z@z.com','entreprise');
insert into subscriptions(org,plan,status,expires_at) values ('z','premium','active',now());
\echo [10] anon : candidature sur offre active : ok ; sans consentement : refus ; offre inconnue : refus
insert into job_applications(offer_uid,number,name,email,consent) values ('aaaaaaaa-0000-4000-8000-000000000001','N9','Anon','an@x.com',true);
insert into job_applications(offer_uid,number,name,email,consent) values ('aaaaaaaa-0000-4000-8000-000000000001','N8','Anon','an2@x.com',false);
insert into job_applications(offer_uid,number,name,email,consent) values (gen_random_uuid(),'N7','Anon','an3@x.com',true);
\echo [11] anon : appels de fonctions sensibles
select public.founder_catalog(); select public.my_entitlements(); select public.create_api_key('x');
update profiles set is_public=true, phone='0611', headline='Dev' where email='k@x.com';
reset role; set role anon; select set_config('request.jwt.claim.sub','',false);
\echo [8b] anon : lecture
select count(*)||' profiles (1 attendu: le public volontaire)' from profiles;
select id is not null, email, phone, org_id, verified_status, language from profiles;
select count(*)||' job_applications' from job_applications; select count(*)||' offer_data' from offer_data;
\echo [9b] anon : ecritures
update profiles set name='x'; delete from profiles; update job_offers set title='x'; delete from job_offers; update job_applications set name='x'; delete from job_applications;
select count(*) from job_offers where title='x';
\echo [10b] colonnes de job_offers visibles par anon
select owner_id is not null as owner_exposed, status from job_offers;
