-- ============================================================
-- CANDIDAX — Script 24 : résumé quotidien des candidatures par e-mail (entreprises)
-- À exécuter après le script 23. Idempotent.
-- Aucune donnée de candidat dans l'e-mail : uniquement des totaux par offre.
-- ============================================================
create table if not exists org_notif_prefs (
  org text primary key,
  new_applications boolean not null default true,
  last_sent_at timestamptz,
  updated_at timestamptz not null default now()
);
alter table org_notif_prefs enable row level security;
revoke all on org_notif_prefs from anon, authenticated;

-- Lecture / modification : membres de l'organisation (lecture) ; propriétaire seul (écriture)
create or replace function public.get_notif_prefs() returns jsonb
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); r record;
begin
  if auth.uid() is null or o = '' then raise exception 'non_autorise'; end if;
  select * into r from org_notif_prefs where org = o;
  return jsonb_build_object('new_applications', coalesce(r.new_applications, true), 'last_sent_at', r.last_sent_at,
    'is_owner', exists (select 1 from profiles where id = auth.uid() and org_role = 'owner' and role = 'entreprise'));
end $$;

create or replace function public.set_notif_prefs(p_new_applications boolean) returns void
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), ''));
begin
  if auth.uid() is null or o = '' then raise exception 'non_autorise'; end if;
  if not exists (select 1 from profiles where id = auth.uid() and org_role = 'owner' and role = 'entreprise') then raise exception 'reserve_au_proprietaire'; end if;
  insert into org_notif_prefs(org, new_applications, updated_at) values (o, coalesce(p_new_applications, true), now())
  on conflict (org) do update set new_applications = excluded.new_applications, updated_at = now();
end $$;
revoke execute on function public.get_notif_prefs() from public, anon;
revoke execute on function public.set_notif_prefs(boolean) from public, anon;
grant execute on function public.get_notif_prefs() to authenticated;
grant execute on function public.set_notif_prefs(boolean) to authenticated;

-- Serveur (cron) : organisations à prévenir, avec destinataires et totaux par offre depuis le dernier envoi (max 7 jours)
create or replace function public.notif_digest_claim() returns jsonb
language plpgsql security definer set search_path = public as $$
declare out jsonb := '[]'::jsonb; r record; items jsonb; rec jsonb; total int;
begin
  for r in
    select lower(coalesce(p.org_id, p.email)) as org,
           coalesce(max(n.last_sent_at), now() - interval '1 day') as since,
           bool_and(coalesce(n.new_applications, true)) as on_
    from profiles p left join org_notif_prefs n on n.org = lower(coalesce(p.org_id, p.email))
    where p.role = 'entreprise'
    group by 1
  loop
    continue when not r.on_;
    r.since := greatest(r.since, now() - interval '7 days');
    select jsonb_agg(jsonb_build_object('title', t.title, 'count', t.c) order by t.c desc), coalesce(sum(t.c), 0)
      into items, total
    from (select o.title, count(*)::int as c
          from job_applications a join job_offers o on o.uid = a.offer_uid
          join profiles pp on pp.id = o.owner_id
          where lower(coalesce(pp.org_id, pp.email)) = r.org and a.created_at > r.since
          group by o.uid, o.title limit 20) t;
    continue when coalesce(total, 0) = 0;
    select coalesce(jsonb_agg(distinct p.email), '[]'::jsonb) into rec
    from profiles p join auth.users u on u.id = p.id
    where p.role = 'entreprise' and lower(coalesce(p.org_id, p.email)) = r.org
      and (u.banned_until is null or u.banned_until < now());
    continue when jsonb_array_length(rec) = 0;
    out := out || jsonb_build_array(jsonb_build_object('org', r.org, 'total', total, 'items', items, 'to', rec));
  end loop;
  return out;
end $$;

create or replace function public.notif_digest_done(p_org text) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into org_notif_prefs(org, last_sent_at) values (lower(p_org), now())
  on conflict (org) do update set last_sent_at = now();
end $$;
revoke all on function public.notif_digest_claim() from public, anon, authenticated;
revoke all on function public.notif_digest_done(text) from public, anon, authenticated;
grant execute on function public.notif_digest_claim() to service_role;
grant execute on function public.notif_digest_done(text) to service_role;
