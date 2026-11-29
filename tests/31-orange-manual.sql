-- ⚠️ TEST DESTRUCTIF léger : base de test uniquement. Paiement manuel Orange Money (script 30).
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate subscriptions; truncate manual_payments cascade;
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"A","role":"entreprise"}'),(:'B','b@x.com','{"name":"B","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
update platform_settings set value='false' where key='founder_require_mfa';
update payment_methods set enabled=false where id='orange_money_manual';
\echo [1] Orange desactive : aucune info publique, demande refusee
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.payment_methods_public()->'orange_money_manual'::text; select public.payment_request('pro');  reset role;
\echo [2] Entreprise ne peut ni configurer ni lire la liste fondateur
set role authenticated; select public.founder_payment_method_save('orange_money_manual',true,'{"number":"622000000","beneficiary":"X","rate":10000}'); select public.founder_payments_list(); select public.founder_payments_summary(); select * from manual_payments; reset role;
\echo [3] Fondateur : activation refusee sans numero/taux, puis OK
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated;
select public.founder_payment_method_save('orange_money_manual',true,'{"number":"","beneficiary":"","rate":0}');
select public.founder_payment_method_save('orange_money_manual',true,'{"number":"+224 622 00 00 00","beneficiary":"Candidax SARL","instructions":"Envoyez via *144#","delay":"24 h","rate":10000}');
reset role;
\echo [4] Info publique visible (numero, taux) ; stripe/paypal inchanges
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.payment_methods_public()->'orange_money_manual'->>'number', public.payment_methods_public()->'stripe'->>'enabled'; reset role;
\echo [5] Demande Pro : 150 EUR x 10000 = 1500000 GNF, taux fige
set role authenticated; select (public.payment_request('pro')->>'amount_expected_gnf'), (public.payment_request('pro')->>'status'); reset role;
select count(*) from manual_payments where org='a@x.com' and status='awaiting_payment';
\echo [6] Forfait sur devis refuse ; forfait inconnu refuse
set role authenticated; select public.payment_request('premium'); select public.payment_request('nope'); reset role;
\echo [7] Changement de taux : la demande existante garde 1500000
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_payment_method_save('orange_money_manual',true,'{"number":"+224 622 00 00 00","beneficiary":"Candidax SARL","delay":"24 h","rate":12000}'); reset role;
select amount_expected_gnf, rate from manual_payments where org='a@x.com';
\echo [8] Confirmer sans declaration : refuse ; aucune souscription creee
select id as "PID" from manual_payments where org='a@x.com' \gset
set role authenticated; select public.founder_payment_action(:'PID','confirm',null,1500000); reset role;
select count(*) from subscriptions where org='a@x.com';
\echo [9] B ne peut pas declarer la demande de A
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select public.payment_declare(:'PID','B','x',1500000,'','OM123456',current_date,null); reset role;
\echo [10] A declare (reference invalide refusee, date future refusee, preuve hors dossier refusee)
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated;
select public.payment_declare(:'PID','Acme','a@x.com',1500000,'622','x',current_date,null);
select public.payment_declare(:'PID','Acme','a@x.com',1500000,'622','OM123456',current_date+10,null);
select public.payment_declare(:'PID','Acme','a@x.com',1500000,'622','OM123456',current_date,'autre/f.png');
select public.payment_declare(:'PID','Acme','a@x.com',1500000,'622','OM123456',current_date,:'PID'||'/preuve.png');
reset role;
select status, reference, amount_declared_gnf from manual_payments where id=:'PID';
\echo [11] Capture envoyee : l abonnement n est PAS active
select count(*) from subscriptions where org='a@x.com' and status='active';
\echo [12] Notifs : entreprise (paiement soumis) + fondateur
select count(*) from notifications n join profiles p on p.id=n.account_id where n.type='payment_submitted' and p.email='a@x.com';
select count(*) from notifications n join profiles p on p.id=n.account_id where n.type='payment_submitted' and p.is_founder;
\echo [13] Reference deja utilisee par une autre entreprise (B) : refus
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select public.payment_request('starter') ->> 'id' as "BID" \gset
select public.payment_declare(:'BID','B','b@x.com',500000,'','om123456',current_date,null); reset role;
\echo [14] Fondateur : montant insuffisant -> refus de confirmer ; sans montant -> refus
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_payment_action(:'PID','confirm',null,1000000); select public.founder_payment_action(:'PID','confirm',null,null); reset role;
select count(*) from subscriptions where org='a@x.com';
\echo [15] Motif obligatoire pour refuser / suspect / infos ; suspect non notifie
set role authenticated; select public.founder_payment_action(:'PID','refuse',''); select public.founder_payment_action(:'PID','suspect','Reference inconnue chez Orange'); reset role;
select count(*) from notifications n join profiles p on p.id=n.account_id where p.email='a@x.com' and n.type like 'payment_%' and n.message ilike '%suspect%';
\echo [16] Demande d infos : l entreprise corrige puis redeclare
set role authenticated; select public.founder_payment_action(:'PID','request_info','Envoyez la capture complete'); reset role;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.payment_declare(:'PID','Acme','a@x.com',1500000,'622','OM123456',current_date,null); reset role;
select status from manual_payments where id=:'PID';
\echo [17] Confirmation : abonnement Pro actif 30 jours, montant recu = saisi
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_payment_action(:'PID','confirm','Reçu sur mon Orange Money',1500000)->>'status'; reset role;
select plan, status, source, (expires_at - started_at) from subscriptions where org='a@x.com';
select status, amount_received_gnf, confirmed_at is not null from manual_payments where id=:'PID';
\echo [18] Double confirmation : refusee, une seule souscription, expiry inchangee
set role authenticated; select public.founder_payment_action(:'PID','confirm',null,1500000); reset role;
\echo [19] La meme reference (casse differente) ne peut plus etre utilisee par B
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select public.payment_declare(:'BID','B','b@x.com',500000,'','Om123456',current_date,null); reset role;
\echo [20] Index unique : confirmer deux fois la meme reference (contournement direct) est impossible
insert into manual_payments(org,plan,period_days,amount_eur,rate,amount_expected_gnf,reference,confirmed_at,status) values ('x','pro',30,1,1,1,'ZZZ9999',now(),'activated');
insert into manual_payments(org,plan,period_days,amount_eur,rate,amount_expected_gnf,reference,confirmed_at,status) values ('y','pro',30,1,1,1,'zzz9999',now(),'activated');
\echo [21] Renouvellement (nouveau taux 12000 => 1800000 attendus) : prolonge depuis l echeance, ~60 jours cumules
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.payment_request('pro','renewal') ->> 'id' as "RID" \gset
select public.payment_declare(:'RID','Acme','a@x.com',1800000,'622','OM777001',current_date,null); reset role;
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_payment_action(:'RID','confirm',null,1800000)->>'status'; reset role;
select round(extract(epoch from (expires_at - now()))/86400) from subscriptions where org='a@x.com';
\echo [22] Historique : evenements enregistres (fondateur) ; refuse a l entreprise
set role authenticated; select jsonb_array_length(public.founder_payment_events(:'PID')); reset role;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.founder_payment_events(:'PID'); reset role;
\echo [23] Totaux (fondateur)
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_payments_summary()->>'confirmed_gnf', public.founder_payments_summary()->>'confirmed_count'; reset role;
\echo [24] Entreprise : historique limite a son organisation
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select jsonb_array_length(public.my_manual_payments()); reset role;
\echo [25] Agent : abonnement echu -> statut expire + notification (une seule fois)
update manual_payments set expires_at = now() - interval '1 day' where org='a@x.com' and status='activated';
select public._agent_manual_payments(); select public._agent_manual_payments();
select count(*) from notifications n join profiles p on p.id=n.account_id where p.email='a@x.com' and n.type='payment_expired';
\echo [26] Agent du fondateur : execution quotidienne isolee et journalisee
select (public.agents_daily_run()) is not null; select count(*) from agent_runs where agent='manual_payments';
\echo [27] Appels anonymes / acces direct aux tables refuses
set role anon; select public.payment_request('pro'); select public.payment_methods_public(); select * from manual_payments; reset role;
set role authenticated; select * from payment_methods; select * from manual_payment_events; reset role;
