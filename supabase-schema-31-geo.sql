-- =====================================================================
-- CANDIDAX — Script 31 : pays et villes pilotés par la base (gérés par le fondateur)
-- À exécuter APRÈS le script 30. Relançable sans danger.
-- L'inscription affiche d'abord le pays, puis uniquement les villes de ce pays. La base refuse
-- une ville qui n'appartient pas au pays choisi (même si l'interface est contournée).
-- Liste de départ : à compléter depuis Founder → Pays & villes.
-- =====================================================================
create table if not exists countries (
  code text primary key check (code ~ '^[A-Z]{2}$'),
  name text not null unique check (char_length(name) between 2 and 80),   -- nom enregistré dans les profils
  lang text not null default 'fr' check (lang in ('fr','en','zh','it','de','ja','ko','es','pt','ar')),
  active boolean not null default true,
  sort int not null default 100
);
create table if not exists cities (
  id bigserial primary key,
  country_code text not null references countries(code) on delete cascade on update cascade,
  name text not null check (char_length(name) between 1 and 80),
  active boolean not null default true
);
create unique index if not exists cities_uq on cities(country_code, lower(name));
alter table countries enable row level security; alter table cities enable row level security;
revoke all on countries, cities from anon, authenticated;
insert into countries(code,name,lang,sort) values ('GN','Guinée','fr',1) on conflict (code) do nothing;
insert into cities(country_code,name) values ('GN','Conakry'),('GN','Kankan'),('GN','Nzérékoré'),('GN','Kindia'),('GN','Labé'),('GN','Mamou'),('GN','Boké'),('GN','Faranah'),('GN','Siguiri'),('GN','Kamsar'),('GN','Coyah'),('GN','Dubréka'),('GN','Fria'),('GN','Télimélé') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('FR','France','fr',2) on conflict (code) do nothing;
insert into cities(country_code,name) values ('FR','Paris'),('FR','Lyon'),('FR','Marseille'),('FR','Toulouse'),('FR','Nice'),('FR','Nantes'),('FR','Strasbourg'),('FR','Montpellier'),('FR','Bordeaux'),('FR','Lille'),('FR','Rennes') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('DE','Allemagne','de',3) on conflict (code) do nothing;
insert into cities(country_code,name) values ('DE','Berlin'),('DE','Munich'),('DE','Hambourg'),('DE','Cologne'),('DE','Francfort'),('DE','Stuttgart'),('DE','Düsseldorf') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('CN','Chine','zh',4) on conflict (code) do nothing;
insert into cities(country_code,name) values ('CN','Pékin'),('CN','Shanghai'),('CN','Canton'),('CN','Shenzhen'),('CN','Chengdu'),('CN','Hangzhou'),('CN','Wuhan') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('AE','Dubaï','en',5) on conflict (code) do nothing;
insert into cities(country_code,name) values ('AE','Dubaï'),('AE','Abu Dhabi'),('AE','Sharjah') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('JP','Japon','ja',6) on conflict (code) do nothing;
insert into cities(country_code,name) values ('JP','Tokyo'),('JP','Osaka'),('JP','Kyoto'),('JP','Nagoya'),('JP','Yokohama'),('JP','Sapporo') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('GB','Royaume-Uni','en',7) on conflict (code) do nothing;
insert into cities(country_code,name) values ('GB','Londres'),('GB','Manchester'),('GB','Birmingham'),('GB','Édimbourg'),('GB','Glasgow'),('GB','Liverpool'),('GB','Bristol') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('US','Etats-Unis','en',8) on conflict (code) do nothing;
insert into cities(country_code,name) values ('US','New York'),('US','Los Angeles'),('US','Chicago'),('US','Houston'),('US','San Francisco'),('US','Washington'),('US','Miami'),('US','Boston') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('IT','Italie','it',9) on conflict (code) do nothing;
insert into cities(country_code,name) values ('IT','Rome'),('IT','Milan'),('IT','Naples'),('IT','Turin'),('IT','Florence'),('IT','Bologne') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('KR','Corée du Sud','ko',10) on conflict (code) do nothing;
insert into cities(country_code,name) values ('KR','Séoul'),('KR','Busan'),('KR','Incheon'),('KR','Daegu') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('SN','Sénégal','fr',11) on conflict (code) do nothing;
insert into cities(country_code,name) values ('SN','Dakar'),('SN','Thiès'),('SN','Saint-Louis'),('SN','Touba'),('SN','Kaolack'),('SN','Ziguinchor') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('ML','Mali','fr',12) on conflict (code) do nothing;
insert into cities(country_code,name) values ('ML','Bamako'),('ML','Sikasso'),('ML','Ségou'),('ML','Mopti'),('ML','Kayes') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('CI','Côte d''Ivoire','fr',13) on conflict (code) do nothing;
insert into cities(country_code,name) values ('CI','Abidjan'),('CI','Yamoussoukro'),('CI','Bouaké'),('CI','San-Pédro'),('CI','Daloa') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('SL','Sierra Leone','en',14) on conflict (code) do nothing;
insert into cities(country_code,name) values ('SL','Freetown'),('SL','Bo'),('SL','Kenema'),('SL','Makeni') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('LR','Libéria','en',15) on conflict (code) do nothing;
insert into cities(country_code,name) values ('LR','Monrovia'),('LR','Gbarnga'),('LR','Buchanan') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('MA','Maroc','fr',16) on conflict (code) do nothing;
insert into cities(country_code,name) values ('MA','Casablanca'),('MA','Rabat'),('MA','Marrakech'),('MA','Tanger'),('MA','Fès'),('MA','Agadir') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('ES','Espagne','es',17) on conflict (code) do nothing;
insert into cities(country_code,name) values ('ES','Madrid'),('ES','Barcelone'),('ES','Valence'),('ES','Séville') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('PT','Portugal','pt',18) on conflict (code) do nothing;
insert into cities(country_code,name) values ('PT','Lisbonne'),('PT','Porto'),('PT','Braga') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('BE','Belgique','fr',19) on conflict (code) do nothing;
insert into cities(country_code,name) values ('BE','Bruxelles'),('BE','Anvers'),('BE','Liège'),('BE','Gand') on conflict do nothing;
insert into countries(code,name,lang,sort) values ('CA','Canada','en',20) on conflict (code) do nothing;
insert into cities(country_code,name) values ('CA','Montréal'),('CA','Toronto'),('CA','Vancouver'),('CA','Ottawa'),('CA','Québec') on conflict do nothing;

