-- =========================================================================
-- CANDIDAX — Script 26 : tests de compétences sécurisés, comparaison de profils, détection des
-- compétences, historique des activités. À exécuter APRÈS les scripts 1 à 25. Relançable sans danger.
-- Les droits (forfaits, limites) restent entièrement pilotés par le fondateur (matrice Forfaits).
-- Les bonnes réponses ne quittent JAMAIS la base : la note est calculée par le serveur.
-- =========================================================================

-- ---------- 1) Fonctionnalités au catalogue ----------
insert into features(key, module, label, description, kind, unit, period, sort) values
  ('skillTests','interviews','Tests de compétences (QCM sécurisés)','Tests notés par le serveur, limités dans le temps, un essai par candidature','boolean','','none',200),
  ('skillTestsActive','interviews','Tests de compétences actifs (limite)','Nombre maximum de tests actifs en même temps','quota','tests','none',210),
  ('profileComparison','analytics','Comparaison de profils','Comparer côte à côte 2 à 4 candidats','boolean','','none',220),
  ('skillDetection','ia','Détection des compétences','Repère les compétences dans les CV (sans IA, sans coût)','boolean','','none',230),
  ('activityLog','hr','Historique des activités','Journal des actions de l''entreprise','boolean','','none',240)
on conflict (key) do nothing;

insert into plan_features(plan_id, feature_key, enabled, quota)
select p.id, f.key, (p.id <> 'starter'), case when f.key = 'skillTestsActive' then (case when p.id = 'pro' then 5 else null end) else null end
from plans p cross join features f
where f.key in ('skillTests','skillTestsActive','profileComparison','skillDetection','activityLog')
on conflict do nothing;

-- ---------- 2) Tests de compétences ----------
create or replace function public._offer_org(p_offer uuid) returns text
language sql stable security definer set search_path = public as $$
  select lower(coalesce(p.org_id, p.email)) from job_offers o join profiles p on p.id = o.owner_id where o.uid = p_offer $$;
revoke execute on function public._offer_org(uuid) from public, anon, authenticated;

create table if not exists skill_tests (
  id uuid primary key default gen_random_uuid(),
  org text not null,
  offer_uid uuid not null references job_offers(uid) on delete cascade,
  title text not null check (char_length(title) between 1 and 120),
  pass_percent int not null default 60 check (pass_percent between 0 and 100),
  time_limit_min int not null default 0 check (time_limit_min between 0 and 240),
  active boolean not null default true,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  unique (offer_uid)
);
create table if not exists skill_test_questions (
  id uuid primary key default gen_random_uuid(),
  test_id uuid not null references skill_tests(id) on delete cascade,
  position int not null,
  question text not null check (char_length(question) between 3 and 400),
  options jsonb not null,
  correct int not null check (correct between 0 and 5),
  points int not null default 1 check (points between 1 and 10)
);
create index if not exists skill_q_idx on skill_test_questions(test_id, position);
create table if not exists skill_attempts (
  id uuid primary key default gen_random_uuid(),
  test_id uuid not null references skill_tests(id) on delete cascade,
  org text not null,
  application_id uuid not null references job_applications(id) on delete cascade,
  applicant_id uuid not null,
  started_at timestamptz not null default now(),
  submitted_at timestamptz,
  score int, max_score int, passed boolean, late boolean not null default false,
  answers jsonb,
  unique (test_id, application_id)
);
create index if not exists skill_att_org on skill_attempts(org, submitted_at desc);

alter table skill_tests enable row level security;
alter table skill_test_questions enable row level security;
alter table skill_attempts enable row level security;
revoke all on skill_tests, skill_test_questions, skill_attempts from anon, authenticated;
-- Lecture : membres de l'organisation uniquement (jamais les candidats) ; écriture : fonctions uniquement
drop policy if exists skill_tests_sel on skill_tests; drop policy if exists skill_q_sel on skill_test_questions; drop policy if exists skill_att_sel on skill_attempts;
create policy skill_tests_sel on skill_tests for select to authenticated using (org = lower(coalesce(public.my_org(), '')));
create policy skill_q_sel on skill_test_questions for select to authenticated
  using (exists (select 1 from skill_tests t where t.id = test_id and t.org = lower(coalesce(public.my_org(), ''))));
