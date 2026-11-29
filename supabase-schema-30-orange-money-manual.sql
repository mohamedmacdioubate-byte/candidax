-- =====================================================================
-- CANDIDAX — Script 30 : paiement manuel Orange Money (Guinée) + interrupteurs de moyens de paiement
-- À exécuter APRÈS le script 29. Relançable sans danger.
--
-- Principe : aucune API Orange Money. L'entreprise vous envoie l'argent depuis son téléphone, déclare
-- sa transaction (référence, montant, date, preuve facultative) ; VOUS vérifiez dans votre propre
-- application Orange Money que l'argent est bien arrivé, puis vous confirmez. Seule cette confirmation
-- (fonction founder_payment_action, réservée au fondateur MFA) active l'abonnement.
-- =====================================================================

-- ---------- 1) Moyens de paiement activables par le fondateur ----------
create table if not exists payment_methods (
  id text primary key check (id in ('orange_money_manual','orange_money_api','stripe','paypal')),
  enabled boolean not null default false,
  config jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table payment_methods enable row level security;
revoke all on payment_methods from anon, authenticated;
-- Stripe et PayPal restent activés (comportement actuel inchangé) ; Orange Money commence désactivé.
insert into payment_methods(id, enabled, config) values
  ('orange_money_manual', false, '{"currency":"GNF","rate":0,"delay":"24 h","number":"","beneficiary":"","instructions":""}'),
  ('orange_money_api', false, '{}'), ('stripe', true, '{}'), ('paypal', true, '{}')
on conflict (id) do nothing;

-- ---------- 2) Demandes de paiement manuel ----------
create table if not exists manual_payments (
  id uuid primary key default gen_random_uuid(),
  org text not null check (char_length(org) between 1 and 200),
  requested_by uuid references profiles(id) on delete set null,
  kind text not null default 'new' check (kind in ('new','renewal')),
  plan text not null references plans(id) on update cascade,
  period_days int not null check (period_days between 1 and 3660),
  amount_eur numeric not null check (amount_eur > 0),
  rate numeric not null check (rate > 0),                 -- taux EUR→GNF figé à la création : jamais modifié ensuite
  amount_expected_gnf bigint not null check (amount_expected_gnf > 0),
  status text not null default 'awaiting_payment' check (status in
    ('awaiting_payment','declared','under_review','confirmed','refused','incomplete','suspect','activated','expired','cancelled')),
  company_name text, account_ref text, sender_number text,
  reference text check (reference is null or char_length(reference) between 4 and 60),
  amount_declared_gnf bigint check (amount_declared_gnf is null or amount_declared_gnf > 0),
  paid_on date, proof_path text,
  info_request text,                                      -- message du fondateur (informations demandées)
  founder_note text,
  declared_at timestamptz, verified_at timestamptz, verified_by uuid,
  confirmed_at timestamptz, amount_received_gnf bigint,
  starts_at timestamptz, expires_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists manual_payments_org_idx on manual_payments(org, created_at desc);
create index if not exists manual_payments_status_idx on manual_payments(status, created_at desc);
-- Une même transaction ne peut jamais être confirmée deux fois (garde-fou de la base, indépendant du code)
create unique index if not exists manual_payments_ref_confirmed_uq on manual_payments(lower(reference)) where confirmed_at is not null;
alter table manual_payments enable row level security;
revoke all on manual_payments from anon, authenticated;

create table if not exists manual_payment_events (
  id bigserial primary key,
  payment_id uuid not null references manual_payments(id) on delete cascade,
  at timestamptz not null default now(),
  actor uuid, actor_role text not null default 'system',
  action text not null, from_status text, to_status text, note text
);
create index if not exists manual_payment_events_idx on manual_payment_events(payment_id, at);
alter table manual_payment_events enable row level security;
revoke all on manual_payment_events from anon, authenticated;

-- ---------- 3) Preuves de paiement : bucket privé ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('payment-proofs', 'payment-proofs', false, 5242880, array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update set public = false, file_size_limit = 5242880, allowed_mime_types = array['image/jpeg','image/png','image/webp','application/pdf'];

-- chemin imposé : <id de la demande>/<fichier> ; seule l'entreprise propriétaire dépose, seuls elle et le fondateur lisent
create or replace function public._proof_org_ok(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from manual_payments m
    where m.id::text = split_part(p_path, '/', 1) and m.org = lower(coalesce(public.my_org(), '')) and m.status in ('awaiting_payment','under_review','incomplete')) $$;
create or replace function public._proof_read_ok(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_founder() or exists (select 1 from manual_payments m
    where m.id::text = split_part(p_path, '/', 1) and m.org = lower(coalesce(public.my_org(), ''))) $$;
revoke execute on function public._proof_org_ok(text), public._proof_read_ok(text) from public, anon;
grant execute on function public._proof_org_ok(text), public._proof_read_ok(text) to authenticated;

drop policy if exists "preuves : dépôt par l'entreprise" on storage.objects;
create policy "preuves : dépôt par l'entreprise" on storage.objects for insert to authenticated
  with check (bucket_id = 'payment-proofs' and public._proof_org_ok(name));
drop policy if exists "preuves : lecture entreprise ou fondateur" on storage.objects;
create policy "preuves : lecture entreprise ou fondateur" on storage.objects for select to authenticated
  using (bucket_id = 'payment-proofs' and public._proof_read_ok(name));
-- aucune politique update/delete : une preuve déposée ne peut ni être remplacée ni supprimée par l'entreprise

-- ---------- 4) Notifications ----------
create or replace function public._notify_founders(p_type text, p_msg text, p_link text, p_dedupe text) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  insert into notifications(account_id, type, message, link, dedupe)
  select p.id, left(p_type, 40), left(p_msg, 400), p_link, p_dedupe from profiles p where p.is_founder on conflict do nothing;
  get diagnostics n = row_count; return n;
end $$;
revoke execute on function public._notify_founders(text, text, text, text) from public, anon, authenticated;

create or replace function public._mp_event(p_id uuid, p_action text, p_from text, p_to text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into manual_payment_events(payment_id, actor, actor_role, action, from_status, to_status, note)
  values (p_id, auth.uid(), case when auth.uid() is null then 'system' when public.is_founder() then 'founder' else 'entreprise' end, p_action, p_from, p_to, left(p_note, 500));
end $$;
revoke execute on function public._mp_event(uuid, text, text, text, text) from public, anon, authenticated;

-- ---------- 5) Paramètres (fondateur) ----------
create or replace function public.founder_payment_methods() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'enabled', enabled, 'config', config, 'updated_at', updated_at) order by id), '[]') from payment_methods);
end $$;