-- Lecture publique (écran d'inscription, avant connexion)
create or replace function public.geo_countries() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('code', code, 'name', name, 'lang', lang) order by sort, name), '[]') from countries where active $$;
create or replace function public.geo_cities(p_country text) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(ci.name order by ci.name), '[]') from cities ci join countries co on co.code = ci.country_code
  where ci.active and co.active and (co.code = upper(p_country) or co.name = p_country) $$;
revoke execute on function public.geo_countries(), public.geo_cities(text) from public;
grant execute on function public.geo_countries(), public.geo_cities(text) to anon, authenticated;

-- Cohérence côté serveur : pays connu, ville appartenant au pays (vérifié seulement quand ces champs changent)
create or replace function public._geo_check() returns trigger language plpgsql security definer set search_path = public as $$
declare cc text;
begin
  if coalesce(new.country, '') = '' then
    if coalesce(new.city, '') <> '' and (tg_op = 'INSERT' or new.city is distinct from old.city) then raise exception 'geo_pays_requis : choisissez d''abord un pays'; end if;
    return new;
  end if;
  if tg_op = 'UPDATE' and new.country is not distinct from old.country and new.city is not distinct from old.city then return new; end if;
  select code into cc from countries where name = new.country and active;
  if cc is null then raise exception 'geo_pays_invalide : pays inconnu'; end if;
  if coalesce(new.city, '') <> '' and not exists (select 1 from cities where country_code = cc and active and lower(name) = lower(btrim(new.city))) then
    raise exception 'geo_ville_invalide : cette ville n''appartient pas au pays choisi';
  end if;
  return new;
end $$;
drop trigger if exists profiles_geo_check on profiles;
create trigger profiles_geo_check before insert or update of country, city on profiles for each row execute function public._geo_check();

-- Gestion par le fondateur
create or replace function public.founder_geo_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', c.code, 'name', c.name, 'lang', c.lang, 'active', c.active,
    'cities', coalesce((select jsonb_agg(jsonb_build_object('id', ci.id, 'name', ci.name, 'active', ci.active) order by ci.name) from cities ci where ci.country_code = c.code), '[]')) order by c.sort, c.name) from countries c), '[]');
end $$;
create or replace function public.founder_geo_country_save(p_code text, p_name text, p_lang text, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  insert into countries(code, name, lang, active, sort) values (upper(btrim(p_code)), btrim(p_name), coalesce(p_lang, 'fr'), coalesce(p_active, true), 500)
  on conflict (code) do update set name = excluded.name, lang = excluded.lang, active = excluded.active;
  perform public.log_event('geo.country', upper(p_code), jsonb_build_object('active', p_active));
end $$;
create or replace function public.founder_geo_city_save(p_country text, p_name text, p_active boolean, p_id bigint default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if p_id is null then insert into cities(country_code, name, active) values (upper(p_country), btrim(p_name), coalesce(p_active, true)) on conflict (country_code, lower(name)) do update set active = excluded.active;
  else update cities set name = btrim(p_name), active = coalesce(p_active, true) where id = p_id; end if;
  perform public.log_event('geo.city', p_name, jsonb_build_object('country', p_country, 'active', p_active));
end $$;
revoke execute on function public.founder_geo_list(), public.founder_geo_country_save(text, text, text, boolean), public.founder_geo_city_save(text, text, boolean, bigint) from public, anon;
grant execute on function public.founder_geo_list(), public.founder_geo_country_save(text, text, text, boolean), public.founder_geo_city_save(text, text, boolean, bigint) to authenticated;
