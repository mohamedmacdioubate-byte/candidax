-- ⚠️ TEST DESTRUCTIF : base de TEST uniquement (supprime/recrée des comptes de test). Jamais en production.
-- Rejoue les 9 tests de sécurité demandés (« Partie 9 ») contre la base, avec de vrais rôles Postgres
-- (anon / authenticated) et des jetons simulés. Chaque ligne affiche PASS ou FAIL ; la dernière donne le total.
-- Le test « session expirée » est couvert côté base (un jeton expiré devient le rôle anon pour PostgREST)
-- et côté serveur par tests/founder-api.test.mjs (jeton expiré => 401/403).
\pset tuples_only on
\set ON_ERROR_STOP off
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
\set K '55555555-5555-4555-8555-555555555555'
\set F '66666666-6666-4666-8666-666666666666'
\set OFFB 'bbbbbbbb-0000-4000-8000-0000000000b1'
\set APPB 'bbbbbbbb-0000-4000-8000-0000000000c1'

-- ---------- jeu d'essai ----------
delete from storage.objects where bucket_id='cvs';
delete from job_applications where offer_uid='bbbbbbbb-0000-4000-8000-0000000000b1';
delete from offer_data where uid='bbbbbbbb-0000-4000-8000-0000000000b1';
delete from job_offers where owner_id in ('22222222-2222-4222-8222-222222222222','44444444-4444-4444-8444-444444444444');
delete from subscriptions where org in ('a@x.com','b@x.com');
delete from tasks; delete from api_keys; delete from webhook_endpoints;
delete from auth.mfa_factors; update platform_settings set value='false' where key='founder_require_mfa';
delete from auth.users where id in (:'A',:'B',:'K',:'F');
insert into auth.users(id,email,raw_user_meta_data) values
 (:'A','a@x.com','{"name":"A","role":"entreprise"}'), (:'B','b@x.com','{"name":"B","role":"entreprise"}'),
 (:'K','k@x.com','{"name":"K","role":"candidat"}'),   (:'F','f@x.com','{"name":"F","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','starter','active',now()+interval '30 days'),('b@x.com','pro','active',now()+interval '30 days');
insert into job_offers(uid,owner_id,company,title) values (:'OFFB',:'B','Beta','Poste secret de B');
insert into offer_data(uid,owner_id,data) values (:'OFFB',:'B','{"grille":"confidentielle"}');
insert into job_applications(id,offer_uid,applicant_id,number,name,email,consent,cv_path) values (:'APPB',:'OFFB',:'K','C-1','Kady','k@x.com',true,'bbbbbbbb-0000-4000-8000-0000000000b1/secret-cv.pdf');
insert into storage.objects(bucket_id,name) values ('cvs','bbbbbbbb-0000-4000-8000-0000000000b1/secret-cv.pdf');
insert into tasks(org,title,created_by) values ('b@x.com','tache confidentielle de B',:'B');

-- ---------- outils de test ----------
drop schema if exists test_h cascade; create schema test_h;
grant usage on schema test_h to anon, authenticated;
create function test_h.dml(q text) returns text language plpgsql as $$ declare n int; begin execute q; get diagnostics n = row_count; return 'OK:' || n; exception when others then return 'ERR:' || sqlerrm; end $$;
create function test_h.val(q text) returns text language plpgsql as $$ declare v text; begin execute q into v; return 'OK:' || coalesce(v, 'null'); exception when others then return 'ERR:' || sqlerrm; end $$;
create table test_h.res(n serial, label text, got text, want text, pass boolean);
grant all on test_h.res to anon, authenticated; grant usage on sequence test_h.res_n_seq to anon, authenticated;
grant execute on all functions in schema test_h to anon, authenticated;
create function test_h.chk(label text, got text, want text) returns void language plpgsql as $$
begin insert into test_h.res(label, got, want, pass) values (label, left(got, 70), want, got ~ want);
  raise notice '% % | % | %', case when got ~ want then 'PASS' else 'FAIL' end, label, left(got, 70), want; end $$;
grant execute on function test_h.chk(text,text,text) to anon, authenticated;

