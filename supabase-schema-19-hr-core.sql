-- =========================================================================
-- CANDIDAX Enterprise — Script 19 : CŒUR MÉTIER RH (tâches, bibliothèque de questions d'entretien)
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 18. Peut être relancé sans danger.
-- Les droits (forfaits) sont vérifiés par la base : une entreprise dont le forfait n'inclut pas la
-- fonctionnalité ne peut ni créer ni modifier ces données, même en contournant l'interface.
-- =========================================================================

-- ---------- 1) Nouvelles fonctionnalités au catalogue (réglables par le fondateur) ----------
insert into features(key, module, label, description, kind, unit, period, sort) values
  ('tasks','hr','Tâches','Gestion des tâches de recrutement (échéances, suivi)','boolean','','none',150),
  ('interviewLibrary','interviews','Bibliothèque de questions d''entretien','Questions par catégorie, réutilisables','boolean','','none',160),
  ('aiInterviewQuestions','ia','Questions d''entretien par IA','Génération de questions d''entretien adaptées à un poste','boolean','','none',170),
  ('duplicateDetection','trust','Détection des doublons','Repère les candidats et candidatures en double','boolean','','none',180),
  ('hrExports','analytics','Exports (CSV / impression PDF)','Export des indicateurs et des candidats','boolean','','none',190)
on conflict (key) do nothing;

-- Valeurs par défaut (le fondateur les modifie ensuite) : Starter = tâches ; Pro et plus = tout
insert into plan_features(plan_id, feature_key, enabled, quota)
select p.id, f.key, (f.key = 'tasks' or p.id <> 'starter'), null
from plans p cross join features f
where f.key in ('tasks','interviewLibrary','aiInterviewQuestions','duplicateDetection','hrExports')
on conflict do nothing;

-- ---------- 2) Tâches ----------
create table if not exists tasks (
  id uuid primary key default gen_random_uuid(),
  org text not null,
  title text not null check (char_length(title) between 1 and 200),
  due_date date,
  status text not null default 'open' check (status in ('open','done')),
  offer_uid uuid,
  assignee text not null default '' check (char_length(assignee) <= 120),
  note text not null default '' check (char_length(note) <= 1000),
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  done_at timestamptz
);
create index if not exists tasks_org_idx on tasks(org, status, due_date);
alter table tasks enable row level security;
drop policy if exists tasks_select on tasks; drop policy if exists tasks_insert on tasks;
drop policy if exists tasks_update on tasks; drop policy if exists tasks_delete on tasks;
create policy tasks_select on tasks for select to authenticated using (org = lower(coalesce(public.my_org(), '')));
create policy tasks_insert on tasks for insert to authenticated
  with check (org = lower(coalesce(public.my_org(), '')) and public.has_feature('tasks') and created_by = auth.uid());
create policy tasks_update on tasks for update to authenticated
  using (org = lower(coalesce(public.my_org(), '')) and public.has_feature('tasks'))
  with check (org = lower(coalesce(public.my_org(), '')));
create policy tasks_delete on tasks for delete to authenticated
  using (org = lower(coalesce(public.my_org(), '')) and public.has_feature('tasks'));
revoke all on tasks from anon;
grant select, insert, update, delete on tasks to authenticated;

-- ---------- 3) Bibliothèque de questions d'entretien ----------
create table if not exists interview_questions (
  id uuid primary key default gen_random_uuid(),
  org text not null,
  category text not null default 'general' check (category in ('general','technique','comportemental','motivation','situation','culture')),
  question text not null check (char_length(question) between 3 and 500),
  position text not null default '' check (char_length(position) <= 120),
  origin text not null default 'manual' check (origin in ('manual','ai')),
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists interview_questions_org_idx on interview_questions(org, category);
alter table interview_questions enable row level security;
drop policy if exists iq_select on interview_questions; drop policy if exists iq_insert on interview_questions;
drop policy if exists iq_delete on interview_questions;
create policy iq_select on interview_questions for select to authenticated using (org = lower(coalesce(public.my_org(), '')));
create policy iq_insert on interview_questions for insert to authenticated
  with check (org = lower(coalesce(public.my_org(), '')) and public.has_feature('interviewLibrary') and created_by = auth.uid());
create policy iq_delete on interview_questions for delete to authenticated
  using (org = lower(coalesce(public.my_org(), '')) and public.has_feature('interviewLibrary'));
revoke all on interview_questions from anon;
grant select, insert, delete on interview_questions to authenticated;

-- ---------- 4) L'IA accepte la génération de questions (contrôle forfait + quota) ----------
create or replace function public.use_ai(p_feature text) returns int
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if public.is_founder() then return -1; end if;
  if p_feature is not null and p_feature not in ('aiSuggestions','aiAnalysis','aiChatbot','askCandidax','aiInterviewQuestions') then raise exception 'unknown_feature'; end if;
  if p_feature is not null then perform public.use_feature(p_feature, 1); end if;
  return public.use_feature('aiRequests', 1);
end $$;
