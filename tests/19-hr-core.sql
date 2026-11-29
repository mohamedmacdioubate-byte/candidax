-- ⚠️ TEST DESTRUCTIF : à exécuter uniquement sur une base de test, jamais en production.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate subscriptions; truncate tasks; truncate interview_questions;
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
\set C '55555555-5555-4555-8555-555555555555'
insert into auth.users(id,email,raw_user_meta_data) values (:'A','a@x.com','{"name":"A","role":"entreprise"}'),(:'B','b@x.com','{"name":"B","role":"entreprise"}'),(:'C','c@x.com','{"name":"C","role":"entreprise"}');
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','starter','active',now()+interval '20 days'),('b@x.com','pro','active',now()+interval '20 days');
\echo [1] A (starter) cree une tache : ok
set role authenticated; select set_config('request.jwt.claim.sub',:'A',false) \gset
insert into tasks(org,title) values ('a@x.com','Relancer Marie');
\echo [2] A cree une tache au nom de B : refus
insert into tasks(org,title) values ('b@x.com','intrus');
\echo [3] A (starter) ajoute une question : refus (non inclus)
insert into interview_questions(org,question) values ('a@x.com','Parlez-moi de vous');
\echo [4] B (pro) tache + question ok
select set_config('request.jwt.claim.sub',:'B',false) \gset
insert into tasks(org,title,due_date) values ('b@x.com','Planifier entretien', current_date+2);
insert into interview_questions(org,category,question,origin) values ('b@x.com','technique','Quelle est votre experience de Sage ?','ai');
\echo [5] isolation : A ne voit que ses taches, B ne voit pas celles de A
select count(*)||' tache(s) vues par B' from tasks;
select set_config('request.jwt.claim.sub',:'A',false) \gset
select count(*)||' tache(s) vues par A, '||(select count(*) from interview_questions)||' question(s)' from tasks;
\echo [6] A tente de modifier/supprimer la tache de B (0 ligne)
update tasks set status='done' where org='b@x.com';
delete from tasks where org='b@x.com';
reset role; select count(*)||' taches totales' from tasks;
\echo [7] C (sans abonnement) : refus
set role authenticated; select set_config('request.jwt.claim.sub',:'C',false) \gset
insert into tasks(org,title) values ('c@x.com','x');
\echo [8] retrait du droit par le fondateur : B ne peut plus ajouter de question
reset role; update plan_features set enabled=false where plan_id='pro' and feature_key='interviewLibrary';
set role authenticated; select set_config('request.jwt.claim.sub',:'B',false) \gset
insert into interview_questions(org,question) values ('b@x.com','Autre question');
select count(*)||' question(s) lisibles encore' from interview_questions;
\echo [9] IA : aiInterviewQuestions pour pro
reset role; update plan_features set enabled=true where plan_id='pro' and feature_key='interviewLibrary';
set role authenticated; select set_config('request.jwt.claim.sub',:'B',false) \gset
select public.use_ai('aiInterviewQuestions');
select set_config('request.jwt.claim.sub',:'A',false) \gset
select public.use_ai('aiInterviewQuestions');