create policy skill_att_sel on skill_attempts for select to authenticated using (org = lower(coalesce(public.my_org(), '')));
grant select on skill_tests, skill_test_questions to authenticated;
grant select (id, test_id, org, application_id, started_at, submitted_at, score, max_score, passed, late) on skill_attempts to authenticated; -- jamais les réponses brutes

create or replace function public.save_skill_test(p_offer uuid, p_title text, p_pass int, p_limit int, p_questions jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); tid uuid; q jsonb; i int := 0; n int; qt int; opts jsonb; act int;
begin
  if auth.uid() is null or o = '' then raise exception 'non_autorise'; end if;
  if not public.has_feature('skillTests') then raise exception 'feature_locked:skillTests'; end if;
  if public._offer_org(p_offer) is distinct from o then raise exception 'offre_introuvable'; end if;
  if jsonb_typeof(p_questions) <> 'array' or jsonb_array_length(p_questions) not between 1 and 30 then raise exception 'questions_invalides'; end if;
  select id into tid from skill_tests where offer_uid = p_offer;
  if tid is not null and exists (select 1 from skill_attempts where test_id = tid and submitted_at is not null) then raise exception 'test_verrouille'; end if;
  if tid is null then
    select quota into qt from public._entitlement(o, 'skillTestsActive');
    select count(*) into act from skill_tests where org = o and active;
    if qt is not null and qt >= 0 and act >= qt then raise exception 'limite_tests'; end if;
    insert into skill_tests(org, offer_uid, title, pass_percent, time_limit_min) values (o, p_offer, left(trim(p_title), 120), least(greatest(coalesce(p_pass, 60), 0), 100), least(greatest(coalesce(p_limit, 0), 0), 240)) returning id into tid;
  else
    update skill_tests set title = left(trim(p_title), 120), pass_percent = least(greatest(coalesce(p_pass, 60), 0), 100), time_limit_min = least(greatest(coalesce(p_limit, 0), 0), 240), active = true where id = tid;
    delete from skill_attempts where test_id = tid; delete from skill_test_questions where test_id = tid;
  end if;
  for q in select * from jsonb_array_elements(p_questions) loop
    i := i + 1; opts := q->'options';
    if jsonb_typeof(opts) <> 'array' then raise exception 'options_invalides'; end if;
    n := jsonb_array_length(opts);
    if n not between 2 and 6 or (q->>'correct')::int not between 0 and n - 1 then raise exception 'options_invalides'; end if;
    if exists (select 1 from jsonb_array_elements_text(opts) x where char_length(x) not between 1 and 200) then raise exception 'options_invalides'; end if;
    insert into skill_test_questions(test_id, position, question, options, correct, points)
    values (tid, i, left(q->>'question', 400), opts, (q->>'correct')::int, least(greatest(coalesce((q->>'points')::int, 1), 1), 10));
  end loop;
  insert into org_activity(org, actor, actor_email, kind, text)
  values (o, auth.uid(), (select email from profiles where id = auth.uid()), 'test.saved', 'Test de compétences enregistré : ' || left(trim(p_title), 80));
  return tid;
end $$;

create or replace function public.set_skill_test_active(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); qt int; act int;
begin
  if auth.uid() is null or o = '' then raise exception 'non_autorise'; end if;
  if not exists (select 1 from skill_tests where id = p_id and org = o) then raise exception 'introuvable'; end if;
  if p_active then
    select quota into qt from public._entitlement(o, 'skillTestsActive');
    select count(*) into act from skill_tests where org = o and active and id <> p_id;
    if qt is not null and qt >= 0 and act >= qt then raise exception 'limite_tests'; end if;
  end if;
  update skill_tests set active = coalesce(p_active, false) where id = p_id;
