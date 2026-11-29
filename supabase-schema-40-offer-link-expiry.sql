-- =====================================================================
-- CANDIDAX — Script 40 : expiration choisie par l'entreprise pour le lien de chaque offre
-- À exécuter AVANT de déployer la nouvelle version de l'application (elle utilise la colonne link_expires_at). Relançable sans danger.
-- • NULL = le lien n'expire jamais. Sinon : après cette date/heure, plus aucune candidature n'est acceptée (refus par la base, pas seulement par l'écran).
-- • La page publique de l'offre et l'espace de recrutement (script 39) masquent les offres expirées.
-- =====================================================================
alter table job_offers add column if not exists link_expires_at timestamptz;

-- l'entreprise ne peut pas fixer une échéance absurde (plus de 5 ans) ; chaque changement est journalisé
create or replace function public._offer_link_expiry_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.link_expires_at is not null and new.link_expires_at > now() + interval '5 years' then
    raise exception 'Échéance trop lointaine (5 ans maximum)';
  end if;
  if tg_op = 'UPDATE' and new.link_expires_at is distinct from old.link_expires_at then
    insert into audit_logs(actor, actor_email, action, target)
    select new.owner_id, (select email from profiles where id = new.owner_id), 'offer.link_expiry', new.uid::text || ' → ' || coalesce(new.link_expires_at::text, 'jamais');
  end if;
  return new;
end $$;
drop trigger if exists job_offers_link_expiry on job_offers;
create trigger job_offers_link_expiry before insert or update on job_offers for each row execute function public._offer_link_expiry_guard();

-- dépôt de candidature : refusé si le lien a expiré
drop policy if exists "candidature : dépôt" on job_applications;
create policy "candidature : dépôt" on job_applications for insert to anon, authenticated
  with check (consent and (applicant_id is null or applicant_id = auth.uid())
    and exists (select 1 from job_offers o where o.uid = job_applications.offer_uid and o.status = 'active'
      and (o.deadline is null or o.deadline >= current_date) and (o.link_expires_at is null or o.link_expires_at > now())));

-- espace de recrutement public : seulement les offres dont le lien est valide
create or replace function public.careers_public(p_slug text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c org_careers; o text;
begin
  if p_slug is null or p_slug !~ '^[a-z0-9]{10,16}$' then return null; end if;
  select * into c from org_careers where slug = p_slug and enabled;
  if not found then return null; end if;
  o := c.org;
  return jsonb_build_object('company', public._careers_org_name(o), 'welcome', c.welcome,
    'offers', coalesce((select jsonb_agg(jsonb_build_object('uid', jo.uid, 'title', jo.title, 'country', jo.country, 'description', left(jo.description, 280), 'deadline', jo.deadline, 'expires_at', jo.link_expires_at) order by jo.created_at desc)
       from job_offers jo join profiles p on p.id = jo.owner_id
       where lower(coalesce(p.org_id, p.email)) = o and jo.status = 'active' and (jo.deadline is null or jo.deadline >= current_date)
         and (jo.link_expires_at is null or jo.link_expires_at > now())), '[]'::jsonb));
end $$;
revoke execute on function public.careers_public(text) from public; grant execute on function public.careers_public(text) to anon, authenticated;
