-- ⚠️ TEST base de test uniquement. Script 39 : espace de recrutement public + candidats qui rejoignent.
\pset pager off
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; truncate org_careers; truncate job_offers cascade;
\set A '22222222-2222-4222-8222-222222222222'
\set B '44444444-4444-4444-8444-444444444444'
\set C '55555555-5555-4555-8555-555555555555'
insert into auth.users(id,email,raw_user_meta_data) values (:'A','a@x.com','{"name":"ACME","role":"entreprise"}'),(:'B','b@x.com','{"name":"Beta","role":"entreprise"}'),(:'C','c@x.com','{"name":"Cand Un","role":"candidat"}');
update profiles set headline='Dev', skills='js', city='Conakry', country='Guinée', phone='622' where email='c@x.com';
insert into job_offers(uid,owner_id,company,country,title,description,status,criteria) values
 (gen_random_uuid(),:'A','ACME','Guinée','Dev actif','desc','active','{}'),
 (gen_random_uuid(),:'A','ACME','Guinée','Ancien poste','desc','closed','{}'),
 (gen_random_uuid(),:'B','Beta','Guinée','Offre Beta','desc','active','{}');
\echo [1] entreprise A obtient un lien ; stable aux appels suivants
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select length(public.my_careers()->>'slug'); select (public.my_careers()->>'slug') = (public.my_careers()->>'slug'); reset role;
select slug as sl from org_careers where org='a@x.com' \gset
\echo [2] page publique (anonyme) : seulement les offres ACME ouvertes
set role anon; select public.careers_public(:'sl')->>'company'; select jsonb_array_length(public.careers_public(:'sl')->'offers'); select public.careers_public('inconnu123456') is null; select public.careers_public('x'' or 1=1') is null; reset role;
\echo [3] lien desactive -> page introuvable
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.careers_save(false,'Bienvenue'); reset role;
set role anon; select public.careers_public(:'sl') is null; reset role;
set role authenticated; select public.careers_save(true,'Bienvenue'); reset role;
\echo [4] le candidat rejoint ; doublon sans effet ; entreprise refusee
select set_config('request.jwt.claim.sub',:'C',false) \gset
set role authenticated; select public.careers_join(:'sl')->>'company'; select public.careers_join(:'sl')->>'company'; reset role;
select count(*) from org_candidate_links;
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select public.careers_join(:'sl'); reset role;
\echo [5] ACME voit le candidat (champs partages) ; Beta n en voit aucun ; pas de telephone
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select jsonb_array_length(public.my_careers_candidates()); select (public.my_careers_candidates()->0) ? 'phone'; select public.my_careers_candidates()->0->>'name'; reset role;
select set_config('request.jwt.claim.sub',:'B',false) \gset
set role authenticated; select jsonb_array_length(public.my_careers_candidates()); reset role;
\echo [6] notification creee pour ACME
select count(*) from notifications n join profiles p on p.id=n.account_id where p.email='a@x.com' and n.message like '%rejoint%';
\echo [7] le candidat se retire : ACME ne le voit plus
select set_config('request.jwt.claim.sub',:'C',false) \gset
set role authenticated; select jsonb_array_length(public.my_joined_companies()); select public.careers_leave('a@x.com'); select jsonb_array_length(public.my_joined_companies()); reset role;
\echo [8] changement de lien : l ancien ne marche plus ; un candidat ne peut pas changer le lien
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.careers_save(true,'ok',true); reset role;
set role anon; select public.careers_public(:'sl') is null; reset role;
select set_config('request.jwt.claim.sub',:'C',false) \gset
set role authenticated; select public.careers_save(true,'x',true); select public.my_careers(); reset role;
\echo [9] aucun acces direct aux tables
set role authenticated; select count(*) from org_candidate_links; reset role;
