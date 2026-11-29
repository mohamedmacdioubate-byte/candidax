-- =========================================================================
-- CANDIDAX — Script 16 : PAYPAL AUTOMATIQUE + AGENTS (facturation, modération)
-- À exécuter dans Supabase > SQL Editor, APRÈS les scripts 1 à 15.
-- Peut être relancé sans danger.
-- =========================================================================

-- ---------- 1) PayPal : abonnement appliqué côté serveur ----------
alter table subscriptions add column if not exists paypal_subscription text;
create index if not exists subscriptions_paypal_idx on subscriptions(paypal_subscription);

create or replace function public.paypal_apply_subscription(
  p_org text, p_plan text, p_status text, p_expires timestamptz,
  p_paypal_sub text, p_paypal_status text, p_cancel boolean, p_trial_days int)
returns void language plpgsql security definer set search_path = public as $$
declare o text := lower(trim(coalesce(p_org, '')));
begin
  if o = '' or length(o) > 200 then raise exception 'Organisation invalide'; end if;
  if p_plan not in ('starter','pro','premium') then raise exception 'Forfait invalide'; end if;
  if p_status not in ('trial','active','revoked') then raise exception 'Statut invalide'; end if;
  insert into subscriptions(org, plan, status, started_at, expires_at, trial_days, updated_at,
                            paypal_subscription, stripe_status, cancel_at_period_end, source)
  values (o, p_plan, p_status, now(), p_expires, case when p_status = 'trial' then p_trial_days end, now(),
          p_paypal_sub, p_paypal_status, coalesce(p_cancel, false), 'paypal')
  on conflict (org) do update set plan = excluded.plan, status = excluded.status, expires_at = excluded.expires_at,
    trial_days = coalesce(excluded.trial_days, subscriptions.trial_days),
    paypal_subscription = excluded.paypal_subscription, stripe_status = excluded.stripe_status,
    cancel_at_period_end = excluded.cancel_at_period_end, source = 'paypal', updated_at = now();
  perform public.log_event('paypal.sync', o, jsonb_build_object('plan', p_plan, 'status', p_status, 'paypal', p_paypal_status));
end $$;
revoke execute on function public.paypal_apply_subscription(text,text,text,timestamptz,text,text,boolean,int) from public, anon, authenticated;
grant execute on function public.paypal_apply_subscription(text,text,text,timestamptz,text,text,boolean,int) to service_role;

create or replace function public.my_paypal_subscription()
returns text language sql security definer set search_path = public stable as $$
  select paypal_subscription from subscriptions where org = lower(coalesce(public.my_org(), '')) limit 1 $$;
revoke execute on function public.my_paypal_subscription() from public, anon;
grant execute on function public.my_paypal_subscription() to authenticated;

