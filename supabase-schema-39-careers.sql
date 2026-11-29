-- =====================================================================
-- CANDIDAX — Script 39 : espace de recrutement public d'une entreprise (lien partageable)
-- À exécuter APRÈS le script 38. Relançable sans danger.
-- • Chaque entreprise a un lien public (/c/<code>) : page avec ses offres ouvertes + création de compte / connexion candidat.
-- • Le candidat choisit EXPLICITEMENT de « rejoindre » l'entreprise : seuls nom, e-mail, titre, compétences, ville et pays lui sont montrés, et il peut se retirer à tout moment.
-- • L'entreprise peut désactiver ou changer son lien quand elle veut.
-- =====================================================================
create table if not exists org_careers (
  org text primary key, slug text not null unique check (slug ~ '^[a-z0-9]{10,16}$'), enabled boolean not null default true,
  welcome text not null default '' check (char_length(welcome) <= 500), updated_at timestamptz not null default now());
create table if not exists org_candidate_links (
  org text not null, candidate_id uuid not null references auth.users(id) on delete cascade, joined_at timestamptz not null default now(), primary key (org, candidate_id));
alter table org_careers enable row level security; alter table org_candidate_links enable row level security;
revoke all on org_careers, org_candidate_links from anon, authenticated;

create or replace function public._careers_org_name(o text) returns text language sql stable security definer set search_path = public as $$
  select coalesce((select company from job_offers jo join profiles p on p.id = jo.owner_id where lower(coalesce(p.org_id, p.email)) = o order by jo.created_at desc limit 1),
                  (select name from profiles where lower(coalesce(org_id, email)) = o and role = 'entreprise' order by (org_role = 'owner') desc, created_at limit 1), 'Entreprise') $$;
revoke execute on function public._careers_org_name(text) from public, anon, authenticated;

create or replace function public._careers_new_slug() returns text language plpgsql volatile security definer set search_path = public as $$
declare s text;
begin loop
  s := substr(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 1, 12);
  s := translate(s, 'abcdef', 'ghjkmn');
  exit when not exists (select 1 from org_careers where slug = s);
end loop; return s; end $$;
revoke execute on function public._careers_new_slug() from public, anon, authenticated;

create or replace function public._careers_me() returns profiles language plpgsql stable security definer set search_path = public as $$
declare me profiles%rowtype;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.role <> 'entreprise' or coalesce(me.is_founder, false) then raise exception 'Réservé aux comptes entreprise'; end if;
  return me;
end $$;
revoke execute on function public._careers_me() from public, anon, authenticated;

-- Lien de l'entreprise (créé au premier appel)
create or replace function public.my_careers() returns jsonb language plpgsql security definer set search_path = public as $$
declare me profiles; o text; c org_careers;
begin
  me := public._careers_me(); o := lower(coalesce(me.org_id, me.email));
  insert into org_careers(org, slug) values (o, public._careers_new_slug()) on conflict (org) do nothing;
  select * into c from org_careers where org = o;
  return jsonb_build_object('slug', c.slug, 'enabled', c.enabled, 'welcome', c.welcome, 'company', public._careers_org_name(o), 'owner', coalesce(me.org_role, 'owner') = 'owner',
    'joined', (select count(*) from org_candidate_links where org = o));
end $$;
create or replace function public.careers_save(p_enabled boolean, p_welcome text, p_rotate boolean default false) returns void language plpgsql security definer set search_path = public as $$
declare me profiles; o text;
begin
  me := public._careers_me(); o := lower(coalesce(me.org_id, me.email));
  if coalesce(me.org_role, 'owner') <> 'owner' then raise exception 'Seul le propriétaire peut modifier ce lien'; end if;
  if char_length(coalesce(p_welcome, '')) > 500 then raise exception 'Message trop long (500 caractères maximum)'; end if;
  insert into org_careers(org, slug) values (o, public._careers_new_slug()) on conflict (org) do nothing;
  update org_careers set enabled = coalesce(p_enabled, enabled), welcome = btrim(coalesce(p_welcome, welcome)), updated_at = now(),
    slug = case when p_rotate then public._careers_new_slug() else slug end where org = o;
  insert into audit_logs(actor, actor_email, action, target) values (me.id, me.email, case when p_rotate then 'careers.rotate' else 'careers.save' end, o);