create or replace function public.founder_payment_method_save(p_id text, p_enabled boolean, p_config jsonb default null) returns void
language plpgsql security definer set search_path = public as $$
declare c jsonb; rate numeric;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if not exists (select 1 from payment_methods where id = p_id) then raise exception 'Moyen de paiement inconnu'; end if;
  if p_id = 'orange_money_manual' then
    c := coalesce(p_config, (select config from payment_methods where id = p_id));
    rate := nullif(c ->> 'rate', '')::numeric;
    if char_length(coalesce(c ->> 'number', '')) > 30 or char_length(coalesce(c ->> 'beneficiary', '')) > 120
       or char_length(coalesce(c ->> 'instructions', '')) > 2000 or char_length(coalesce(c ->> 'delay', '')) > 60 then raise exception 'Champ trop long'; end if;
    if coalesce(c ->> 'number', '') !~ '^[0-9+ ().-]{0,30}$' then raise exception 'Numéro invalide'; end if;
    if rate is not null and (rate < 0 or rate > 100000000) then raise exception 'Taux invalide'; end if;
    if p_enabled and (coalesce(c ->> 'number', '') = '' or coalesce(c ->> 'beneficiary', '') = '' or coalesce(rate, 0) <= 0) then
      raise exception 'Pour activer Orange Money, renseignez le numéro, le bénéficiaire et le taux EUR → GNF';
    end if;
    c := jsonb_build_object('currency', 'GNF', 'rate', coalesce(rate, 0), 'delay', coalesce(c ->> 'delay', ''),
      'number', coalesce(c ->> 'number', ''), 'beneficiary', coalesce(c ->> 'beneficiary', ''), 'instructions', coalesce(c ->> 'instructions', ''));
    update payment_methods set enabled = p_enabled, config = c, updated_at = now() where id = p_id;
  else
    update payment_methods set enabled = p_enabled, updated_at = now() where id = p_id;
  end if;
  perform public.log_event('payment_method.save', p_id, jsonb_build_object('enabled', p_enabled, 'rate', case when p_id = 'orange_money_manual' then (select config -> 'rate' from payment_methods where id = p_id) end));