-- ---------- 2) Notifications in-app (utilisées par l'agent Facturation) ----------
alter table notifications add column if not exists dedupe text;
create unique index if not exists notifications_dedupe_idx on notifications(account_id, dedupe) where dedupe is not null;
revoke update, insert, delete on notifications from anon, authenticated;

create or replace function public.my_notifications()
returns table(id bigint, type text, message text, link text, read boolean, created_at timestamptz)
language sql security definer set search_path = public stable as $$
  select n.id, n.type, n.message, n.link, n.read, n.created_at from notifications n
  where n.account_id = auth.uid() and n.created_at > now() - interval '60 days'
  order by n.created_at desc limit 30 $$;

create or replace function public.mark_notification_read(p_id bigint)
returns void language sql security definer set search_path = public as $$
  update notifications set read = true where id = p_id and account_id = auth.uid() $$;

-- interne : notifie tous les comptes d'une organisation (jamais appelée par un navigateur)
create or replace function public._notify_org(p_org text, p_type text, p_msg text, p_link text, p_dedupe text)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  insert into notifications(account_id, type, message, link, dedupe)
  select p.id, left(p_type, 40), left(p_msg, 400), p_link, p_dedupe from profiles p
  where lower(coalesce(p.org_id, p.email)) = lower(p_org) and p.role = 'entreprise'
  on conflict do nothing;
  get diagnostics n = row_count; return n;
end $$;
revoke execute on function public._notify_org(text,text,text,text,text) from public, anon, authenticated;

-- ---------- 3) Agent Facturation ----------
create or replace function public._agent_billing()
returns jsonb language plpgsql security definer set search_path = public as $$
declare r record; d int; sent int := 0; msg text; k text;
begin
  for r in select * from subscriptions where status in ('trial','active') loop
    d := ceil(extract(epoch from (r.expires_at - now())) / 86400)::int;
    if r.stripe_status = 'past_due' then
      sent := sent + public._notify_org(r.org, 'payment_failed',
        'Votre dernier paiement a échoué. Mettez à jour votre moyen de paiement pour garder votre accès.', 'abos',
        'pastdue:' || r.org || ':' || current_date);
      continue;
    end if;
    -- renouvellement automatique actif : pas de rappel, sauf essai ou annulation programmée
    if r.source in ('stripe','paypal') and r.status = 'active' and not r.cancel_at_period_end then continue; end if;
    if d in (7,3,1) then
      msg := case when r.status = 'trial'
        then 'Votre essai gratuit se termine dans ' || d || ' jour' || case when d > 1 then 's' else '' end || '.'
        else 'Votre abonnement expire dans ' || d || ' jour' || case when d > 1 then 's' else '' end || '. Renouvelez-le pour ne pas perdre l''accès.' end;
      sent := sent + public._notify_org(r.org, 'expiry', msg, 'abos', 'expiry:' || r.org || ':' || r.expires_at::date || ':' || d);
    end if;
  end loop;
  return jsonb_build_object('notifications', sent);
end $$;
revoke execute on function public._agent_billing() from public, anon, authenticated;

create or replace function public.founder_billing_report()
returns jsonb language plpgsql security definer set search_path = public stable as $$
declare res jsonb;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select jsonb_build_object(
    'by_plan', coalesce((select jsonb_object_agg(plan, c) from (select plan, count(*) c from subscriptions where status = 'active' and expires_at > now() group by plan) x), '{}'),
    'trials', (select count(*) from subscriptions where status = 'trial' and expires_at > now()),
    'revoked_30d', (select count(*) from subscriptions where status = 'revoked' and updated_at > now() - interval '30 days'),
    'auto', (select count(*) from subscriptions where status = 'active' and source in ('stripe','paypal') and expires_at > now()),
    'past_due', coalesce((select jsonb_agg(jsonb_build_object('org', org, 'plan', plan, 'expires_at', expires_at)) from subscriptions where stripe_status = 'past_due'), '[]'),
    'expiring', coalesce((select jsonb_agg(jsonb_build_object('org', org, 'plan', plan, 'status', status, 'source', source, 'expires_at', expires_at, 'cancel', cancel_at_period_end) order by expires_at)
       from subscriptions where status in ('trial','active') and expires_at between now() and now() + interval '7 days'), '[]')
  ) into res;
  return res;
end $$;

create or replace function public.founder_notify_org(p_org text, p_msg text)
returns int language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if length(coalesce(trim(p_msg), '')) < 3 then raise exception 'Message vide'; end if;
  perform public.log_event('notify.org', lower(p_org));
  return public._notify_org(p_org, 'founder', p_msg, 'abos', 'f:' || md5(random()::text));
end $$;

-- ---------- 4) Agent Modération anti-arnaque (règles, sans coût IA) ----------
create table if not exists moderation_flags (
  id bigserial primary key,
  offer_uid uuid not null,
  company text,
  title text,
  score int not null,
  reasons text[] not null default '{}',
  status text not null default 'open' check (status in ('open','dismissed','paused')),
  created_at timestamptz not null default now()
);
create unique index if not exists moderation_flags_offer_idx on moderation_flags(offer_uid);
alter table moderation_flags enable row level security;
revoke all on moderation_flags from anon, authenticated;