end $$;

create or replace function public.delete_skill_test(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), ''));
begin
  if auth.uid() is null or o = '' then raise exception 'non_autorise'; end if;
  delete from skill_tests where id = p_id and org = o;
end $$;

-- Côté candidat : liste de mes candidatures ayant un test actif (sans aucune réponse)
create or replace function public.my_pending_tests() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('application_id', a.id, 'title', t.title, 'time_limit_min', t.time_limit_min,
            'questions', (select count(*) from skill_test_questions q where q.test_id = t.id),
            'done', (at.submitted_at is not null), 'score', at.score, 'max', at.max_score, 'passed', at.passed))
    from job_applications a join skill_tests t on t.offer_uid = a.offer_uid and t.active
    left join skill_attempts at on at.test_id = t.id and at.application_id = a.id
    where a.applicant_id = auth.uid()
      and coalesce((select enabled from public._entitlement(t.org, 'skillTests')), false)), '[]'::jsonb);
end $$;

-- Démarre (ou reprend) le test : le chronomètre court depuis le premier affichage. Jamais de bonnes réponses.
create or replace function public.start_skill_test(p_app uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a job_applications%rowtype; t skill_tests%rowtype; at skill_attempts%rowtype;
begin
  if auth.uid() is null then raise exception 'non_autorise'; end if;
  select * into a from job_applications where id = p_app and applicant_id = auth.uid();
  if not found then raise exception 'introuvable'; end if;
  select * into t from skill_tests where offer_uid = a.offer_uid and active;
  if not found or not coalesce((select enabled from public._entitlement(t.org, 'skillTests')), false) then raise exception 'pas_de_test'; end if;
  select * into at from skill_attempts where test_id = t.id and application_id = a.id;
  if found and at.submitted_at is not null then
    return jsonb_build_object('status', 'done', 'score', at.score, 'max', at.max_score, 'passed', at.passed);
  end if;
  if not found then
    insert into skill_attempts(test_id, org, application_id, applicant_id) values (t.id, t.org, a.id, auth.uid()) returning * into at;
  end if;
  return jsonb_build_object('status', 'open', 'title', t.title, 'time_limit_min', t.time_limit_min, 'started_at', at.started_at, 'now', now(),
    'questions', (select jsonb_agg(jsonb_build_object('question', q.question, 'options', q.options, 'points', q.points) order by q.position) from skill_test_questions q where q.test_id = t.id));
end $$;

create or replace function public.submit_skill_test(p_app uuid, p_answers jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a job_applications%rowtype; t skill_tests%rowtype; at skill_attempts%rowtype; q record; sc int := 0; mx int := 0; i int := 0; late boolean; pct int; ok boolean; nq int; is_late boolean;
begin
  if auth.uid() is null then raise exception 'non_autorise'; end if;
  select * into a from job_applications where id = p_app and applicant_id = auth.uid();
  if not found then raise exception 'introuvable'; end if;
  select * into t from skill_tests where offer_uid = a.offer_uid;
  if not found then raise exception 'pas_de_test'; end if;
  select * into at from skill_attempts where test_id = t.id and application_id = a.id for update;
  if not found then raise exception 'non_demarre'; end if;
  if at.submitted_at is not null then raise exception 'deja_passe'; end if;
  select count(*) into nq from skill_test_questions where test_id = t.id;
  if jsonb_typeof(p_answers) <> 'array' or jsonb_array_length(p_answers) <> nq then raise exception 'reponses_invalides'; end if;
  is_late := t.time_limit_min > 0 and now() > at.started_at + make_interval(mins => t.time_limit_min) + interval '60 seconds';
  for q in select * from skill_test_questions where test_id = t.id order by position loop
    mx := mx + q.points;
    if not is_late and (p_answers->>i) ~ '^\d+$' and (p_answers->>i)::int = q.correct then sc := sc + q.points; end if;
    i := i + 1;
  end loop;
  pct := case when mx = 0 then 0 else round(sc * 100.0 / mx)::int end;
  ok := (not is_late) and pct >= t.pass_percent;
  update skill_attempts set submitted_at = now(), score = sc, max_score = mx, passed = ok, late = is_late, answers = p_answers where id = at.id;
  insert into org_activity(org, actor, actor_email, kind, text) values (t.org, null, '', 'test.completed', 'Un candidat a terminé le test « ' || left(t.title, 80) || ' »');
  return jsonb_build_object('status', 'done', 'score', sc, 'max', mx, 'passed', ok, 'late', is_late);
end $$;

-- ---------- 3) Historique des activités (visible par l'entreprise) ----------
create table if not exists org_activity (
  id bigserial primary key,
  org text not null,
  at timestamptz not null default now(),
  actor uuid,
  actor_email text not null default '',
  kind text not null,
  text text not null check (char_length(text) <= 300)
);
create index if not exists org_activity_idx on org_activity(org, at desc);
alter table org_activity enable row level security;
revoke all on org_activity from anon, authenticated;
drop policy if exists org_activity_sel on org_activity;
create policy org_activity_sel on org_activity for select to authenticated
  using (org = lower(coalesce(public.my_org(), '')) and public.has_feature('activityLog'));
grant select on org_activity to authenticated;

create or replace function public.log_activity(p_kind text, p_text text) returns void
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), ''));
begin
  if auth.uid() is null or o = '' then return; end if;
  if p_kind not in ('offer.toggle','offer.delete','offer.create','candidate.stage','candidate.add','cv.view','export','compare','sourcing.save','settings') then return; end if;
  if (select count(*) from org_activity where org = o and actor = auth.uid() and at > now() - interval '1 minute') > 60 then return; end if;
  insert into org_activity(org, actor, actor_email, kind, text) values (o, auth.uid(), coalesce((select email from profiles where id = auth.uid()), ''), p_kind, left(coalesce(p_text, ''), 300));
