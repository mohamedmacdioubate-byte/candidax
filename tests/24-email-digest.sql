-- ⚠️ Test : base de test uniquement.
\pset tuples_only on
\set ON_ERROR_STOP off
\echo [1] anon / authenticated ne peuvent pas appeler claim/done
set role authenticated; select public.notif_digest_claim(); select public.notif_digest_done('b@x.com');
reset role; set role anon; select public.notif_digest_claim();
reset role;
\echo [2] resume : b@x.com a 2 candidatures (1 offre), a@x.com aucune
select public.notif_digest_claim();
\echo [3] preferences : membre non proprietaire refuse, proprietaire OK
select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',false);
set role authenticated; select public.set_notif_prefs(false);
reset role; select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
set role authenticated; select public.get_notif_prefs(); select public.set_notif_prefs(false); select public.get_notif_prefs();
reset role;
\echo [4] desactive : plus de resume
select public.notif_digest_claim();
\echo [5] reactive puis done : plus rien jusqu a nouvelle candidature
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',false);
set role authenticated; select public.set_notif_prefs(true); reset role;
select public.notif_digest_claim();
select public.notif_digest_done('b@x.com');
select public.notif_digest_claim();
\echo [6] compte suspendu exclu
update auth.users set banned_until='infinity' where email='b@x.com';
update org_notif_prefs set last_sent_at=now()-interval '3 days' where org='b@x.com';
select public.notif_digest_claim();
update auth.users set banned_until=null where email='b@x.com';
select set_config('request.jwt.claim.sub','',false);
