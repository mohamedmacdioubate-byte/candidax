-- =====================================================================
-- CANDIDAX — Script 35 : configuration des moyens de paiement (devises acceptées, pays disponibles)
-- À exécuter APRÈS le script 34. Relançable sans danger.
-- Les clés secrètes (Stripe, PayPal) restent dans les variables d'environnement Vercel : jamais dans la base ni dans le navigateur.
-- Ici : activation, devises acceptées et pays où chaque moyen est proposé (liste vide = tous les pays / toutes les devises).
-- =====================================================================
create or replace function public._pm_clean_list(p_in jsonb, p_kind text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare out jsonb := '[]'; x text; n int := 0;
begin
  if p_in is null or jsonb_typeof(p_in) <> 'array' then return '[]'; end if;
  for x in select btrim(jsonb_array_elements_text(p_in)) loop
    if x = '' then continue; end if;
    n := n + 1; if n > 60 then raise exception 'Liste trop longue'; end if;
    if p_kind = 'currency' then
      if x !~ '^[A-Za-z]{3}$' then raise exception 'Devise invalide : %', x; end if; x := upper(x);
    else
      if not exists (select 1 from countries where name = x) then raise exception 'Pays inconnu : % (ajoutez-le dans Pays & villes)', x; end if;
    end if;
    if not out ? x then out := out || to_jsonb(x); end if;
  end loop;
  return out;
end $$;
revoke execute on function public._pm_clean_list(jsonb, text) from public, anon, authenticated;

-- enregistrement général (remplace la version du script 30 : même signature, ajoute devises et pays pour tous les moyens)
create or replace function public.founder_payment_method_save(p_id text, p_enabled boolean, p_config jsonb default null) returns void
language plpgsql security definer set search_path = public as $$
declare c jsonb; rate numeric; cur jsonb; cty jsonb; old jsonb;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select config into old from payment_methods where id = p_id;
  if not found then raise exception 'Moyen de paiement inconnu'; end if;
  if p_config is null then p_config := old; end if;
  cty := public._pm_clean_list(coalesce(p_config -> 'countries', old -> 'countries', '[]'), 'country');
  if p_id = 'orange_money_manual' then
    c := p_config;
    rate := nullif(c ->> 'rate', '')::numeric;
    if char_length(coalesce(c ->> 'number', '')) > 30 or char_length(coalesce(c ->> 'beneficiary', '')) > 120
       or char_length(coalesce(c ->> 'instructions', '')) > 2000 or char_length(coalesce(c ->> 'delay', '')) > 60 then raise exception 'Champ trop long'; end if;
    if coalesce(c ->> 'number', '') !~ '^[0-9+ ().-]{0,30}$' then raise exception 'Numéro invalide'; end if;
    if rate is not null and (rate < 0 or rate > 100000000) then raise exception 'Taux invalide'; end if;
    if p_enabled and (coalesce(c ->> 'number', '') = '' or coalesce(c ->> 'beneficiary', '') = '' or coalesce(rate, 0) <= 0) then
      raise exception 'Pour activer Orange Money, renseignez le numéro, le bénéficiaire et le taux EUR → GNF';
    end if;
    c := jsonb_build_object('currency', 'GNF', 'rate', coalesce(rate, 0), 'delay', coalesce(c ->> 'delay', ''), 'number', coalesce(c ->> 'number', ''),
      'beneficiary', coalesce(c ->> 'beneficiary', ''), 'instructions', coalesce(c ->> 'instructions', ''), 'countries', cty);
  else
    cur := public._pm_clean_list(coalesce(p_config -> 'currencies', old -> 'currencies', '[]'), 'currency');
    c := jsonb_build_object('currencies', cur, 'countries', cty);
  end if;
  update payment_methods set enabled = p_enabled, config = c, updated_at = now() where id = p_id;
  perform public.log_event('payment_method.save', p_id, jsonb_build_object('enabled', p_enabled, 'countries', cty, 'currencies', c -> 'currencies'));
end $$;

-- Ce moyen est-il proposé à CET utilisateur pour CE forfait ? (pays du profil, devise du forfait)
create or replace function public.payment_method_allowed(p_id text, p_plan text default null) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare m payment_methods; ctry text; cur text;
begin
  select * into m from payment_methods where id = p_id;
  if not found or not m.enabled then return false; end if;
  if jsonb_array_length(coalesce(m.config -> 'countries', '[]')) > 0 then
    select country into ctry from profiles where id = auth.uid();
    if ctry is null or not (m.config -> 'countries') ? ctry then return false; end if;
  end if;
  if p_plan is not null and jsonb_array_length(coalesce(m.config -> 'currencies', '[]')) > 0 then
    select currency into cur from plans where id = p_plan;
    if cur is null or not (m.config -> 'currencies') ? upper(cur) then return false; end if;
  end if;
  return true;
end $$;

-- liste publique : ajoute « available » (propre à l'utilisateur connecté) sans exposer les listes de configuration
create or replace function public.payment_methods_public() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(id, (case
      when id = 'orange_money_manual' and enabled then jsonb_build_object('enabled', true, 'number', config ->> 'number', 'beneficiary', config ->> 'beneficiary',
        'instructions', config ->> 'instructions', 'currency', 'GNF', 'rate', (config ->> 'rate')::numeric, 'delay', config ->> 'delay')
      else jsonb_build_object('enabled', enabled) end) || jsonb_build_object('available', public.payment_method_allowed(id, null))), '{}'::jsonb) from payment_methods $$;

-- Orange Money manuel : refus aussi à la création de la demande si le pays de l'entreprise n'est pas autorisé
create or replace function public._mp_country_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare cty jsonb; c text;
begin
  select config -> 'countries' into cty from payment_methods where id = 'orange_money_manual';
  if jsonb_array_length(coalesce(cty, '[]')) > 0 then
    select country into c from profiles where id = new.requested_by;
    if c is null or not cty ? c then raise exception 'orange_money_indisponible_pays : ce moyen de paiement n''est pas proposé dans votre pays'; end if;
  end if;
  return new;
end $$;
drop trigger if exists manual_payments_country_guard on manual_payments;
create trigger manual_payments_country_guard before insert on manual_payments for each row execute function public._mp_country_guard();

-- État des intégrations (partie base) : dernière modification, activation, configuration complète ?
create or replace function public.founder_payment_status() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return jsonb_build_object('methods', (select jsonb_agg(jsonb_build_object('id', id, 'enabled', enabled, 'updated_at', updated_at, 'countries', coalesce(config -> 'countries', '[]'), 'currencies', coalesce(config -> 'currencies', '[]'),
      'complete', case when id = 'orange_money_manual' then coalesce(config ->> 'number', '') <> '' and coalesce(config ->> 'beneficiary', '') <> '' and coalesce((config ->> 'rate')::numeric, 0) > 0 else null end) order by id) from payment_methods),
    'orange_pending', (select count(*) from manual_payments where status in ('declared','under_review','incomplete','suspect')),
    'subscriptions_by_source', coalesce((select jsonb_object_agg(source, c) from (select source, count(*) c from subscriptions where status = 'active' group by source) x), '{}'));
end $$;

revoke execute on function public.founder_payment_status(), public.payment_method_allowed(text, text) from public, anon;
grant execute on function public.founder_payment_status(), public.payment_method_allowed(text, text) to authenticated;
grant execute on function public.payment_method_allowed(text, text) to service_role;
revoke execute on function public.payment_methods_public() from public; grant execute on function public.payment_methods_public() to anon, authenticated;