end $$;

-- Candidature reçue : trace automatique (aucune donnée personnelle du candidat dans le texte)
create or replace function public._app_created_activity() returns trigger
language plpgsql security definer set search_path = public as $$
declare o text; t text;
begin
  begin
    select public._offer_org(new.offer_uid), (select title from job_offers where uid = new.offer_uid) into o, t;
    if o is not null then insert into org_activity(org, kind, text) values (o, 'application.created', 'Nouvelle candidature pour « ' || left(coalesce(t, ''), 120) || ' »'); end if;
  exception when others then null;
  end;
  return new;
end $$;
drop trigger if exists app_created_activity_trg on job_applications;
create trigger app_created_activity_trg after insert on job_applications for each row execute function public._app_created_activity();

create or replace function public.founder_org_activity(p_org text, p_limit int default 100) returns setof org_activity
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return query select * from org_activity where org = lower(p_org) order by at desc limit least(greatest(p_limit, 1), 300);
end $$;

-- ---------- 4) Droits d'exécution ----------
revoke execute on function public.save_skill_test(uuid,text,int,int,jsonb), public.set_skill_test_active(uuid,boolean), public.delete_skill_test(uuid),
  public.my_pending_tests(), public.start_skill_test(uuid), public.submit_skill_test(uuid,jsonb), public.log_activity(text,text), public.founder_org_activity(text,int) from public, anon;
grant execute on function public.save_skill_test(uuid,text,int,int,jsonb), public.set_skill_test_active(uuid,boolean), public.delete_skill_test(uuid),
  public.my_pending_tests(), public.start_skill_test(uuid), public.submit_skill_test(uuid,jsonb), public.log_activity(text,text), public.founder_org_activity(text,int) to authenticated;
revoke execute on function public._app_created_activity() from public, anon, authenticated;
