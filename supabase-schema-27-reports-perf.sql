-- ============================================================
-- CANDIDAX — Script 27 : rapport de recrutement par offre + suivi des performances
-- À exécuter après le script 26. Idempotent.
-- ============================================================
insert into features(key, module, label, description, kind, unit, period, sort) values
  ('offerReport','analytics','Rapport de recrutement par offre','Rapport imprimable : entonnoir, délais, tests, meilleurs profils','boolean','','none',250)
on conflict (key) do nothing;
insert into plan_features(plan_id, feature_key, enabled, quota)
select p.id, 'offerReport', (p.id <> 'starter'), null from plans p
on conflict do nothing;

create table if not exists perf_samples (
  id bigserial primary key,
  at timestamptz not null default now(),
  check_id text not null,
  ok boolean not null,
  ms int not null check (ms >= 0)
);
create index if not exists perf_samples_idx on perf_samples(check_id, at desc);
alter table perf_samples enable row level security;
revoke all on perf_samples from anon, authenticated;

create or replace function public.perf_record(p_rows jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  if jsonb_typeof(p_rows) <> 'array' then return; end if;
  for r in select * from jsonb_array_elements(p_rows) limit 40 loop
    insert into perf_samples(check_id, ok, ms) values (left(r->>'id', 40), coalesce((r->>'ok')::boolean, false), least(greatest(coalesce((r->>'ms')::int, 0), 0), 600000));
  end loop;
  delete from perf_samples where at < now() - interval '30 days';
end $$;
revoke all on function public.perf_record(jsonb) from public, anon, authenticated;
grant execute on function public.perf_record(jsonb) to service_role;

create or replace function public.founder_perf(p_days int default 7) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(x order by x->>'id') from (
    select jsonb_build_object('id', check_id, 'samples', count(*), 'uptime', round(100.0 * avg(case when ok then 1 else 0 end), 1),
      'avg_ms', round(avg(ms))::int, 'p95_ms', (percentile_disc(0.95) within group (order by ms))::int, 'last_ms', (array_agg(ms order by at desc))[1]) x
    from perf_samples where at > now() - make_interval(days => least(greatest(p_days, 1), 30)) group by check_id) t), '[]'::jsonb);
end $$;
revoke execute on function public.founder_perf(int) from public, anon;
grant execute on function public.founder_perf(int) to authenticated;
