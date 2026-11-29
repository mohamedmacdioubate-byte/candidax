-- =====================================================================
-- CANDIDAX — Script 36 : catalogue complet des fonctionnalités, piloté par le fondateur
-- À exécuter APRÈS le script 35. Relançable sans danger.
-- 1) Ajoute au catalogue les modules qui n'y figuraient pas (équipe, lien de candidature, résumé e-mail).
--    Par défaut ils sont OUVERTS à tous les forfaits existants : rien ne change tant que le fondateur ne décide pas autrement.
-- 2) Indique pour chaque fonctionnalité où la règle est appliquée : 'server' (la base/l'API refuse) ou 'ui' (interface seulement).
-- 3) Quota « membres d'équipe » vérifié par la base à la création d'une invitation ; résumé e-mail réservé aux forfaits qui l'incluent.
-- =====================================================================
alter table features add column if not exists enforcement text not null default 'ui';
alter table features drop constraint if exists features_enforcement_check;
alter table features add constraint features_enforcement_check check (enforcement in ('server','ui'));

insert into features(key, module, label, description, kind, unit, period, sort) values
  ('teamMembers','team','Membres d''équipe','Nombre de collaborateurs de l''entreprise (propriétaire inclus) ; -1 = illimité','quota','membres','none',300),
  ('applyLink','apply','Lien et QR de candidature','Lien public et QR code pour recevoir des candidatures à une offre','boolean','','none',310),
  ('emailDigest','notifications','Résumé e-mail quotidien','E-mail quotidien des nouvelles candidatures','boolean','','none',320)
on conflict (key) do nothing;

-- ouvert par défaut à tous les forfaits existants (comportement actuel conservé)
insert into plan_features(plan_id, feature_key, enabled, quota)
select p.id, f.key, true, case when f.kind = 'quota' then -1 else null end
from plans p cross join features f where f.key in ('teamMembers','applyLink','emailDigest')
on conflict (plan_id, feature_key) do nothing;

-- où chaque règle est réellement appliquée (vérifié dans le code : has_feature, use_feature, use_ai, création d'offre, invitation, /api/source pour le sourcing, quota de tests actifs)
update features set enforcement = 'server' where key in
  ('tasks','workflowRules','interviewLibrary','webhooks','skillTests','publicApi','activityLog','offersLimit',
   'aiSuggestions','aiAnalysis','aiChatbot','askCandidax','aiInterviewQuestions','aiRequests','teamMembers','emailDigest','talentPool','skillTestsActive');
update features set enforcement = 'ui' where key not in
  ('tasks','workflowRules','interviewLibrary','webhooks','skillTests','publicApi','activityLog','offersLimit',
   'aiSuggestions','aiAnalysis','aiChatbot','askCandidax','aiInterviewQuestions','aiRequests','teamMembers','emailDigest','talentPool','skillTestsActive');

-- invitation : quota de membres
create or replace function public.create_invite() returns text
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; c text; e record; n int;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.org_id is null then raise exception 'Non autorisé'; end if;
  if coalesce(me.org_role,'owner') <> 'owner' then raise exception 'Seul le propriétaire peut inviter'; end if;
  select * into e from public._entitlement(me.org_id, 'teamMembers');
  if found and e.source <> 'inactive' and e.source <> 'none' then
    if not e.enabled then raise exception 'feature_locked:teamMembers'; end if;
    if e.quota is not null and e.quota <> -1 then
      select (select count(*) from profiles where org_id = me.org_id) + (select count(*) from org_invites where org_id = me.org_id) into n;
      if n >= e.quota then raise exception 'quota_exceeded:teamMembers'; end if;
    end if;
  end if;
  c := upper(substr(replace(gen_random_uuid()::text,'-',''),1,12));
  insert into org_invites(org_id, code, created_by) values (me.org_id, c, me.id);
  insert into audit_logs(actor, actor_email, action, target) values (me.id, me.email, 'org.invite_created', me.org_id);
  return c;
end $$;

-- résumé e-mail : seulement pour les entreprises dont le forfait l'inclut
create or replace function public.notif_digest_claim() returns jsonb
language plpgsql security definer set search_path = public as $$
declare out jsonb := '[]'::jsonb; r record; items jsonb; rec jsonb; total int; en record;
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
    select * into en from public._entitlement(r.org, 'emailDigest');
    continue when not coalesce(en.enabled, false);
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
revoke all on function public.notif_digest_claim() from public, anon, authenticated;
grant execute on function public.notif_digest_claim() to service_role;
revoke execute on function public.create_invite() from public, anon; grant execute on function public.create_invite() to authenticated;

-- audit pour le fondateur : toutes les fonctionnalités, leur état par forfait, où elles sont appliquées
create or replace function public.founder_features_audit() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return jsonb_build_object(
    'features', (select jsonb_agg(jsonb_build_object('key', f.key, 'module', f.module, 'label', f.label, 'kind', f.kind, 'active', f.active, 'enforcement', f.enforcement,
        'plans', (select coalesce(jsonb_object_agg(pf.plan_id, case when f.kind = 'quota' then to_jsonb(pf.quota) else to_jsonb(pf.enabled) end), '{}') from plan_features pf where pf.feature_key = f.key),
        'overrides', (select count(*) from feature_overrides o where o.feature_key = f.key and not o.revoked)) order by f.module, f.sort) from features f),
    'summary', jsonb_build_object('total', (select count(*) from features), 'server', (select count(*) from features where enforcement = 'server'), 'ui', (select count(*) from features where enforcement = 'ui'),
      'inactive', (select count(*) from features where not active)));
end $$;
revoke execute on function public.founder_features_audit() from public, anon; grant execute on function public.founder_features_audit() to authenticated;
