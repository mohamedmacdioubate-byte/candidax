-- ⚠️ TEST base de test uniquement. Script 41 : badge, bilan d'expiration, radar, parrainage, droits.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
alter table auth.users add column if not exists last_sign_in_at timestamptz;
truncate auth.users cascade; truncate subscriptions; truncate referrals; truncate org_referral_codes; truncate usage_events; truncate manual_payments cascade; truncate feature_overrides;
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
\set C '55555555-5555-4555-8555-555555555555'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"Acme","role":"entreprise"}'),(:'B','b@x.com','{"name":"Beta","role":"entreprise"}'),(:'C','c@x.com','{"name":"Gamma","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
update platform_settings set value='false' where key='founder_require_mfa';
insert into job_offers(uid,owner_id,company,country,title,description,status,criteria) values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1',:'A','Acme','Guinée','Dev','d','active','{}');
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.careers_save(true,'Bienvenue') is not null; reset role;
select slug from org_careers where org='a@x.com' \gset
\echo [1] badge : sans abonnement=affiche ; essai pro=affiche ; pro actif=masque ; starter actif=affiche
select public.public_badge('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', null);
insert into subscriptions(org,plan,status,expires_at) values ('a@x.com','pro','trial',now()+interval '5 days');
select public.public_badge('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', null);
update subscriptions set status='active' where org='a@x.com';
select public.public_badge('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', null), public.public_badge(null, :'slug');
update subscriptions set plan='starter' where org='a@x.com';
select public.public_badge('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', null);
\echo [2] badge : exception fondateur pendant un essai starter=masque ; offre inconnue=affiche ; anon peut appeler
update subscriptions set status='trial' where org='a@x.com';
insert into feature_overrides(org,feature_key,enabled,starts_at,note) values ('a@x.com','removeBranding',true,now()-interval '1 hour','test');
select public.public_badge('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', null);
select public.public_badge('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', null);
set role anon; select public.public_badge('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', null); reset role;
\echo [3] bilan : hors fenetre=non ; dans 3 jours manuel=oui avec chiffres ; Stripe auto=non ; Stripe annule=oui
update subscriptions set plan='pro',status='active',source='manual',expires_at=now()+interval '10 days' where org='a@x.com';
set role authenticated; select public.my_expiry_summary()->>'applicable'; reset role;
update subscriptions set expires_at=now()+interval '3 days' where org='a@x.com';
insert into job_applications(id,offer_uid,number,name,email,phone,consent) values (gen_random_uuid(),'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1','N1','X','x@x.com','1',true);
set role authenticated; select (public.my_expiry_summary()->>'applicable')||' apps='||(public.my_expiry_summary()->>'applications')||' offres='||(public.my_expiry_summary()->>'active_offers')||' fonctions>0='||(jsonb_array_length(public.my_expiry_summary()->'features')>0); reset role;
update subscriptions set source='stripe',stripe_status='active',cancel_at_period_end=false where org='a@x.com';
set role authenticated; select public.my_expiry_summary()->>'applicable'; reset role;
update subscriptions set cancel_at_period_end=true where org='a@x.com';
set role authenticated; select public.my_expiry_summary()->>'applicable'; reset role;
\echo [4] parrainage : code stable ; attache B ; doublon, auto-parrainage, croisement, ancien, deja payant refuses
set role authenticated; select (public.my_referral()->>'code') is not null; reset role;
select code from org_referral_codes where org='a@x.com' \gset
set role authenticated; select (public.my_referral()->>'code')=:'code'; reset role;
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select public.referral_attach(:'code')->>'ok'; select public.referral_attach(:'code')->>'reason'; select public.referral_attach('zzzz')->>'reason'; reset role;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.my_referral()->'items'->0->>'status'; reset role;
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select (public.my_referral()->>'code') is not null; reset role;
select code as bcode from org_referral_codes where org='b@x.com' \gset
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.referral_attach(:'code')->>'reason'; select public.referral_attach(:'bcode')->>'reason'; reset role;
update profiles set created_at=now()-interval '30 days' where email='c@x.com';
select set_config('request.jwt.claim.sub',:'C',false) \gset
set role authenticated; select public.referral_attach(:'code')->>'reason'; reset role;
update profiles set created_at=now() where email='c@x.com';
insert into subscriptions(org,plan,status,expires_at,stripe_subscription,source) values ('c@x.com','pro','active',now()+interval '30 days','sub_1','stripe');
set role authenticated; select public.referral_attach(:'code')->>'reason'; reset role;
\echo [5] recompense : activation manuelle ne compte pas ; vrai paiement Stripe compte
select set_config('request.jwt.claim.sub','',false) \gset
insert into subscriptions(org,plan,status,expires_at,source) values ('b@x.com','pro','active',now()+interval '30 days','manual');
select paid_at is not null from referrals where referred_org='b@x.com';
update subscriptions set source='stripe',stripe_status='active',stripe_subscription='sub_b' where org='b@x.com';
select paid_at is not null, paid_method from referrals where referred_org='b@x.com';
\echo [6] attribution fondateur : parrain en renouvellement auto => confirmation exigee, date intacte ; sans auto => +1 mois ; 2e fois refusee
update subscriptions set cancel_at_period_end=false,expires_at=now()+interval '3 days' where org='a@x.com';
select expires_at::date from subscriptions where org='a@x.com' \gset
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_referral_grant('b@x.com',false); reset role;
select expires_at::date=:'expires_at' from subscriptions where org='a@x.com';
set role authenticated; select public.founder_referral_grant('b@x.com',true)->>'mode'; select public.founder_referral_grant('b@x.com',true); reset role;
select expires_at::date=:'expires_at', reward_status from subscriptions s, referrals r where s.org='a@x.com' and r.referred_org='b@x.com';
\echo [7] parrain Orange/manuel : +1 mois ; Orange confirme compte, manuel non
update subscriptions set source='orange_money',stripe_status=null,stripe_subscription=null where org='a@x.com';
update referrals set reward_status='none',granted_at=null,grant_mode=null where referred_org='b@x.com';
set role authenticated; select public.founder_referral_grant('b@x.com',false)->>'mode'; reset role;
select expires_at > now()+interval '30 days' from subscriptions where org='a@x.com';
\echo [8] non fondateur refuse partout
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.founder_radar(); select public.founder_referrals(); select public.founder_referral_grant('b@x.com',true); reset role;
\echo [9] radar : quota 80 % detecte ; inactive refusee tant que la mesure a moins de 14 jours
select set_config('request.jwt.claim.sub',:'F',false) \gset
insert into feature_overrides(org,feature_key,enabled,quota,starts_at,note) values ('c@x.com','offersLimit',true,1,now()-interval '1 hour','t');
insert into job_offers(uid,owner_id,company,country,title,description,status,criteria) values ('cccccccc-cccc-4ccc-8ccc-ccccccccccc1',:'C','Gamma','Guinée','Dev','d','active','{}');
insert into usage_events(user_id,org,name,created_at) values (:'C','c@x.com','app_open',now()-interval '2 days');
set role authenticated; select (public.founder_radar()->>'inactive_available'), jsonb_array_length(public.founder_radar()->'rows'), (public.founder_radar()->'rows'->0->'quota_alerts'->0->>'pct'), (public.founder_radar()->'rows'->0->>'inactive'); reset role;
update usage_events set created_at=now()-interval '40 days';
update auth.users set last_sign_in_at=now()-interval '30 days' where email='c@x.com';
update profiles set created_at=now()-interval '60 days' where email='c@x.com';
set role authenticated; select (public.founder_radar()->>'inactive_available'), (select count(*) from jsonb_array_elements(public.founder_radar()->'rows') x where (x->>'inactive')::boolean); reset role;
\echo [10] droits : anon sans acces aux fonctions et tables
set role anon; select public.my_referral(); reset role;
set role anon; select public.founder_radar(); reset role;
set role authenticated; select count(*) from referrals; reset role;
set role authenticated; select count(*) from org_referral_codes; reset role;