\echo ===== TEST 1 : un candidat tente d’ouvrir Founder =====
select set_config('request.jwt.claim.sub',:'K',false) \gset
set role authenticated;
select test_h.chk('1. candidat : founder_stats refusée', test_h.val('select public.founder_stats()::text'), 'ERR:.*Réservé');
select test_h.chk('1. candidat : founder_catalog refusée', test_h.val('select public.founder_catalog()::text'), 'ERR:.*Réservé');
select test_h.chk('1. candidat : journal d''audit illisible', test_h.val('select count(*)::text from audit_logs'), 'ERR|OK:0');
select test_h.chk('1. candidat : founder_save_plan refusée', test_h.val($$select public.founder_save_plan('{"id":"x","name":"x"}'::jsonb)::text$$), 'ERR:.*Réservé');
reset role;

\echo ===== TEST 2 : une entreprise tente d’ouvrir Founder =====
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated;
select test_h.chk('2. entreprise : founder_stats refusée', test_h.val('select public.founder_stats()::text'), 'ERR:.*Réservé');
select test_h.chk('2. entreprise : founder_list_overrides refusée', test_h.val('select count(*)::text from public.founder_list_overrides()'), 'ERR:.*Réservé');
select test_h.chk('2. entreprise : founder_ai_usage refusée', test_h.val('select public.founder_ai_usage()::text'), 'ERR:.*Réservé');
select test_h.chk('2. entreprise : réglages plateforme illisibles', test_h.val('select count(*)::text from platform_settings'), 'ERR:.*permission');
select test_h.chk('2. entreprise : fournisseurs IA illisibles', test_h.val('select count(*)::text from ai_providers'), 'ERR:.*permission');
reset role;

\echo ===== TEST 3 : un utilisateur tente de modifier son rôle =====
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated;
select test_h.chk('3. UPDATE is_founder/role/plan/org sur son profil', test_h.dml($$update profiles set is_founder=true, role='candidat', plan='premium', org_id='b@x.com', org_role='owner' where id='22222222-2222-4222-8222-222222222222'$$), 'ERR|OK:[01]');
reset role;
select test_h.chk('3. profil inchangé (pas fondateur, même rôle, même org)', (select 'founder='||is_founder||' role='||role||' org='||coalesce(org_id,'?') from profiles where id=:'A'), 'founder=false role=entreprise org=a@x.com');
select set_config('request.jwt.claim.sub',:'K',false) \gset
set role authenticated;
select test_h.chk('3. candidat : se nommer fondateur', test_h.dml($$update profiles set is_founder=true where id='55555555-5555-4555-8555-555555555555'$$), 'ERR|OK:[01]');
reset role;
select test_h.chk('3. candidat toujours non fondateur', (select is_founder::text from profiles where id=:'K'), 'false');

\echo ===== TEST 4 : une entreprise tente d’accéder aux données d’une autre =====
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated;
select test_h.chk('4. offer_data de B', test_h.val('select count(*)::text from offer_data'), 'OK:0');
select test_h.chk('4. candidatures de B', test_h.val('select count(*)::text from job_applications'), 'OK:0');
select test_h.chk('4. tâches de B', test_h.val('select count(*)::text from tasks'), 'OK:0');
select test_h.chk('4. clés API / webhooks de B', test_h.val('select ((select count(*) from api_keys)+(select count(*) from webhook_endpoints))::text'), 'OK:0');
select test_h.chk('4. modifier l''offre de B', test_h.dml($$update job_offers set title='piraté' where uid='bbbbbbbb-0000-4000-8000-0000000000b1'$$), 'ERR|OK:0');
select test_h.chk('4. supprimer l''offre de B', test_h.dml($$delete from job_offers where uid='bbbbbbbb-0000-4000-8000-0000000000b1'$$), 'ERR|OK:0');
select test_h.chk('4. créer une offre au nom de B', test_h.dml($$insert into job_offers(owner_id,company,title) values ('44444444-4444-4444-8444-444444444444','x','faux')$$), 'ERR');
select test_h.chk('4. créer une tâche dans l''organisation de B', test_h.dml($$insert into tasks(org,title,created_by) values ('b@x.com','intrus','22222222-2222-4222-8222-222222222222')$$), 'ERR');
reset role;
select test_h.chk('4. offre de B intacte', (select title from job_offers where uid=:'OFFB'), 'Poste secret de B');

