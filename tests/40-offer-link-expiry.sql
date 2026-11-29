-- ⚠️ TEST base de test uniquement. Script 40 : expiration du lien d'une offre, choisie par entreprise.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate org_careers; truncate job_offers cascade;
\set A '22222222-2222-4222-8222-222222222222'
insert into auth.users(id,email,raw_user_meta_data) values (:'A','a@x.com','{"name":"ACME","role":"entreprise"}');
insert into job_offers(uid,owner_id,company,country,title,description,status,criteria,link_expires_at) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1',:'A','ACME','Guinée','Jamais','d','active','{}',null),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2',:'A','ACME','Guinée','Dans 3 jours','d','active','{}',now()+interval '3 days'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3',:'A','ACME','Guinée','Expiree','d','active','{}',now()-interval '1 hour');
\echo [1] candidature anonyme : lien sans expiration OK, lien valide OK, lien expire REFUSE
set role anon;
insert into job_applications(id,offer_uid,number,name,email,phone,consent) values (gen_random_uuid(),'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1','N1','A','a1@x.com','1',true);
insert into job_applications(id,offer_uid,number,name,email,phone,consent) values (gen_random_uuid(),'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2','N2','A','a2@x.com','1',true);
insert into job_applications(id,offer_uid,number,name,email,phone,consent) values (gen_random_uuid(),'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3','N3','A','a3@x.com','1',true);
reset role;
select count(*) from job_applications;
\echo [2] entreprise prolonge echeance : les candidatures reprennent
update job_offers set link_expires_at = now()+interval '2 days' where uid='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3';
set role anon;
insert into job_applications(id,offer_uid,number,name,email,phone,consent) values (gen_random_uuid(),'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3','N4','A','a4@x.com','1',true);
reset role;
select count(*) from job_applications;
\echo [3] entreprise raccourcit : expire maintenant -> refuse
update job_offers set link_expires_at = now()-interval '1 minute' where uid='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2';
set role anon;
insert into job_applications(id,offer_uid,number,name,email,phone,consent) values (gen_random_uuid(),'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2','N5','A','a5@x.com','1',true);
reset role;
select count(*) from job_applications;
\echo [4] echeance a plus de 5 ans refusee
update job_offers set link_expires_at = now()+interval '6 years' where uid='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1';
\echo [5] changements journalises
select count(*) >= 2 from audit_logs where action='offer.link_expiry';
\echo [6] espace de recrutement : seules les offres valides (sans expiration + prolongee = 2)
insert into org_careers(org,slug) values ('a@x.com','abcd1234efgh');
select jsonb_array_length(public.careers_public('abcd1234efgh')->'offers');
