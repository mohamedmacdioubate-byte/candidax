-- ⚠️ TEST léger : base de test uniquement. Conditions v2 + Conditions Guardian (scripts 32-34).
\pset tuples_only on
\set ON_ERROR_STOP off
truncate auth.users cascade; delete from notifications; delete from legal_guardian_reports;
\set F '33333333-3333-4333-8333-333333333333'
\set A '22222222-2222-4222-8222-222222222222'
\set C '55555555-5555-4555-8555-555555555555'
insert into auth.users(id,email,raw_user_meta_data) values (:'F','f@x.com','{"name":"F","role":"entreprise"}'),(:'A','a@x.com','{"name":"A","role":"entreprise"}'),(:'C','c@x.com','{"name":"C","role":"candidat"}');
update profiles set is_founder=true where email='f@x.com';
update platform_settings set value='false' where key='founder_require_mfa';
\echo [1] anonyme : 2 textes en vigueur (v1) seulement ; brouillons invisibles ; tables fermees
set role anon; select jsonb_array_length(public.legal_current()); select * from legal_documents; reset role;
\echo [2] entreprise : doit accepter 2 documents ; candidat : 2 aussi (generaux)
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select jsonb_array_length(public.legal_pending()); reset role;
select set_config('request.jwt.claim.sub',:'C',false) \gset
set role authenticated; select jsonb_array_length(public.legal_pending()); reset role;
\echo [3] fondateur publie le brouillon terms v2 : analyse sans erreur critique attendue sur un texte complet
select set_config('request.jwt.claim.sub',:'F',false) \gset
select id as "T2" from legal_documents where kind='terms' and version=2 \gset
select id as "CO" from legal_documents where kind='terms_company' \gset
select id as "CA" from legal_documents where kind='terms_candidate' \gset
set role authenticated; select public.founder_legal_analyze(:'T2')->'counts'; reset role;
\echo [4] texte volontairement mauvais : exclusion abusive, promesse absolue, contradiction remboursement, ambiguite
set role authenticated;
select public.founder_legal_save('terms','Conditions test',
 '[{"title":"Responsabilité","text":"Candidax décline toute responsabilité en aucun cas responsable. Les résultats de l''IA sont sans erreur."},{"title":"Remboursement","text":"Aucun remboursement. Le client sera remboursé intégralement dans certains cas, etc. Suspension à notre seule discrétion et sans préavis."},{"title":"Court","text":"Voir ci-dessus."}]','Test') as "BAD" \gset
select jsonb_path_query_array(public.founder_legal_analyze(:'BAD')->'findings','$[*].title');
select public.founder_legal_analyze(:'BAD')->'counts';
\echo [5] publication refusee sans confirmation (critique), acceptee avec confirmation explicite
select public.founder_legal_publish(:'BAD');
select public.founder_legal_publish(:'BAD', true);
reset role;
select version, published from legal_documents where kind='terms' order by version;
\echo [6] comparaison de versions : clauses ajoutees / supprimees / modifiees vs version precedente
set role authenticated;
select public.founder_legal_save('terms','Conditions v4',
 '[{"title":"Responsabilité","text":"Candidax répond de la disponibilité du service et de la sécurité des données. L''IA peut se tromper."},{"title":"Nouveau sujet","text":"Une toute nouvelle clause ajoutée pour le test de comparaison."}]','Réécriture') as "V4" \gset
select public.founder_legal_analyze(:'V4')->'diff'; reset role;
\echo [7] version publiee figee (modification / suppression refusees)
update legal_documents set body='x piratage du texte' where id=:'BAD'; delete from legal_documents where id=:'BAD'; update legal_documents set clauses='[]' where id=:'BAD';
\echo [8] restauration d une ancienne version dans le brouillon (jamais publiee seule)
set role authenticated; select public.founder_legal_restore(:'T2') is not null; reset role;
select version, published, change_summary from legal_documents where kind='terms' and not published;
\echo [9] publier les documents entreprise / candidat (confirmation si critique)
set role authenticated; select public.founder_legal_analyze(:'CO')->'counts'; select public.founder_legal_publish(:'CO',true); select public.founder_legal_publish(:'CA',true); reset role;
\echo [10] roles : entreprise a 3 docs (terms, privacy, company), candidat 3 (terms, privacy, candidate)
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select (select string_agg(x->>'kind', ',' order by x->>'kind') from jsonb_array_elements(public.legal_pending()) x); reset role;
select set_config('request.jwt.claim.sub',:'C',false) \gset
set role authenticated; select (select string_agg(x->>'kind', ',' order by x->>'kind') from jsonb_array_elements(public.legal_pending()) x); reset role;
\echo [11] refus : enregistre comme refus, reste en attente ; acceptation explicite ensuite
select id as "TT" from legal_documents where kind='terms' and published order by version desc limit 1 \gset
set role authenticated; select public.legal_refuse(:'TT'); select jsonb_array_length(public.legal_pending()); reset role;
select status, account_type, doc_ref is not null from legal_acceptances where doc_id=:'TT' and user_id=:'C';
set role authenticated; select public.legal_accept(:'TT'); select jsonb_array_length(public.legal_pending()); reset role;
select status, account_type, left(doc_ref,12) from legal_acceptances where doc_id=:'TT' and user_id=:'C';
\echo [12] une entreprise ne peut pas accepter le document candidat ; accepter la version en vigueur est possible
select set_config('request.jwt.claim.sub',:'A',false) \gset
set role authenticated; select public.legal_accept(:'CA'); select public.legal_accept(:'T2'); reset role;
\echo [13] entreprise : aucune fonction fondateur
set role authenticated; select public.founder_legal_analyze(:'T2'); select public.founder_legal_restore(:'T2'); select public.founder_legal_reports(); select public.founder_legal_publish(:'T2'); reset role;
\echo [14] tableau de bord : pourcentages par type de compte, comptes en attente, rapports
select set_config('request.jwt.claim.sub',:'F',false) \gset
set role authenticated; select jsonb_path_query_array(public.founder_legal_dashboard()->'docs', '$[*] ? (@.kind=="terms").candidat'); select jsonb_array_length(public.founder_legal_pending_accounts(:'TT')); select jsonb_array_length(public.founder_legal_reports()) > 0; select jsonb_array_length(public.founder_legal_dashboard()->'history'); reset role;
\echo [15] rapport lie au texte exact : modifier le brouillon apres analyse ne reutilise pas l ancien rapport
set role authenticated; select public.founder_legal_save('terms','Conditions v5','[{"title":"A","text":"Texte neutre assez long pour passer la validation du test."},{"title":"B","text":"Autre texte neutre assez long pour passer la validation du test."},{"title":"C","text":"Troisieme texte neutre assez long pour passer la validation du test."}]','Neutre') as "V5" \gset
select public.founder_legal_analyze(:'V5')->'counts'->>'critique'; select public.founder_legal_save('terms','Conditions v5','[{"title":"A","text":"Candidax décline toute responsabilité sans erreur possible."},{"title":"B","text":"Autre texte neutre assez long pour passer la validation du test."},{"title":"C","text":"Troisieme texte neutre assez long pour passer la validation du test."}]','Neutre');
select public.founder_legal_publish(:'V5'); select public.founder_legal_publish(:'V5', true); reset role;
\echo [16] Guardian quotidien toujours actif
select public._agent_conditions_guardian() is not null; select public.agents_daily_run() is not null;
