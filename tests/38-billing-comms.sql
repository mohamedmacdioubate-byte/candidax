-- ⚠️ TEST base de test uniquement. Script 38 : rappels, identité de facturation, reçus.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate subscriptions; truncate manual_payments cascade; truncate billing_reminders;
alter table auth.users add column if not exists banned_until timestamptz;
update payment_methods set config = config || '{"countries":[]}' where id='orange_money_manual';
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"A","role":"entreprise"}'),(:'B','b@x.com','{"name":"B","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
update platform_settings set value='false' where key='founder_require_mfa';
\echo [1] essai finissant dans 2 jours -> rappel ; abonnement manuel finissant dans 2 jours -> rappel
insert into subscriptions(org,plan,status,expires_at,source) values ('a@x.com','starter','trial',now()+interval '2 days','manual'),('b@x.com','pro','active',now()+interval '2 days','manual');
select count(*) from jsonb_array_elements(public.billing_reminders_claim());
select string_agg(e->>'kind', ',' order by e->>'kind') from jsonb_array_elements(public.billing_reminders_claim()) e;
\echo [2] apres envoi : plus de doublon
select public.billing_reminder_done('a@x.com','trial_ending',(select expires_at from subscriptions where org='a@x.com'));
select count(*) from jsonb_array_elements(public.billing_reminders_claim());
\echo [3] Stripe actif renouvele automatiquement : pas de rappel ; annulation en fin de periode : rappel
update subscriptions set source='stripe', cancel_at_period_end=false where org='b@x.com';
select count(*) from jsonb_array_elements(public.billing_reminders_claim());
update subscriptions set cancel_at_period_end=true where org='b@x.com';
select count(*) from jsonb_array_elements(public.billing_reminders_claim());
\echo [4] expire depuis 2 jours -> rappel expired ; expire depuis 20 jours -> aucun
update subscriptions set expires_at=now()-interval '2 days', source='manual' where org='b@x.com';
select string_agg(e->>'kind', ',') from jsonb_array_elements(public.billing_reminders_claim()) e;
update subscriptions set expires_at=now()-interval '20 days' where org='b@x.com';
select count(*) from jsonb_array_elements(public.billing_reminders_claim());
\echo [5] acces refuse aux utilisateurs
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.billing_reminders_claim(); reset role;
\echo [6] identite de facturation : fondateur seulement
set role authenticated; select public.founder_billing_identity_save('X','Y','Z','e@x.com','p'); reset role;
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_billing_identity_save('CANDIDAX SARL','Conakry','RCCM-123','pay@candidax.com','Justificatif de paiement'); select public.founder_billing_identity_get()->>'name'; reset role;
\echo [7] reçu : visible seulement par son entreprise
insert into manual_payments(id,org,requested_by,kind,plan,period_days,amount_eur,rate,amount_expected_gnf,status,company_name,reference,confirmed_at,amount_received_gnf,starts_at,expires_at)
 values ('55555555-5555-4555-8555-555555555555','a@x.com',:'A','new','pro',30,49,10000,490000,'confirmed','A SARL','REF123',now(),490000,now(),now()+interval '30 days');
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select jsonb_array_length(public.my_receipts()); select public.receipt_data('55555555-5555-4555-8555-555555555555')->'issuer'->>'name'; reset role;
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select jsonb_array_length(public.my_receipts()); select public.receipt_data('55555555-5555-4555-8555-555555555555'); reset role;
