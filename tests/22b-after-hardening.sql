\pset tuples_only on
\set ON_ERROR_STOP off
\set B '44444444-4444-4444-8444-444444444444'
reset role; set role anon; select set_config('request.jwt.claim.sub','',false);
\echo [a] anon : candidature sur offre active (declencheurs ok) puis offres publiques
insert into job_applications(offer_uid,number,name,email,consent) values ('aaaaaaaa-0000-4000-8000-000000000001','N9','Anon','an@x.com',true);
select count(*)||' offre(s) visible(s)' from job_offers;
select count(*)||' profil(s) public(s) visibles (colonnes sures)' from (select id,name,headline from profiles) s;
\echo [b] anon : fonctions invitation/roles toujours dispo, declencheurs non appelables
select public.check_invite('ZZZ'); select count(*) from public.account_roles('k@x.com');
select public.handle_new_user();
select public.profiles_guard();
\echo [c] anon : tables privees
select count(*) from subscriptions; select count(*) from audit_logs; select count(*) from payments; select count(*) from notifications;
reset role;
\echo [d] CV : le candidat supprime son propre fichier, pas celui d un autre
insert into storage.objects(bucket_id,name,owner) values ('cvs','aaaaaaaa-0000-4000-8000-000000000001/cv1.pdf',null);
update job_applications set cv_path='aaaaaaaa-0000-4000-8000-000000000001/cv1.pdf', applicant_id='66666666-6666-4666-8666-666666666666' where number='N1';
set role authenticated; select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',false) \gset
delete from storage.objects where name='aaaaaaaa-0000-4000-8000-000000000001/cv1.pdf';
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',false) \gset
insert into storage.objects(bucket_id,name) values ('cvs','aaaaaaaa-0000-4000-8000-000000000001/cv2.pdf');
