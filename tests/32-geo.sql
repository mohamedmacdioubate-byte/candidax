-- ⚠️ TEST léger : base de test uniquement. Pays/villes (script 31).
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade;
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"A","role":"entreprise"}');
update profiles set is_founder=true where email='f@x.com';
update platform_settings set value='false' where key='founder_require_mfa';
\echo [1] anonyme : liste des pays, villes de Guinee (Conakry present)
set role anon; select jsonb_array_length(public.geo_countries()); select public.geo_cities('Guinée') ? 'Conakry', public.geo_cities('GN') ? 'Paris'; reset role;
\echo [2] ville du bon pays : accepte
update profiles set country='Guinée', city='conakry' where email='a@x.com'; select country, city from profiles where email='a@x.com';
\echo [3] ville d un autre pays : refus ; pays inconnu : refus ; ville sans pays : refus
update profiles set country='France', city='Conakry' where email='a@x.com';
update profiles set country='Atlantide', city=null where email='a@x.com';
update profiles set country=null, city='Paris' where email='a@x.com';
select country, city from profiles where email='a@x.com';
\echo [4] entreprise ne peut pas gerer ; fondateur ajoute pays et ville
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.founder_geo_country_save('TG','Togo','fr',true); reset role;
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select public.founder_geo_country_save('TG','Togo','fr',true); select public.founder_geo_city_save('TG','Lomé',true); reset role;
select public.geo_cities('Togo');
\echo [5] ville desactivee : plus proposee ni acceptee
update cities set active=false where name='Lomé';
select public.geo_cities('Togo'); update profiles set country='Togo', city='Lomé' where email='a@x.com';
\echo [6] acces direct aux tables refuse
set role anon; select * from countries; reset role;
