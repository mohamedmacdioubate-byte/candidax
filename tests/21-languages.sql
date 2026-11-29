-- ⚠️ TEST DESTRUCTIF : base de test uniquement, jamais en production.
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate ui_translations;
insert into auth.users(id,email,raw_user_meta_data) values ('22222222-2222-4222-8222-222222222222','f@x.com','{"name":"F","role":"entreprise"}'),('44444444-4444-4444-8444-444444444444','e@x.com','{"name":"E","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
set role authenticated; select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false) \gset
\echo [1] fondateur : es/pt/ar acceptes, langue inconnue refusee
select public.founder_save_translations('es','{"Bonjour":"Hola"}'),public.founder_save_translations('pt','{"Bonjour":"Olá"}'),public.founder_save_translations('ar','{"Bonjour":"مرحبا"}');
select public.founder_save_translations('xx','{"a":"b"}');
\echo [2] entreprise ordinaire : refus
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false) \gset
select public.founder_save_translations('es','{"x":"y"}');
select count(*)||' traductions lisibles' from ui_translations;