\echo ===== TEST 5 : appel direct d’une API protégée (RPC réservées au serveur) =====
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated;
select test_h.chk('5. authentifié : stripe_apply_subscription', test_h.val($$select public.stripe_apply_subscription('a@x.com','pro','active',now()+interval '9 days','c','s','active',false,null)::text$$), 'ERR:.*permission');
select test_h.chk('5. authentifié : agents_daily_run', test_h.val('select public.agents_daily_run()::text'), 'ERR:.*permission');
select test_h.chk('5. authentifié : api_key_check', test_h.val($$select public.api_key_check('x')::text$$), 'ERR:.*permission');
select test_h.chk('5. authentifié : api_applications (toutes données d''une org)', test_h.val($$select public.api_applications('b@x.com')::text$$), 'ERR:.*permission');
select test_h.chk('5. authentifié : webhook_claim', test_h.val('select public.webhook_claim(null,5)::text'), 'ERR:.*permission');
select test_h.chk('5. authentifié : ai_hub_config (clés chiffrées)', test_h.val('select public.ai_hub_config()::text'), 'ERR:.*permission');
reset role; set role anon;
select test_h.chk('5. anonyme : stripe_apply_subscription', test_h.val($$select public.stripe_apply_subscription('a@x.com','pro','active',now(),'c','s','active',false,null)::text$$), 'ERR:.*permission');
select test_h.chk('5. anonyme : founder_catalog', test_h.val('select public.founder_catalog()::text'), 'ERR');
select test_h.chk('5. anonyme : create_api_key', test_h.val($$select public.create_api_key('x')::text$$), 'ERR');
reset role;

\echo ===== TEST 6 : un utilisateur tente de télécharger un CV sans autorisation =====
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated;
select test_h.chk('6. autre entreprise : CV de B illisible', test_h.val($$select count(*)::text from storage.objects where bucket_id='cvs' and name like '%secret-cv.pdf'$$), 'OK:0');
reset role; set role anon;
select test_h.chk('6. anonyme : CV illisible', test_h.val($$select count(*)::text from storage.objects where bucket_id='cvs' and name like '%secret-cv.pdf'$$), 'OK:0|ERR');
reset role;
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated;
select test_h.chk('6. entreprise propriétaire : accès autorisé (témoin)', test_h.val($$select count(*)::text from storage.objects where bucket_id='cvs' and name like '%secret-cv.pdf'$$), 'OK:1');
reset role;
select set_config('request.jwt.claim.sub',:'K',false) \gset
set role authenticated;
select test_h.chk('6. le candidat voit son propre CV (témoin)', test_h.val($$select count(*)::text from storage.objects where bucket_id='cvs' and name like '%secret-cv.pdf'$$), 'OK:1');
reset role;

\echo ===== TEST 7 : un utilisateur tente de contourner les limites de son forfait =====
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated;
select test_h.chk('7. starter : offres 1 à 3 acceptées', test_h.dml($$insert into job_offers(owner_id,company,title) select '22222222-2222-4222-8222-222222222222','Alpha','o'||g from generate_series(1,3) g$$), 'OK:3');
select test_h.chk('7. starter : 4e offre active refusée (quota serveur)', test_h.dml($$insert into job_offers(owner_id,company,title) values ('22222222-2222-4222-8222-222222222222','Alpha','o4')$$), 'ERR:.*quota_exceeded');
select test_h.chk('7. starter : fonction IA non incluse refusée', test_h.val($$select public.use_ai('aiChatbot')::text$$), 'ERR:.*feature_locked');
select test_h.chk('7. se donner une exception de fonctionnalité', test_h.dml($$insert into feature_overrides(org,feature_key,enabled) values ('a@x.com','aiChatbot',true)$$), 'ERR:.*permission');
select test_h.chk('7. modifier la matrice des forfaits', test_h.dml($$update plan_features set enabled=true, quota=-1$$), 'ERR:.*permission');
select test_h.chk('7. modifier son quota consommé', test_h.dml($$update feature_usage set used=0$$), 'ERR:.*permission');
select test_h.chk('7. créer une clé API sans le droit', test_h.val($$select public.create_api_key('x')::text$$), 'ERR:.*feature_locked');
reset role;
select test_h.chk('7. exactement 3 offres actives chez A', (select count(*)::text from job_offers where owner_id=:'A'), '^3$');