end $$;

-- Lecture publique (entreprise connectée) : rien d'autre que ce qui est nécessaire, et RIEN si Orange Money est désactivé
create or replace function public.payment_methods_public() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(id, case
      when id = 'orange_money_manual' and enabled then jsonb_build_object('enabled', true, 'number', config ->> 'number', 'beneficiary', config ->> 'beneficiary',
        'instructions', config ->> 'instructions', 'currency', 'GNF', 'rate', (config ->> 'rate')::numeric, 'delay', config ->> 'delay')
      else jsonb_build_object('enabled', enabled) end), '{}'::jsonb) from payment_methods $$;

create or replace function public.payment_method_enabled(p_id text) returns boolean
language sql stable security definer set search_path = public as $$ select coalesce((select enabled from payment_methods where id = p_id), false) $$;

-- ---------- 6) Entreprise : demande, déclaration, historique ----------
create or replace function public.payment_request(p_plan text, p_kind text default 'new') returns jsonb
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); pl record; pm record; r numeric; gnf bigint; row manual_payments; n int;
begin
  if auth.uid() is null or o = '' or not exists (select 1 from profiles where id = auth.uid() and role = 'entreprise') then raise exception 'Compte entreprise requis'; end if;
  if p_kind not in ('new','renewal') then raise exception 'Type invalide'; end if;
  select * into pm from payment_methods where id = 'orange_money_manual';
  if not pm.enabled then raise exception 'orange_money_desactive'; end if;
  r := nullif(pm.config ->> 'rate', '')::numeric;
  if coalesce(r, 0) <= 0 then raise exception 'taux_non_configure'; end if;
  select * into pl from plans where id = p_plan and active and not quote_only and price is not null and price > 0 and currency = 'EUR';
  if not found then raise exception 'Forfait indisponible au paiement Orange Money'; end if;
  select count(*) into n from manual_payments where org = o and created_at > now() - interval '1 day';
  if n >= 10 then raise exception 'Trop de demandes aujourd''hui'; end if;
  -- une demande « en attente de paiement » déjà ouverte pour ce forfait est reprise telle quelle (même taux figé)
  select * into row from manual_payments where org = o and plan = p_plan and status = 'awaiting_payment' order by created_at desc limit 1;
  if found then return to_jsonb(row) - 'founder_note'; end if;
  update manual_payments set status = 'cancelled', updated_at = now() where org = o and status = 'awaiting_payment';
  gnf := ceil(pl.price * r);
  insert into manual_payments(org, requested_by, kind, plan, period_days, amount_eur, rate, amount_expected_gnf)
  values (o, auth.uid(), p_kind, p_plan, case pl.billing_interval when 'year' then 365 else 30 end, pl.price, r, gnf) returning * into row;
  perform public._mp_event(row.id, 'request', null, 'awaiting_payment', p_plan || ' ' || gnf || ' GNF (taux ' || r || ')');
  return to_jsonb(row) - 'founder_note';
end $$;

