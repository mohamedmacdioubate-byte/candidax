-- ⚠️ Test : base de test uniquement.
\pset tuples_only on
\set ON_ERROR_STOP off
-- jeu d'essai
insert into subscriptions(org,plan,status,expires_at) values ('b@x.com','pro','active',now()+interval '30 days') on conflict (org) do update set plan='pro',status='active',expires_at=now()+interval '30 days';
delete from skill_tests; delete from org_activity;
insert into job_applications(id,offer_uid,applicant_id,number,name,email,consent) values ('bbbbbbbb-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001','66666666-6666-4666-8666-666666666666','T-1','Kady','k@x.com',true) on conflict (id) do nothing;
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
\echo [1] entreprise B (pro) cree un test
set role authenticated;
select public.save_skill_test('aaaaaaaa-0000-4000-8000-000000000001','Test JS',60,10,'[{"question":"2+2 ?","options":["3","4"],"correct":1,"points":2},{"question":"Capitale ?","options":["Paris","Rome","Oslo"],"correct":0}]'::jsonb) is not null as cree;
\echo [2] options invalides refusees / autre organisation refusee
select public.save_skill_test('aaaaaaaa-0000-4000-8000-000000000001','x',60,0,'[{"question":"abc","options":["a"],"correct":0}]'::jsonb);
reset role; select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false); set role authenticated;
select public.save_skill_test('aaaaaaaa-0000-4000-8000-000000000001','pirate',60,0,'[{"question":"abc","options":["a","b"],"correct":0}]'::jsonb);
\echo [3] entreprise A ne voit ni test ni questions de B
select count(*) from skill_tests; select count(*) from skill_test_questions;
reset role; select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',false); set role authenticated;
\echo [4] candidat : aucune lecture directe des tables, pas de bonnes reponses
select count(*) from skill_test_questions; select count(*) from skill_tests;
select public.my_pending_tests();
select public.start_skill_test('bbbbbbbb-0000-4000-8000-000000000001') - 'started_at' - 'now' as demarre;
\echo [5] soumission : 1 bonne sur 2 (2 pts sur 3 => 67 pct >= 60 => reussi) ; reponses invalides ; double soumission
select public.submit_skill_test('bbbbbbbb-0000-4000-8000-000000000001','[1,1]'::jsonb);
select public.submit_skill_test('bbbbbbbb-0000-4000-8000-000000000001','[1,0]'::jsonb);
select public.start_skill_test('bbbbbbbb-0000-4000-8000-000000000001');
\echo [6] un autre candidat ne peut pas passer ce test
reset role; select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false); set role authenticated;
select public.start_skill_test('bbbbbbbb-0000-4000-8000-000000000001');
reset role; select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false); set role authenticated;
\echo [7] entreprise B voit les resultats mais pas les reponses brutes ; test verrouille apres passage
select score,max_score,passed from skill_attempts;
select answers from skill_attempts;
select public.save_skill_test('aaaaaaaa-0000-4000-8000-000000000001','Test JS',60,10,'[{"question":"abc","options":["a","b"],"correct":0}]'::jsonb);
\echo [8] chronometre : tentative en retard => 0
reset role; delete from skill_attempts; insert into skill_attempts(test_id,org,application_id,applicant_id,started_at) select id,org,'bbbbbbbb-0000-4000-8000-000000000001','66666666-6666-4666-8666-666666666666',now()-interval '30 minutes' from skill_tests;
select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',false); set role authenticated;
select public.submit_skill_test('bbbbbbbb-0000-4000-8000-000000000001','[1,0]'::jsonb);
reset role;
\echo [9] forfait sans la fonction (starter) : creation refusee + limite de tests actifs
update subscriptions set plan='starter' where org='b@x.com';
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false); set role authenticated;
select public.save_skill_test('aaaaaaaa-0000-4000-8000-000000000001','Test',60,0,'[{"question":"abc","options":["a","b"],"correct":0}]'::jsonb);
reset role; select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',false); set role authenticated;
select public.my_pending_tests();
reset role; update subscriptions set plan='pro' where org='b@x.com';
\echo [10] historique : trace candidature + test, visible par B (feature), pas par A ; log_activity liste blanche
insert into job_applications(offer_uid,number,name,email,consent) values ('aaaaaaaa-0000-4000-8000-000000000001','T-2','Z','z@x.com',true);
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false); set role authenticated;
select public.log_activity('candidate.stage','Candidature déplacée : nouveau → entretien'); select public.log_activity('hack','x');
select kind, text from org_activity order by id;
reset role; select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false); set role authenticated;
select count(*) from org_activity;
select public.founder_org_activity('b@x.com',10);
reset role; select set_config('request.jwt.claim.sub','',false);