\echo ===== TEST 8 : une session expirée tente d’effectuer une opération (= rôle anonyme côté base) =====
set role anon;
select test_h.chk('8. expirée : créer une offre', test_h.dml($$insert into job_offers(owner_id,company,title) values ('22222222-2222-4222-8222-222222222222','x','y')$$), 'ERR');
select test_h.chk('8. expirée : modifier un abonnement', test_h.dml($$update subscriptions set plan='premium'$$), 'ERR:.*permission');
select test_h.chk('8. expirée : lire les tâches', test_h.val('select count(*)::text from tasks'), 'ERR:.*permission');
select test_h.chk('8. expirée : lire les candidatures', test_h.val('select count(*)::text from job_applications'), 'ERR:.*permission|OK:0');
select test_h.chk('8. expirée : founder_stats', test_h.val('select public.founder_stats()::text'), 'ERR');
select test_h.chk('8. expirée : my_entitlements vide', test_h.val('select public.my_entitlements()::text'), 'OK:\{\}|ERR');
reset role;

\echo ===== TEST 9 : un utilisateur non autorisé tente de modifier un abonnement =====
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated;
select test_h.chk('9. entreprise : UPDATE subscriptions', test_h.dml($$update subscriptions set plan='premium', expires_at=now()+interval '999 days'$$), 'ERR:.*permission');
select test_h.chk('9. entreprise : INSERT subscriptions', test_h.dml($$insert into subscriptions(org,plan,status,expires_at) values ('zz@x.com','premium','active',now()+interval '9 days')$$), 'ERR:.*permission');
select test_h.chk('9. entreprise : DELETE subscriptions', test_h.dml($$delete from subscriptions$$), 'ERR:.*permission');
select test_h.chk('9. entreprise : founder_set_subscription', test_h.val($$select public.founder_set_subscription('a@x.com','premium','active',30)::text$$), 'ERR:.*Réservé');
select test_h.chk('9. entreprise : nouvel essai alors qu''un abonnement existe', test_h.val($$select public.start_my_trial('pro')::text$$), 'ERR:.*existe déjà');
reset role;
select set_config('request.jwt.claim.sub',:'K',false) \gset
set role authenticated;
select test_h.chk('9. candidat : founder_set_subscription', test_h.val($$select public.founder_set_subscription('a@x.com','premium','active',30)::text$$), 'ERR:.*Réservé');
select test_h.chk('9. candidat : UPDATE subscriptions', test_h.dml($$update subscriptions set plan='premium'$$), 'ERR:.*permission');
reset role;
select test_h.chk('9. abonnements inchangés', (select string_agg(org||':'||plan,',' order by org) from subscriptions where org in ('a@x.com','b@x.com')), '^a@x.com:starter,b@x.com:pro$');

\echo ===== RÉSULTAT =====
select 'TOTAL : ' || count(*) filter (where pass) || ' PASS / ' || count(*) filter (where not pass) || ' FAIL' from test_h.res;
select 'FAIL : ' || n || ' ' || label || ' => ' || got from test_h.res where not pass order by n;
-- nettoyage
drop schema test_h cascade;
delete from storage.objects where bucket_id='cvs';
delete from job_applications where offer_uid='bbbbbbbb-0000-4000-8000-0000000000b1';
delete from offer_data where uid='bbbbbbbb-0000-4000-8000-0000000000b1';
delete from job_offers where owner_id in ('22222222-2222-4222-8222-222222222222','44444444-4444-4444-8444-444444444444');
delete from tasks; delete from subscriptions where org in ('a@x.com','b@x.com');
select set_config('request.jwt.claim.sub','',false);
