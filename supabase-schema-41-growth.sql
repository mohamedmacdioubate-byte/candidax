-- =====================================================================
-- CANDIDAX — Script 41 : croissance et revenus (relançable)
-- Badge « Propulsé par CANDIDAX », bilan avant expiration, radar fondateur, parrainage.
-- À exécuter AVANT de déployer. Aucune donnée existante n'est modifiée ni supprimée.
-- =====================================================================

-- 1) Fonctionnalité du catalogue : retrait du badge (contrôlée côté serveur, modifiable par le fondateur)
insert into features(key, module, label, description, kind, unit, period, sort, enforcement) values
  ('removeBranding','branding','Retirer le badge « Propulsé par CANDIDAX »','Masque le badge sur la page de candidature et la page de recrutement publiques (abonnement payant actif requis)','boolean','','none',330,'server')
on conflict (key) do nothing;

insert into plan_features(plan_id, feature_key, enabled, quota)
select p.id, 'removeBranding', (p.id in ('pro','premium')), null from plans p
on conflict (plan_id, feature_key) do nothing;

-- 2) Badge : renvoie seulement oui/non (true = afficher le badge)
create or replace function public.public_badge(p_offer uuid default null, p_slug text default null) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare o text; e record; s record;
begin
  if p_offer is not null then
    select lower(coalesce(p.org_id, p.email)) into o from job_offers jo join profiles p on p.id = jo.owner_id where jo.uid = p_offer;
  elsif p_slug is not null and p_slug ~ '^[a-z0-9]{10,16}$' then
    select c.org into o from org_careers c where c.slug = p_slug and c.enabled;
  end if;
  if o is null then return true; end if;
  select * into e from public._entitlement(o, 'removeBranding');
  if not coalesce(e.enabled, false) then return true; end if;
  if e.source = 'override' then return false; end if;               -- exception accordée par le fondateur (même pendant un essai)
  select plan, status, expires_at into s from subscriptions where org = o;
  if found and s.status = 'active' and s.expires_at > now() then return false; end if;   -- abonnement payant actif (jamais en essai)
  return true;
exception when others then return true;
end $$;

-- 3) Bilan avant expiration (7 derniers jours, sans renouvellement automatique actif)
create or replace function public.my_expiry_summary() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); s record; apps int; offs int; fl jsonb; auto boolean;
begin
  if auth.uid() is null or o = '' then return jsonb_build_object('applicable', false); end if;
  select * into s from subscriptions where org = o;
  if not found or s.status <> 'active' or s.expires_at <= now() or s.expires_at > now() + interval '7 days' then return jsonb_build_object('applicable', false); end if;
  auto := s.source in ('stripe','paypal') and not coalesce(s.cancel_at_period_end, false) and lower(coalesce(s.stripe_status, '')) in ('active','trialing');
  if auto then return jsonb_build_object('applicable', false, 'reason', 'auto_renew'); end if;
  select count(*)::int into apps from job_applications a join job_offers jo on jo.uid = a.offer_uid join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = o;
  select count(*)::int into offs from job_offers jo join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = o and jo.status = 'active';
  select coalesce(jsonb_agg(jsonb_build_object('key', f.key, 'label', f.label, 'kind', f.kind) order by f.sort), '[]') into fl
    from features f join plan_features pf on pf.feature_key = f.key and pf.plan_id = s.plan
   where f.active and (case when f.kind = 'quota' then coalesce(pf.quota, 0) <> 0 else pf.enabled end);
  return jsonb_build_object('applicable', true, 'plan', s.plan, 'expires_at', s.expires_at, 'days_left', greatest(0, ceil(extract(epoch from (s.expires_at - now())) / 86400))::int,
    'applications', apps, 'active_offers', offs, 'features', fl);
end $$;

-- 4) Parrainage ---------------------------------------------------------
create table if not exists public.org_referral_codes (org text primary key, code text not null unique, created_at timestamptz not null default now());
create table if not exists public.referrals (
  referred_org text primary key, referrer_org text not null, created_at timestamptz not null default now(),
  paid_at timestamptz, paid_method text, reward_status text not null default 'none' check (reward_status in ('none','granted')),
  granted_at timestamptz, granted_by uuid, grant_mode text, check (referred_org <> referrer_org));
alter table public.org_referral_codes enable row level security;
alter table public.referrals enable row level security;
revoke all on public.org_referral_codes, public.referrals from anon, authenticated;

create or replace function public._org_ever_paid(o text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from manual_payments where org = o and status = 'activated')
      or exists (select 1 from subscriptions s where s.org = o and (s.stripe_subscription is not null or s.paypal_subscription is not null or (s.status = 'active' and s.source <> 'manual')))
      or exists (select 1 from payments pa join profiles p on p.id = pa.account_id where lower(coalesce(p.org_id, p.email)) = o);