create or replace function public.payment_declare(p_id uuid, p_company text, p_account text, p_amount_gnf bigint, p_sender text,
  p_reference text, p_paid_on date, p_proof_path text default null) returns void
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), '')); m manual_payments; ref text := regexp_replace(trim(coalesce(p_reference, '')), '\s+', ' ', 'g');
begin
  select * into m from manual_payments where id = p_id and org = o for update;
  if not found then raise exception 'Demande introuvable'; end if;
  if m.status not in ('awaiting_payment','incomplete') and not (m.status = 'under_review' and m.info_request is not null) then raise exception 'Cette demande ne peut plus être modifiée'; end if;
  if ref !~ '^[A-Za-z0-9._ -]{4,60}$' then raise exception 'Référence de transaction invalide'; end if;
  if p_amount_gnf is null or p_amount_gnf <= 0 or p_amount_gnf > 1000000000000 then raise exception 'Montant invalide'; end if;
  if p_paid_on is null or p_paid_on > current_date + 1 or p_paid_on < current_date - 60 then raise exception 'Date de paiement invalide'; end if;
  if char_length(coalesce(p_company, '')) not between 1 and 200 or char_length(coalesce(p_account, '')) > 200 then raise exception 'Informations entreprise invalides'; end if;
  if coalesce(p_sender, '') !~ '^[0-9+ ().-]{0,30}$' then raise exception 'Numéro émetteur invalide'; end if;
  if p_proof_path is not null and (p_proof_path not like (p_id::text || '/%') or p_proof_path like '%..%' or char_length(p_proof_path) > 300) then raise exception 'Preuve invalide'; end if;
  if exists (select 1 from manual_payments x where lower(x.reference) = lower(ref) and x.id <> p_id and x.status not in ('refused','cancelled')) then
    raise exception 'reference_deja_utilisee';
  end if;
  update manual_payments set company_name = left(p_company, 200), account_ref = left(p_account, 200), amount_declared_gnf = p_amount_gnf,
    sender_number = nullif(p_sender, ''), reference = ref, paid_on = p_paid_on, proof_path = coalesce(p_proof_path, proof_path),
    status = 'declared', declared_at = now(), info_request = null, updated_at = now() where id = p_id;
  perform public._mp_event(p_id, 'declared', m.status, 'declared', ref);
  perform public._notify_org(o, 'payment_submitted', 'Paiement soumis : nous le vérifions (' || coalesce((select value from (select config ->> 'delay' as value from payment_methods where id = 'orange_money_manual') d), '') || ').', 'abos', 'mp:' || p_id || ':submitted:' || extract(epoch from now())::bigint);
  perform public._notify_founders('payment_submitted', '💳 Nouveau paiement Orange Money à vérifier : ' || left(p_company, 60) || ' (' || p_amount_gnf || ' GNF)', 'orangepay', 'mpf:' || p_id || ':' || extract(epoch from now())::bigint);
end $$;

create or replace function public.payment_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o text := lower(coalesce(public.my_org(), ''));
begin
  update manual_payments set status = 'cancelled', updated_at = now() where id = p_id and org = o and status = 'awaiting_payment';
  if not found then raise exception 'Annulation impossible'; end if;
  perform public._mp_event(p_id, 'cancelled', 'awaiting_payment', 'cancelled', null);
end $$;

create or replace function public.my_manual_payments() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'plan', plan, 'status', case when status = 'suspect' then 'under_review' else status end, 'amount_eur', amount_eur, 'rate', rate,
    'amount_expected_gnf', amount_expected_gnf, 'amount_declared_gnf', amount_declared_gnf, 'reference', reference, 'paid_on', paid_on,
    'has_proof', proof_path is not null, 'proof_path', proof_path, 'info_request', case when status = 'suspect' then null else info_request end,
    'declared_at', declared_at, 'confirmed_at', confirmed_at, 'amount_received_gnf', amount_received_gnf, 'starts_at', starts_at, 'expires_at', expires_at,
    'created_at', created_at, 'company_name', company_name) order by created_at desc), '[]')
  from (select * from manual_payments where org = lower(coalesce(public.my_org(), '')) order by created_at desc limit 100) x $$;

-- ---------- 7) Fondateur : liste, historique, totaux, actions ----------
create or replace function public.founder_payments_list(p_status text default null, p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'org', org, 'company_name', company_name, 'account_ref', account_ref, 'kind', kind, 'plan', plan,
      'status', status, 'amount_eur', amount_eur, 'rate', rate, 'amount_expected_gnf', amount_expected_gnf, 'amount_declared_gnf', amount_declared_gnf,
      'reference', reference, 'sender_number', sender_number, 'paid_on', paid_on, 'proof_path', proof_path, 'info_request', info_request, 'founder_note', founder_note,
      'declared_at', declared_at, 'confirmed_at', confirmed_at, 'amount_received_gnf', amount_received_gnf, 'starts_at', starts_at, 'expires_at', expires_at, 'created_at', created_at,
      'amount_mismatch', amount_declared_gnf is not null and amount_declared_gnf <> amount_expected_gnf,
      'dup_reference', reference is not null and exists (select 1 from manual_payments y where lower(y.reference) = lower(m.reference) and y.id <> m.id)) order by coalesce(declared_at, created_at) desc)
    from (select * from manual_payments where (p_status is null or status = p_status) order by coalesce(declared_at, created_at) desc limit least(greatest(coalesce(p_limit, 200), 1), 500)) m), '[]');
end $$;

