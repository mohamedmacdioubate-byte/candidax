-- =====================================================================
-- CANDIDAX — Script 38 : rappels de renouvellement, identité de facturation, reçus des paiements Orange Money
-- À exécuter APRÈS le script 37. Relançable sans danger.
-- Honnêteté : les « reçus » sont des justificatifs de paiement, PAS des factures légales. Le format légal (TVA, mentions, numérotation)
-- dépend de votre pays et doit être validé par un comptable. Les factures Stripe sont dans le portail Stripe (bouton « Gérer l'abonnement »).
-- =====================================================================
create table if not exists billing_reminders (
  org text not null, kind text not null check (kind in ('trial_ending','expiring','expired')), expires_at timestamptz not null,
  sent_at timestamptz not null default now(), primary key (org, kind, expires_at));
alter table billing_reminders enable row level security;
revoke all on billing_reminders from anon, authenticated;

-- Entreprises à prévenir : une seule fois par échéance. Les abonnements à renouvellement automatique (Stripe/PayPal actifs) ne reçoivent pas de rappel d'échéance.
create or replace function public.billing_reminders_claim() returns jsonb
language plpgsql security definer set search_path = public as $$
declare out jsonb := '[]'::jsonb; r record; rec jsonb;
begin
  for r in
    select s.org, s.plan, s.status, s.expires_at, s.source, s.cancel_at_period_end,
      case when s.status = 'trial' and s.expires_at between now() and now() + interval '3 days' then 'trial_ending'
           when s.status = 'active' and s.expires_at between now() and now() + interval '3 days'
                and (s.source not in ('stripe','paypal') or s.cancel_at_period_end) then 'expiring'
           when s.status in ('trial','active') and s.expires_at < now() and s.expires_at > now() - interval '7 days' then 'expired'
      end as kind
    from subscriptions s
  loop
    continue when r.kind is null;
    continue when exists (select 1 from billing_reminders b where b.org = r.org and b.kind = r.kind and b.expires_at = r.expires_at);
    select coalesce(jsonb_agg(distinct p.email), '[]'::jsonb) into rec
    from profiles p join auth.users u on u.id = p.id
    where p.role = 'entreprise' and lower(coalesce(p.org_id, p.email)) = r.org and coalesce(p.org_role, 'owner') = 'owner'
      and (u.banned_until is null or u.banned_until < now());
    continue when jsonb_array_length(rec) = 0;
    out := out || jsonb_build_array(jsonb_build_object('org', r.org, 'kind', r.kind, 'plan', r.plan, 'expires_at', r.expires_at, 'to', rec));
  end loop;
  return out;
end $$;
create or replace function public.billing_reminder_done(p_org text, p_kind text, p_expires timestamptz) returns void
language sql security definer set search_path = public as $$
  insert into billing_reminders(org, kind, expires_at) values (lower(p_org), p_kind, p_expires) on conflict do nothing $$;
revoke all on function public.billing_reminders_claim(), public.billing_reminder_done(text, text, timestamptz) from public, anon, authenticated;
grant execute on function public.billing_reminders_claim(), public.billing_reminder_done(text, text, timestamptz) to service_role;

-- Identité de facturation (émetteur) : texte libre, validé, modifiable par le fondateur uniquement
create or replace function public.founder_billing_identity_get() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select value::jsonb from platform_settings where key = 'billing_identity'), '{}'::jsonb);
end $$;
create or replace function public.founder_billing_identity_save(p_name text, p_address text, p_tax_id text, p_email text, p_footer text) returns void
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if char_length(coalesce(p_name,'')) > 120 or char_length(coalesce(p_address,'')) > 300 or char_length(coalesce(p_tax_id,'')) > 60
     or char_length(coalesce(p_email,'')) > 120 or char_length(coalesce(p_footer,'')) > 400 then raise exception 'Champ trop long'; end if;
  v := jsonb_build_object('name', btrim(coalesce(p_name,'')), 'address', btrim(coalesce(p_address,'')), 'tax_id', btrim(coalesce(p_tax_id,'')), 'email', btrim(coalesce(p_email,'')), 'footer', btrim(coalesce(p_footer,'')));
  insert into platform_settings(key, value, updated_at) values ('billing_identity', v::text, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.log_event('billing_identity.save', 'platform', v);
end $$;

-- Reçus de l'entreprise (paiements Orange Money confirmés par le fondateur)
create or replace function public.my_receipts() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), ''));
begin
  if auth.uid() is null or o = '' then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'number', 'REC-' || to_char(m.confirmed_at, 'YYYYMM') || '-' || upper(left(replace(m.id::text, '-', ''), 8)),
      'plan', m.plan, 'amount_eur', m.amount_eur, 'amount_received_gnf', m.amount_received_gnf, 'confirmed_at', m.confirmed_at, 'starts_at', m.starts_at, 'expires_at', m.expires_at) order by m.confirmed_at desc)
    from manual_payments m where m.org = o and m.status in ('confirmed','activated') and m.confirmed_at is not null), '[]'::jsonb);
end $$;
create or replace function public.receipt_data(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); m manual_payments; iss jsonb;
begin
  select * into m from manual_payments where id = p_id and org = o and status in ('confirmed','activated') and confirmed_at is not null;
  if not found then raise exception 'Reçu introuvable'; end if;
  select coalesce(value::jsonb, '{}') into iss from platform_settings where key = 'billing_identity';
  return jsonb_build_object('number', 'REC-' || to_char(m.confirmed_at, 'YYYYMM') || '-' || upper(left(replace(m.id::text, '-', ''), 8)),
    'plan', (select name from plans where id = m.plan), 'amount_eur', m.amount_eur, 'amount_received_gnf', m.amount_received_gnf, 'rate', m.rate,
    'confirmed_at', m.confirmed_at, 'starts_at', m.starts_at, 'expires_at', m.expires_at, 'company', m.company_name, 'reference', m.reference,
    'issuer', coalesce(iss, '{}'::jsonb));
end $$;
revoke execute on function public.founder_billing_identity_get(), public.founder_billing_identity_save(text,text,text,text,text), public.my_receipts(), public.receipt_data(uuid) from public, anon;
grant execute on function public.founder_billing_identity_get(), public.founder_billing_identity_save(text,text,text,text,text), public.my_receipts(), public.receipt_data(uuid) to authenticated;