create or replace function public._agent_scan()
returns jsonb language plpgsql security definer set search_path = public as $$
declare o record; txt text; sc int; why text[]; added int := 0;
begin
  for o in select uid, company, title, description from job_offers where status = 'active' loop
    txt := lower(coalesce(o.title,'') || ' ' || coalesce(o.description,'')); sc := 0; why := '{}';
    if txt ~ 'frais (de )?(dossier|inscription|formation|visa|traitement)|payer pour|paiement (préalable|avant)|caution|(envoyer|verser)[^.]{0,25}(argent|somme)' then sc := sc + 40; why := why || 'Demande de paiement au candidat'::text; end if;
    if txt ~ '(copie|photo|scan)[^.]{0,25}(passeport|carte d.identité|carte bancaire)|\mrib\M|numéro de carte|mot de passe' then sc := sc + 40; why := why || 'Demande de documents ou données sensibles'::text; end if;
    if txt ~ 'western union|moneygram|bitcoin|crypto|mandat cash' then sc := sc + 25; why := why || 'Moyen de paiement non traçable'::text; end if;
    if txt ~ 'revenus? garantis?|gagnez[^.]{0,20}\d[\d ]{2,}|sans (expérience|diplôme)[^.]{0,40}\d{3}' then sc := sc + 25; why := why || 'Promesse de gains irréaliste'::text; end if;
    if txt ~ 'whatsapp|telegram' then sc := sc + 15; why := why || 'Contact uniquement hors plateforme'::text; end if;
    if txt ~ 'places? limitées|répondre (immédiatement|avant ce soir)' then sc := sc + 10; why := why || 'Pression / urgence'::text; end if;
    if length(coalesce(o.description,'')) < 40 then sc := sc + 10; why := why || 'Description quasi vide'::text; end if;
    if sc >= 40 then
      insert into moderation_flags(offer_uid, company, title, score, reasons) values (o.uid, o.company, left(o.title,200), least(sc,100), why)
      on conflict (offer_uid) do nothing;
      if found then added := added + 1; end if;
    end if;
  end loop;
  return jsonb_build_object('flagged', added);
end $$;
revoke execute on function public._agent_scan() from public, anon, authenticated;

create or replace function public.founder_list_flags()
returns setof moderation_flags language plpgsql security definer set search_path = public stable as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return query select * from moderation_flags order by (status = 'open') desc, score desc, created_at desc limit 100;
end $$;

create or replace function public.founder_resolve_flag(p_id bigint, p_action text)
returns void language plpgsql security definer set search_path = public as $$
declare f moderation_flags%rowtype;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if p_action not in ('dismiss','pause') then raise exception 'Action invalide'; end if;
  select * into f from moderation_flags where id = p_id;
  if not found then return; end if;
  if p_action = 'pause' then
    update job_offers set status = 'paused', updated_at = now() where uid = f.offer_uid;
    update moderation_flags set status = 'paused' where id = p_id;
  else
    update moderation_flags set status = 'dismissed' where id = p_id;
  end if;
  perform public.log_event('moderation.' || p_action, f.offer_uid::text);
end $$;

-- ---------- 5) Exécution : quotidienne (cron Vercel) ou à la demande (fondateur) ----------
create or replace function public.agents_daily_run()
returns jsonb language plpgsql security definer set search_path = public as $$
declare b jsonb; s jsonb;
begin
  b := public._agent_billing(); s := public._agent_scan();
  delete from notifications where read and created_at < now() - interval '90 days';
  delete from client_errors where status in ('resolved','ignored','auto_fixed') and last_seen < now() - interval '60 days';
  return jsonb_build_object('billing', b, 'moderation', s, 'at', now());
end $$;
revoke execute on function public.agents_daily_run() from public, anon, authenticated;
grant execute on function public.agents_daily_run() to service_role;

create or replace function public.founder_run_agents()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  perform public.log_event('agents.run');
  return public.agents_daily_run();
end $$;

revoke execute on function public.my_notifications(), public.mark_notification_read(bigint), public.founder_billing_report(),
  public.founder_notify_org(text,text), public.founder_list_flags(), public.founder_resolve_flag(bigint,text),
  public.founder_run_agents() from public, anon;
grant execute on function public.my_notifications(), public.mark_notification_read(bigint), public.founder_billing_report(),
  public.founder_notify_org(text,text), public.founder_list_flags(), public.founder_resolve_flag(bigint,text),
  public.founder_run_agents() to authenticated;