$$;

create or replace function public.my_referral() returns jsonb
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; o text; c text; items jsonb;
begin
  if auth.uid() is null then return null; end if;
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.role <> 'entreprise' or coalesce(me.is_founder, false) or coalesce(me.org_role, 'owner') <> 'owner' then return jsonb_build_object('applicable', false); end if;
  o := lower(coalesce(me.org_id, me.email));
  select code into c from org_referral_codes where org = o;
  if c is null then
    loop
      c := substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);
      begin insert into org_referral_codes(org, code) values (o, c) on conflict (org) do nothing; exit; exception when unique_violation then null; end;
    end loop;
    select code into c from org_referral_codes where org = o;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('label', left(public._careers_org_name(r.referred_org), 2) || '…',
      'status', case when r.reward_status = 'granted' then 'granted' when r.paid_at is not null then 'paid' else 'signed_up' end, 'at', r.created_at) order by r.created_at desc), '[]')
    into items from referrals r where r.referrer_org = o;
  return jsonb_build_object('applicable', true, 'code', c, 'items', items);
end $$;

create or replace function public.referral_attach(p_code text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; o text; r text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'reason', 'auth'); end if;
  if p_code is null or p_code !~ '^[a-f0-9]{10}$' then return jsonb_build_object('ok', false, 'reason', 'code'); end if;
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.role <> 'entreprise' or coalesce(me.is_founder, false) then return jsonb_build_object('ok', false, 'reason', 'role'); end if;
  if coalesce(me.org_role, 'owner') <> 'owner' then return jsonb_build_object('ok', false, 'reason', 'owner'); end if;
  if me.created_at < now() - interval '7 days' then return jsonb_build_object('ok', false, 'reason', 'not_new'); end if;
  o := lower(coalesce(me.org_id, me.email));
  select org into r from org_referral_codes where code = p_code;
  if r is null then return jsonb_build_object('ok', false, 'reason', 'code'); end if;
  if r = o then return jsonb_build_object('ok', false, 'reason', 'self'); end if;
  if exists (select 1 from referrals where referred_org = o) then return jsonb_build_object('ok', false, 'reason', 'already'); end if;
  if exists (select 1 from referrals where referred_org = r and referrer_org = o) then return jsonb_build_object('ok', false, 'reason', 'cross'); end if;
  if public._org_ever_paid(o) then return jsonb_build_object('ok', false, 'reason', 'paid'); end if;
  insert into referrals(referred_org, referrer_org) values (o, r);
  return jsonb_build_object('ok', true);
exception when others then return jsonb_build_object('ok', false, 'reason', 'error');
end $$;

-- Un vrai paiement (Stripe, PayPal, Orange Money confirmé) marque le filleul « a payé ». Ne bloque JAMAIS un paiement.
create or replace function public._referral_on_sub() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    if NEW.status = 'active' and NEW.expires_at > now() and exists (select 1 from referrals where referred_org = NEW.org and paid_at is null) then
      if (NEW.source in ('stripe','paypal') and lower(coalesce(NEW.stripe_status, '')) = 'active' and not coalesce(public.is_founder(), false))
         or (NEW.source = 'orange_money' and exists (select 1 from manual_payments m where m.org = NEW.org and m.status = 'activated' and m.confirmed_at > now() - interval '2 minutes')) then
        update referrals set paid_at = now(), paid_method = NEW.source where referred_org = NEW.org and paid_at is null;
      end if;
    end if;
  exception when others then null;
  end;
  return NEW;
end $$;
drop trigger if exists referral_on_sub on public.subscriptions;
create trigger referral_on_sub after insert or update on public.subscriptions for each row execute function public._referral_on_sub();

create or replace function public.founder_referrals() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('referred', r.referred_org, 'referred_name', public._careers_org_name(r.referred_org), 'referrer', r.referrer_org, 'referrer_name', public._careers_org_name(r.referrer_org),
      'created_at', r.created_at, 'paid_at', r.paid_at, 'paid_method', r.paid_method, 'reward', r.reward_status, 'granted_at', r.granted_at, 'grant_mode', r.grant_mode,
      'referrer_auto_renew', coalesce((select s.source in ('stripe','paypal') and s.status = 'active' and not coalesce(s.cancel_at_period_end, false) from subscriptions s where s.org = r.referrer_org), false)) order by r.created_at desc)
    from referrals r), '[]'::jsonb);
end $$;