end $$;

-- Page publique (visiteur non connecté) : seulement si le lien est activé ; offres ouvertes uniquement
create or replace function public.careers_public(p_slug text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c org_careers; o text;
begin
  if p_slug is null or p_slug !~ '^[a-z0-9]{10,16}$' then return null; end if;
  select * into c from org_careers where slug = p_slug and enabled;
  if not found then return null; end if;
  o := c.org;
  return jsonb_build_object('company', public._careers_org_name(o), 'welcome', c.welcome,
    'offers', coalesce((select jsonb_agg(jsonb_build_object('uid', jo.uid, 'title', jo.title, 'country', jo.country, 'description', left(jo.description, 280), 'deadline', jo.deadline) order by jo.created_at desc)
       from job_offers jo join profiles p on p.id = jo.owner_id
       where lower(coalesce(p.org_id, p.email)) = o and jo.status = 'active' and (jo.deadline is null or jo.deadline >= current_date)), '[]'::jsonb));
end $$;

-- Le candidat rejoint explicitement
create or replace function public.careers_join(p_slug text) returns jsonb language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; c org_careers; n int; nm text;
begin
  select * into me from profiles where id = auth.uid();
  if me.id is null or me.role <> 'candidat' then raise exception 'Réservé aux comptes candidat'; end if;
  select * into c from org_careers where slug = p_slug and enabled;
  if not found then raise exception 'Lien indisponible'; end if;
  select count(*) into n from org_candidate_links where candidate_id = me.id;
  if n >= 50 then raise exception 'Limite atteinte'; end if;
  insert into org_candidate_links(org, candidate_id) values (c.org, me.id) on conflict do nothing;
  if found then
    nm := public._careers_org_name(c.org);
    insert into notifications(account_id, type, message, link, dedupe)
      select p.id, 'info', 'Un candidat a rejoint votre espace de recrutement.', null, 'careers:' || me.id || ':' || to_char(now(), 'YYYYMMDD')
      from profiles p where lower(coalesce(p.org_id, p.email)) = c.org and p.role = 'entreprise' and coalesce(p.org_role, 'owner') = 'owner' on conflict do nothing;
  end if;
  return jsonb_build_object('company', public._careers_org_name(c.org));
end $$;
create or replace function public.careers_leave(p_company_org text) returns void language sql security definer set search_path = public as $$
  delete from org_candidate_links where candidate_id = auth.uid() and org = lower(p_company_org) $$;
create or replace function public.my_joined_companies() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('org', l.org, 'company', public._careers_org_name(l.org), 'joined_at', l.joined_at) order by l.joined_at desc), '[]'::jsonb)
  from org_candidate_links l where l.candidate_id = auth.uid() $$;

-- Candidats qui ont rejoint (infos choisies par eux : nom, e-mail, titre, compétences, ville, pays)
create or replace function public.my_careers_candidates() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me profiles; o text;
begin
  me := public._careers_me(); o := lower(coalesce(me.org_id, me.email));
  return coalesce((select jsonb_agg(jsonb_build_object('name', p.name, 'email', p.email, 'headline', p.headline, 'skills', p.skills, 'city', p.city, 'country', p.country, 'joined_at', l.joined_at) order by l.joined_at desc)
    from org_candidate_links l join profiles p on p.id = l.candidate_id where l.org = o), '[]'::jsonb);
end $$;

revoke execute on function public.my_careers(), public.careers_save(boolean,text,boolean), public.careers_join(text), public.careers_leave(text), public.my_joined_companies(), public.my_careers_candidates() from public, anon;
grant execute on function public.my_careers(), public.careers_save(boolean,text,boolean), public.careers_join(text), public.careers_leave(text), public.my_joined_companies(), public.my_careers_candidates() to authenticated;
revoke execute on function public.careers_public(text) from public; grant execute on function public.careers_public(text) to anon, authenticated;
