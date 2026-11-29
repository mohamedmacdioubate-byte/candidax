-- =========================================================================
-- CANDIDAX — Script 17 : AGENT ANALYSTE (rapport hebdomadaire de toute l'application)
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 16.
-- Peut être relancé sans danger.
-- =========================================================================

create table if not exists weekly_reports (
  id bigserial primary key,
  week_start date not null,
  created_at timestamptz not null default now(),
  summary text not null,
  data jsonb not null default '{}',
  unique (week_start)
);
alter table weekly_reports enable row level security;
revoke all on weekly_reports from anon, authenticated;

-- Chiffres de la semaine (7 derniers jours) comparés à la semaine précédente
create or replace function public._weekly_stats()
returns jsonb language plpgsql security definer set search_path = public as $$
declare w0 timestamptz := now() - interval '7 days'; w1 timestamptz := now() - interval '14 days'; res jsonb;
begin
  select jsonb_build_object(
    'generated_at', now(),
    'users', jsonb_build_object(
      'companies_total', (select count(*) from profiles where role = 'entreprise'),
      'candidates_total', (select count(*) from profiles where role = 'candidat'),
      'new_companies', jsonb_build_array((select count(*) from profiles where role = 'entreprise' and created_at >= w0),
                                         (select count(*) from profiles where role = 'entreprise' and created_at >= w1 and created_at < w0)),
      'new_candidates', jsonb_build_array((select count(*) from profiles where role = 'candidat' and created_at >= w0),
                                          (select count(*) from profiles where role = 'candidat' and created_at >= w1 and created_at < w0)),
      'pending_verifications', (select count(*) from profiles where verified_status = 'pending'),
      'inactive_companies_14d', (select count(*) from profiles p where p.role = 'entreprise' and p.created_at < now() - interval '14 days'
                                  and not exists (select 1 from job_offers o where o.owner_id = p.id))
    ),
    'offers', jsonb_build_object(
      'new', jsonb_build_array((select count(*) from job_offers where created_at >= w0), (select count(*) from job_offers where created_at >= w1 and created_at < w0)),
      'active', (select count(*) from job_offers where status = 'active'),
      'paused', (select count(*) from job_offers where status = 'paused'),
      'no_applicant_7d', (select count(*) from job_offers o where o.status = 'active' and o.created_at < w0
                           and not exists (select 1 from job_applications a where a.offer_uid = o.uid))
    ),
    'applications', jsonb_build_object(
      'new', jsonb_build_array((select count(*) from job_applications where created_at >= w0), (select count(*) from job_applications where created_at >= w1 and created_at < w0)),
      'total', (select count(*) from job_applications)
    ),
    'subscriptions', jsonb_build_object(
      'active_by_plan', coalesce((select jsonb_object_agg(plan, c) from (select plan, count(*) c from subscriptions where status = 'active' and expires_at > now() group by plan) x), '{}'),
      'trials', (select count(*) from subscriptions where status = 'trial' and expires_at > now()),
      'started_this_week', (select count(*) from subscriptions where started_at >= w0),
      'revoked_this_week', (select count(*) from subscriptions where status = 'revoked' and updated_at >= w0),
      'expiring_7d', (select count(*) from subscriptions where status in ('trial','active') and expires_at between now() and now() + interval '7 days'),
      'past_due', (select count(*) from subscriptions where stripe_status = 'past_due'),
      'auto_renew', (select count(*) from subscriptions where status = 'active' and source in ('stripe','paypal') and expires_at > now())
    ),
    'errors', jsonb_build_object(
      'new_this_week', (select count(*) from client_errors where first_seen >= w0),
      'open', (select count(*) from client_errors where status = 'open'),
      'auto_fixed_this_week', (select count(*) from client_errors where status = 'auto_fixed' and last_seen >= w0),
      'top', coalesce((select jsonb_agg(jsonb_build_object('message', left(message, 120), 'count', count, 'status', status))
                        from (select message, count, status from client_errors where last_seen >= w0 order by count desc limit 5) t), '[]')
    ),
    'moderation', jsonb_build_object(
      'open_flags', (select count(*) from moderation_flags where status = 'open'),
      'new_flags', (select count(*) from moderation_flags where created_at >= w0)
    )
  ) into res;
  return res;
end $$;
revoke execute on function public._weekly_stats() from public, anon, authenticated;

create or replace function public.weekly_stats()
returns jsonb language sql security definer set search_path = public as $$ select public._weekly_stats() $$;
revoke execute on function public.weekly_stats() from public, anon, authenticated;
grant execute on function public.weekly_stats() to service_role;

-- Enregistre le rapport et prévient les fondateurs (bannière dans l'application)
create or replace function public.weekly_store(p_summary text, p_data jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare ws date := date_trunc('week', now())::date; rid bigint;
begin
  insert into weekly_reports(week_start, summary, data) values (ws, left(coalesce(p_summary, ''), 8000), coalesce(p_data, '{}'))
  on conflict (week_start) do update set summary = excluded.summary, data = excluded.data, created_at = now()
  returning id into rid;
  insert into notifications(account_id, type, message, link, dedupe)
  select p.id, 'weekly', '📈 Votre rapport hebdomadaire CANDIDAX est prêt.', 'agents', 'weekly:' || ws
  from profiles p where p.is_founder
  on conflict do nothing;
  return rid;
end $$;
revoke execute on function public.weekly_store(text,jsonb) from public, anon, authenticated;
grant execute on function public.weekly_store(text,jsonb) to service_role;

create or replace function public.founder_weekly_stats()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return public._weekly_stats();
end $$;

create or replace function public.founder_list_reports()
returns table(id bigint, week_start date, created_at timestamptz, summary text, data jsonb)
language plpgsql security definer set search_path = public stable as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return query select r.id, r.week_start, r.created_at, r.summary, r.data from weekly_reports r order by r.week_start desc limit 12;
end $$;

revoke execute on function public.founder_weekly_stats(), public.founder_list_reports() from public, anon;
grant execute on function public.founder_weekly_stats(), public.founder_list_reports() to authenticated;