create or replace function public.founder_referral_grant(p_referred text, p_credit_applied boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r referrals; s subscriptions; auto boolean; mode text; ne timestamptz;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select * into r from referrals where referred_org = lower(trim(coalesce(p_referred, ''))) for update;
  if not found then raise exception 'Parrainage introuvable'; end if;
  if r.reward_status = 'granted' then raise exception 'Récompense déjà accordée'; end if;
  if r.paid_at is null then raise exception 'Le filleul n''a pas encore effectué de vrai paiement'; end if;
  select * into s from subscriptions where org = r.referrer_org for update;
  if not found or s.status <> 'active' or s.expires_at <= now() then raise exception 'Le parrain n''a pas d''abonnement actif : réessayez quand il en aura un'; end if;
  auto := s.source in ('stripe','paypal') and not coalesce(s.cancel_at_period_end, false);
  if auto then
    if not coalesce(p_credit_applied, false) then raise exception 'Renouvellement automatique : appliquez 1 mois d''avoir dans Stripe/PayPal puis confirmez. La date n''est pas modifiée ici.'; end if;
    mode := 'external_credit';
  else
    ne := s.expires_at + interval '1 month';
    update subscriptions set expires_at = ne, updated_at = now() where org = r.referrer_org;
    mode := 'extended';
  end if;
  update referrals set reward_status = 'granted', granted_at = now(), granted_by = auth.uid(), grant_mode = mode where referred_org = r.referred_org;
  perform public._notify_org(r.referrer_org, 'referral_reward', '🎁 Un mois offert vous a été accordé grâce à votre parrainage. Merci !', 'abos', 'ref:' || r.referred_org);
  perform public.log_event('referral.grant', r.referred_org, jsonb_build_object('referrer', r.referrer_org, 'mode', mode));
  return jsonb_build_object('ok', true, 'mode', mode, 'expires_at', ne);
end $$;

-- 5) Radar fondateur ----------------------------------------------------
create or replace function public.founder_radar(p_inactive_days int default 14) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d int := greatest(1, least(coalesce(p_inactive_days, 14), 90)); since timestamptz; ok boolean; rows jsonb := '[]'; r record; f record; e record; u int; qa jsonb; seen timestamptz; inact boolean; s record;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select min(created_at) into since from usage_events;
  ok := since is not null and since <= now() - make_interval(days => d);
  for r in
    select lower(coalesce(p.org_id, p.email)) as org, min(p.created_at) as created from profiles p
     where p.role = 'entreprise' and not coalesce(p.is_founder, false) group by 1 order by 1 limit 500
  loop
    qa := '[]';
    for f in select * from features where active and kind = 'quota' loop
      select * into e from public._entitlement(r.org, f.key);
      u := case when f.period = 'month' then coalesce((select used from feature_usage where org = r.org and feature_key = f.key and period = date_trunc('month', now())::date), 0)
                when f.key = 'offersLimit' then (select count(*)::int from job_offers jo join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = r.org and jo.status = 'active')
                else 0 end;
      if coalesce(e.quota, 0) > 0 and u * 100 >= e.quota * 80 then
        qa := qa || jsonb_build_object('key', f.key, 'label', f.label, 'used', u, 'quota', e.quota, 'pct', round(u * 100.0 / e.quota)::int);
      end if;
    end loop;
    select greatest(
      (select max(u2.last_sign_in_at) from auth.users u2 join profiles p2 on p2.id = u2.id where lower(coalesce(p2.org_id, p2.email)) = r.org),
      (select max(ue.created_at) from usage_events ue where ue.org = r.org)) into seen;
    inact := ok and r.created <= now() - make_interval(days => d) and (seen is null or seen < now() - make_interval(days => d));
    select plan, status, expires_at into s from subscriptions where org = r.org;
    if jsonb_array_length(qa) > 0 or inact then
      rows := rows || jsonb_build_object('org', r.org, 'name', public._careers_org_name(r.org), 'plan', s.plan, 'status', s.status, 'quota_alerts', qa, 'last_seen', seen, 'inactive', inact);
    end if;
  end loop;
  return jsonb_build_object('tracking_since', since, 'inactive_available', ok, 'days', d, 'rows', rows);
end $$;

-- 6) Droits
revoke execute on function public.my_expiry_summary(), public.my_referral(), public.referral_attach(text), public.founder_referrals(),
  public.founder_referral_grant(text, boolean), public.founder_radar(int), public._org_ever_paid(text), public._referral_on_sub() from public, anon;
grant execute on function public.my_expiry_summary(), public.my_referral(), public.referral_attach(text), public.founder_referrals(),
  public.founder_referral_grant(text, boolean), public.founder_radar(int) to authenticated;
-- Fonctions internes : jamais appelables directement par un utilisateur connecté
revoke execute on function public._org_ever_paid(text), public._referral_on_sub() from authenticated;
revoke execute on function public.public_badge(uuid, text) from public;
grant execute on function public.public_badge(uuid, text) to anon, authenticated;
