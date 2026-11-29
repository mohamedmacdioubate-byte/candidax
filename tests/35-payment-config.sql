-- ⚠️ TEST base de test uniquement. Script 35 : devises/pays par moyen de paiement.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate manual_payments cascade;
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"A","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
update platform_settings set value='false' where key='founder_require_mfa';
update profiles set country='Guinée' where email='a@x.com';
\echo [1] fondateur : devise invalide et pays inconnu refuses
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated;
select public.founder_payment_method_save('stripe',true,'{"currencies":["EURO"],"countries":[]}');
select public.founder_payment_method_save('stripe',true,'{"currencies":["EUR"],"countries":["Atlantide"]}');
\echo [2] stripe limite a France -> indisponible pour A (Guinee)
select public.founder_payment_method_save('stripe',true,'{"currencies":["eur"],"countries":["France"]}');
reset role;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.payment_method_allowed('stripe',null), public.payment_methods_public()->'stripe'->>'available'; reset role;
\echo [3] pays Guinee -> disponible ; devise plan
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_payment_method_save('stripe',true,'{"currencies":["USD"],"countries":["Guinée"]}'); reset role;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.payment_method_allowed('stripe',null), public.payment_method_allowed('stripe','pro'); reset role;
\echo [4] entreprise ne peut pas configurer
set role authenticated; select public.founder_payment_method_save('stripe',false,'{}'); select public.founder_payment_status(); reset role;
\echo [5] Orange limite a France : demande refusee pour A
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_payment_method_save('orange_money_manual',true,'{"number":"622","beneficiary":"X","rate":10000,"countries":["France"]}'); reset role;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.payment_request('pro'); reset role;
\echo [6] Orange pays Guinee : demande OK
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_payment_method_save('orange_money_manual',true,'{"number":"622","beneficiary":"X","rate":10000,"countries":["Guinée"]}'); reset role;
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.payment_request('pro')->>'status'; reset role;
\echo [7] statut fondateur
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select jsonb_array_length(public.founder_payment_status()->'methods'); reset role;
