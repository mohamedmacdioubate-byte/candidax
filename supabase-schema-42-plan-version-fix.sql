-- CANDIDAX — script 42 : corrige « duplicate key … plan_versions_plan_id_version_key »
-- Cause : deux modifications de forfait presque simultanées (cases cochées rapidement) calculaient le même numéro de version.
-- Correctif : verrou par forfait + numéro de version recalculé sous verrou. Relançable sans risque.
create or replace function public._plan_snapshot(pid text, why text) returns void
language plpgsql security definer set search_path = public as $$
declare v int;
begin
  perform pg_advisory_xact_lock(hashtext('plan_versions:' || coalesce(pid, '')));
  select coalesce(max(version), 0) + 1 into v from plan_versions where plan_id = pid;
  insert into plan_versions(plan_id, version, snapshot, changed_by, reason)
  values (pid, v, jsonb_build_object('plan', (select to_jsonb(p) from plans p where id = pid),
          'features', coalesce((select jsonb_object_agg(feature_key, jsonb_build_object('enabled', enabled, 'quota', quota)) from plan_features where plan_id = pid), '{}')),
          auth.uid(), left(coalesce(why, ''), 200))
  on conflict (plan_id, version) do nothing;
end $$;
revoke execute on function public._plan_snapshot(text,text) from public, anon, authenticated;
