-- ⚠️ Test : base de test uniquement.
\pset tuples_only on
\set ON_ERROR_STOP off
delete from perf_samples;
select public.perf_record('[{"id":"db","ok":true,"ms":100},{"id":"db","ok":true,"ms":300},{"id":"db","ok":false,"ms":900},{"id":"ai","ok":true,"ms":50}]'::jsonb);
\echo [1] anon/authenticated ne peuvent pas ecrire ni lire
set role authenticated; select public.perf_record('[{"id":"x","ok":true,"ms":1}]'::jsonb); select count(*) from perf_samples; reset role;
\echo [2] non fondateur refuse
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false); set role authenticated; select public.founder_perf(7); reset role;
\echo [3] fondateur : agregats
insert into auth.users(id,email) values ('99999999-9999-4999-8999-999999999999','f@x.com') on conflict do nothing;
insert into profiles(id,email,name,role,is_founder) values ('99999999-9999-4999-8999-999999999999','f@x.com','F','candidat',true) on conflict (id) do update set is_founder=true;
select set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',false); set role authenticated; select public.founder_perf(7); reset role;
delete from profiles where id='99999999-9999-4999-8999-999999999999'; delete from auth.users where id='99999999-9999-4999-8999-999999999999'; delete from perf_samples; select set_config('request.jwt.claim.sub','',false);