create or replace function public.founder_payment_events(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', at, 'role', actor_role, 'action', action, 'from', from_status, 'to', to_status, 'note', note) order by at, id)
    from manual_payment_events where payment_id = p_id), '[]');
end $$;

create or replace function public.founder_payments_summary() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return jsonb_build_object(
    'by_status', coalesce((select jsonb_object_agg(status, c) from (select status, count(*) c from manual_payments group by status) x), '{}'),
    'pending', (select count(*) from manual_payments where status in ('declared','under_review','incomplete','suspect')),
    'confirmed_count', (select count(*) from manual_payments where confirmed_at is not null),
    'confirmed_gnf', coalesce((select sum(amount_received_gnf) from manual_payments where confirmed_at is not null), 0),
    'confirmed_eur', coalesce((select sum(amount_eur) from manual_payments where confirmed_at is not null), 0),
    'month_gnf', coalesce((select sum(amount_received_gnf) from manual_payments where confirmed_at >= date_trunc('month', now())), 0));
end $$;

create or replace function public.founder_payment_action(p_id uuid, p_action text, p_note text default null, p_received_gnf bigint default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare m manual_payments; s timestamptz; e timestamptz; cur record; note text := nullif(trim(coalesce(p_note, '')), ''); ns text; msg text;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if p_action not in ('review','confirm','refuse','request_info','incomplete','suspect') then raise exception 'Action inconnue'; end if;
  select * into m from manual_payments where id = p_id for update;
  if not found then raise exception 'Demande introuvable'; end if;
  if m.status in ('activated','expired','cancelled','confirmed') then raise exception 'Demande déjà clôturée (%).', m.status; end if;
  if m.status = 'awaiting_payment' then raise exception 'Aucun paiement déclaré par l''entreprise pour cette demande'; end if;
  if m.reference is null or m.declared_at is null then raise exception 'Paiement non déclaré'; end if;
  if p_action in ('refuse','request_info','incomplete','suspect') and (note is null or char_length(note) < 3) then raise exception 'Un motif est obligatoire'; end if;

  if p_action = 'confirm' then
    -- jamais d'activation sans réception réelle vérifiée par le fondateur : montant reçu saisi par lui, jamais repris de la déclaration
    if p_received_gnf is null or p_received_gnf <= 0 then raise exception 'Saisissez le montant réellement reçu (GNF)'; end if;
    if p_received_gnf < m.amount_expected_gnf then raise exception 'montant_insuffisant : reçu % GNF pour % GNF attendus. Utilisez « Paiement incomplet ».', p_received_gnf, m.amount_expected_gnf; end if;
    if exists (select 1 from manual_payments x where lower(x.reference) = lower(m.reference) and x.id <> m.id and x.confirmed_at is not null) then raise exception 'reference_deja_confirmee'; end if;
    select * into cur from subscriptions where org = m.org for update;
    if found and cur.status = 'active' and cur.expires_at > now() and cur.plan = m.plan then s := cur.expires_at; else s := now(); end if;  -- renouvellement : on prolonge, sans perdre de jours
    e := s + make_interval(days => m.period_days);
    update manual_payments set status = 'activated', confirmed_at = now(), verified_at = now(), verified_by = auth.uid(), amount_received_gnf = p_received_gnf,
      starts_at = s, expires_at = e, founder_note = coalesce(note, founder_note), info_request = null, updated_at = now() where id = p_id;
    insert into subscriptions(org, plan, status, started_at, expires_at, trial_days, source, updated_at)
    values (m.org, m.plan, 'active', s, e, null, 'orange_money', now())
    on conflict (org) do update set plan = excluded.plan, status = 'active', started_at = case when s > now() then subscriptions.started_at else excluded.started_at end,
      expires_at = excluded.expires_at, trial_days = null, source = 'orange_money', cancel_at_period_end = false, updated_at = now();
    perform public._mp_event(p_id, 'confirmed', m.status, 'activated', coalesce(note, '') || ' | reçu ' || p_received_gnf || ' GNF, abonnement ' || m.plan || ' jusqu''au ' || e::date);
    perform public._notify_org(m.org, 'payment_confirmed', '✅ Paiement confirmé. Votre abonnement ' || m.plan || ' est activé jusqu''au ' || to_char(e, 'DD/MM/YYYY') || '.', 'abos', 'mp:' || p_id || ':confirmed');
    perform public.log_event('payment.confirm', p_id::text, jsonb_build_object('org', m.org, 'plan', m.plan, 'gnf', p_received_gnf));
    return jsonb_build_object('status', 'activated', 'starts_at', s, 'expires_at', e);
  end if;

  ns := case p_action when 'review' then 'under_review' when 'refuse' then 'refused' when 'request_info' then 'under_review' when 'incomplete' then 'incomplete' else 'suspect' end;
  update manual_payments set status = ns, verified_by = auth.uid(), founder_note = coalesce(note, founder_note),
    info_request = case p_action when 'request_info' then note when 'review' then info_request else null end, updated_at = now() where id = p_id;
  perform public._mp_event(p_id, p_action, m.status, ns, note);
  msg := case p_action
    when 'review' then 'Votre paiement est en cours de vérification.'
    when 'refuse' then 'Votre paiement a été refusé : ' || note
    when 'request_info' then 'Informations supplémentaires demandées pour votre paiement : ' || note
    when 'incomplete' then 'Paiement incomplet : ' || note || ' Complétez-le puis mettez à jour votre déclaration.'
    else null end;                                              -- « suspect » : jamais notifié à l'entreprise
  if msg is not null then
    perform public._notify_org(m.org, case p_action when 'review' then 'payment_review' when 'refuse' then 'payment_refused' when 'request_info' then 'payment_info' else 'payment_incomplete' end,
      msg, 'abos', 'mp:' || p_id || ':' || p_action || ':' || extract(epoch from now())::bigint);
  end if;
  perform public.log_event('payment.' || p_action, p_id::text, jsonb_build_object('org', m.org));
  return jsonb_build_object('status', ns);
end $$;

-- ---------- 8) Agent : expirations et rappels (isolé, journalisé) ----------
create or replace function public._agent_manual_payments() returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; exp int := 0; stale int := 0; late int;
begin
  for r in select m.* from manual_payments m where m.status = 'activated' and m.expires_at < now()
      and not exists (select 1 from manual_payments x where x.org = m.org and x.status = 'activated' and x.expires_at > m.expires_at) loop
    update manual_payments set status = 'expired', updated_at = now() where id = r.id;
    perform public._mp_event(r.id, 'expired', 'activated', 'expired', null);
    perform public._notify_org(r.org, 'payment_expired', 'Votre abonnement a expiré. Renouvelez-le pour retrouver l''accès.', 'abos', 'mp:' || r.id || ':expired');
    exp := exp + 1;
  end loop;
  update manual_payments set status = 'cancelled', updated_at = now() where status = 'awaiting_payment' and created_at < now() - interval '14 days';
  get diagnostics stale = row_count;
  select count(*) into late from manual_payments where status in ('declared','under_review') and coalesce(declared_at, created_at) < now() - interval '48 hours';
  if late > 0 then perform public._notify_founders('payment_late', '⏳ ' || late || ' paiement(s) Orange Money attendent votre vérification depuis plus de 48 h.', 'orangepay', 'mplate:' || to_char(now() at time zone 'utc', 'YYYY-MM-DD')); end if;
  return jsonb_build_object('expired', exp, 'cancelled', stale, 'late', late);
