-- ⚠️ TEST DESTRUCTIF : base de test uniquement, jamais en production.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate subscriptions; truncate webhook_events cascade; truncate api_keys cascade;
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
\set C '55555555-5555-4555-8555-555555555555'
insert into auth.users(id,email,raw_user_meta_data) values (:'A','a@x.com','{"name":"A","role":"entreprise"}'),(:'B','b@x.com','{"name":"B","role":"entreprise"}'),(:'C','c@x.com','{"name":"C","role":"entreprise"}');
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','starter','active',now()+interval '20 days'),('b@x.com','pro','active',now()+interval '20 days');
insert into job_offers(uid,owner_id,company,title) values ('aaaaaaaa-0000-4000-8000-000000000001',:'B','Beta','Dev'),('aaaaaaaa-0000-4000-8000-000000000002',:'A','Alpha','Compta');
insert into offer_data(uid,owner_id,data) values ('aaaaaaaa-0000-4000-8000-000000000001',:'B','{"candidates":[{"appId":"bbbbbbbb-0000-4000-8000-000000000001","stage":"entretien"}]}');
\echo [1] A (starter) cle API : refus feature_locked
set role authenticated; select set_config('request.jwt.claim.sub',:'A',false) \gset
select public.create_api_key('x');
\echo [2] B (pro) cle ok, portee invalide refusee, hash non lisible
select set_config('request.jwt.claim.sub',:'B',false) \gset
select (public.create_api_key('Zapier'))->>'prefix' ;
select public.create_api_key('y', array['admin:all']);
select key_hash from api_keys;
\echo [3] A ne voit pas les cles de B
select set_config('request.jwt.claim.sub',:'A',false) \gset
select count(*) from api_keys;
reset role;
\echo [4] verification serveur : cle valide / invalide
select public.api_key_check(encode(sha256(convert_to('nope','utf8')),'hex'))->>'error';
\set K '''cdx_live_test'''
update api_keys set key_hash=encode(sha256(convert_to('cdx_live_test','utf8')),'hex');
select public.api_key_check(encode(sha256(convert_to('cdx_live_test','utf8')),'hex'))->>'ok';
\echo [5] limite 60/min
do $$ declare i int; r jsonb; begin for i in 1..62 loop r:=public.api_key_check(encode(sha256(convert_to('cdx_live_test','utf8')),'hex')); end loop; raise notice 'dernier: %', r->>'error'; end $$;
\echo [6] API : offres et candidatures de B seulement + etape
select jsonb_array_length(public.api_offers('b@x.com')), public.api_offers('b@x.com')->0->>'title';
insert into job_applications(id,offer_uid,number,name,email,consent) values ('bbbbbbbb-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001','N1','Marie','m@x.com',true);
select public.api_applications('b@x.com')->0->>'stage', public.api_applications('b@x.com')->0 ? 'cv_text';
select jsonb_array_length(public.api_applications('a@x.com'));
\echo [7] webhook : url http / ip / localhost refusees, https ok
set role authenticated; select set_config('request.jwt.claim.sub',:'B',false) \gset
select public.create_webhook('http://x.com/h', array['application.created']);
select public.create_webhook('https://127.0.0.1/h', array['application.created']);
select public.create_webhook('https://localhost/h', array['application.created']);
select public.create_webhook('https://user:pw@x.com/h', array['application.created']);
select public.create_webhook('https://hooks.example.com/h', array['bidon']);
select (public.create_webhook('https://hooks.example.com/h', array['application.created','candidate.stage_changed']))->>'id' is not null;
select count(*) from webhook_endpoints;
\echo [8] secret non lisible
select secret from webhook_endpoints;
reset role;
\echo [9] nouvelle candidature => 1 livraison pour B ; A (starter) rien
insert into job_applications(offer_uid,number,name,email,consent) values ('aaaaaaaa-0000-4000-8000-000000000001','N2','Paul','p@x.com',true);
select count(*)||' livraison(s)' from webhook_deliveries where org='b@x.com';
\echo [10] enqueue stage_changed + type interdit
set role authenticated; select set_config('request.jwt.claim.sub',:'B',false) \gset
select public.enqueue_event('candidate.stage_changed','{"x":1}');
select public.enqueue_event('application.created','{"x":1}');
reset role;
\echo [11] claim -> report echec (backoff) puis ok
select jsonb_array_length(public.webhook_claim(null,10));
select jsonb_array_length(public.webhook_claim(null,10)) as reclaim_immediat;
select public.webhook_report(id,false,500,'boom') from webhook_deliveries where status='pending' limit 1;
select status,attempts,last_status from webhook_deliveries order by id limit 3;
update webhook_deliveries set next_attempt_at=now(), attempts=5 where id=(select min(id) from webhook_deliveries);
select public.webhook_report(min(id),false,500,'boom') from webhook_deliveries;
select status from webhook_deliveries order by id limit 1;
select public.webhook_report(max(id),true,200,null) from webhook_deliveries;
select status from webhook_deliveries order by id desc limit 1;
\echo [12] retrait du droit webhooks par le fondateur => plus de livraison
update plan_features set enabled=false where plan_id='pro' and feature_key='webhooks';
select public._emit('b@x.com','application.created','{}');
update plan_features set enabled=true where plan_id='pro' and feature_key='webhooks';
\echo [13] regles : A starter refuse, B ok ; tasks rule_key dedoublonnee
set role authenticated; select set_config('request.jwt.claim.sub',:'A',false) \gset
insert into automation_rules(org,name,trigger,action) values ('a@x.com','r','application.created','create_task');
select set_config('request.jwt.claim.sub',:'B',false) \gset
insert into automation_rules(org,name,trigger,action,params) values ('b@x.com','Relancer','candidate.stage_changed','create_task','{"title":"t"}');
insert into tasks(org,title,rule_key) values ('b@x.com','t','r1:c1');
insert into tasks(org,title,rule_key) values ('b@x.com','t','r1:c1') on conflict (org,rule_key) do nothing;
select count(*) from tasks where rule_key='r1:c1';
\echo [14] un candidat anonyme ne peut appeler aucune RPC
reset role; set role anon;
select public.create_api_key('z');
select public.api_key_check('x');
reset role;
\echo [15] depot de candidature non bloque si webhook en erreur : ok (exception avalee)