end $$;
revoke execute on function public._agent_manual_payments() from public, anon, authenticated;

-- ---------- 9) Droits d'exécution ----------
revoke execute on function public.founder_payment_methods(), public.founder_payment_method_save(text, boolean, jsonb), public.payment_methods_public(), public.payment_method_enabled(text),
  public.payment_request(text, text), public.payment_declare(uuid, text, text, bigint, text, text, date, text), public.payment_cancel(uuid), public.my_manual_payments(),
  public.founder_payments_list(text, int), public.founder_payment_events(uuid), public.founder_payments_summary(), public.founder_payment_action(uuid, text, text, bigint) from public, anon;
grant execute on function public.founder_payment_methods(), public.founder_payment_method_save(text, boolean, jsonb), public.payment_methods_public(), public.payment_method_enabled(text),
  public.payment_request(text, text), public.payment_declare(uuid, text, text, bigint, text, text, date, text), public.payment_cancel(uuid), public.my_manual_payments(),
  public.founder_payments_list(text, int), public.founder_payment_events(uuid), public.founder_payments_summary(), public.founder_payment_action(uuid, text, text, bigint) to authenticated;
grant execute on function public.payment_method_enabled(text) to service_role;   -- lu par les routes Stripe / PayPal côté serveur

-- ---------- 10) Agent branché sur l'exécution quotidienne + tableau d'état ----------
create or replace function public.agents_daily_run()
returns jsonb language plpgsql security definer set search_path = public as $$
declare b jsonb := '{}'::jsonb; s jsonb := '{}'::jsonb; h jsonb := '{}'::jsonb; t timestamptz; late int := 0;
begin
  t := clock_timestamp();
  begin b := public._agent_billing(); perform public._agent_log('billing', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then b := jsonb_build_object('error', true); perform public._agent_log('billing', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin s := public._agent_scan(); perform public._agent_log('moderation', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then s := jsonb_build_object('error', true); perform public._agent_log('moderation', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin h := public._agent_ai_hub(); perform public._agent_log('ai_hub', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then h := jsonb_build_object('error', true); perform public._agent_log('ai_hub', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin perform public._agent_manual_payments(); perform public._agent_log('manual_payments', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then perform public._agent_log('manual_payments', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  t := clock_timestamp();
  begin
    delete from notifications where read and created_at < now() - interval '90 days';
    delete from client_errors where status in ('resolved','ignored','auto_fixed') and last_seen < now() - interval '60 days';
    perform public._agent_log('cleanup', true, (extract(milliseconds from clock_timestamp() - t))::int, '');
  exception when others then perform public._agent_log('cleanup', false, (extract(milliseconds from clock_timestamp() - t))::int, sqlerrm); end;
  -- Surveillance : alerte le fondateur si un agent a échoué à sa dernière exécution (une alerte par agent et par jour)
  begin
    insert into notifications(account_id, type, message, link, dedupe)
    select p.id, 'agent_status', left('❌ Agent « ' || r.agent || ' » en échec : ' || r.detail, 400), 'agents', 'agentfail:' || r.agent || ':' || to_char(now() at time zone 'utc', 'YYYY-MM-DD')
    from (select distinct on (agent) agent, ok, detail from agent_runs order by agent, at desc) r, profiles p
    where not r.ok and p.is_founder on conflict do nothing;
  exception when others then null; end;
  return jsonb_build_object('billing', b, 'moderation', s, 'ai_hub', h, 'at', now());
end $$;
revoke execute on function public.agents_daily_run() from public, anon, authenticated;
grant execute on function public.agents_daily_run() to service_role;

create or replace function public.founder_agent_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'agent', reg.agent, 'label', reg.label, 'expected_hours', reg.hours, 'schedule', reg.sched,
      'last_at', l.at, 'last_ok', l.ok, 'last_detail', l.detail, 'last_ms', l.ms,
      'last_ok_at', (select max(at) from agent_runs x where x.agent = reg.agent and x.ok),
      'runs', (select count(*) from agent_runs x where x.agent = reg.agent and x.at > now() - interval '7 days'),
      'fails', (select count(*) from agent_runs x where x.agent = reg.agent and not x.ok and x.at > now() - interval '7 days'))
      order by reg.ord)
    from (values
      (1, 'billing', 'Facturation', 26, 'chaque jour à 7 h UTC'),
      (2, 'moderation', 'Modération', 26, 'chaque jour à 7 h UTC'),
      (3, 'ai_hub', 'AI Hub (alertes)', 26, 'chaque jour à 7 h UTC'),
      (4, 'cleanup', 'Nettoyage', 26, 'chaque jour à 7 h UTC'),
      (5, 'webhooks', 'Webhooks (intégrations)', 26, 'chaque jour à 7 h UTC'),
      (6, 'digest', 'Résumé e-mail aux entreprises', 26, 'chaque jour à 7 h UTC'),
      (7, 'perf', 'Performances / Santé', 26, 'chaque jour à 7 h UTC'),
      (9, 'manual_payments', 'Paiements Orange Money (expirations)', 26, 'chaque jour à 7 h UTC'),
      (8, 'weekly', 'Analyste hebdomadaire', 192, 'chaque lundi à 7 h UTC')) reg(ord, agent, label, hours, sched)
    left join lateral (select * from agent_runs x where x.agent = reg.agent order by at desc limit 1) l on true), '[]'::jsonb);
end $$;
revoke execute on function public.founder_agent_status() from public, anon;
grant execute on function public.founder_agent_status() to authenticated;
