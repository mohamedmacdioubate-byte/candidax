-- =====================================================================
-- CANDIDAX — Script 32 : conditions d'utilisation et politique de confidentialité versionnées
-- À exécuter APRÈS le script 31. Relançable sans danger.
-- Une version publiée est figée (jamais modifiée) ; une nouvelle version = nouvelle ligne. Chaque utilisateur doit
-- accepter la version en vigueur ; l'historique d'acceptation (qui, quelle version, quand) est conservé.
-- ⚠️ Les textes de départ sont des modèles génériques : faites-les relire par un juriste avant lancement.
-- =====================================================================
create table if not exists legal_documents (
  id bigserial primary key,
  kind text not null check (kind in ('terms','privacy')),
  version int not null check (version >= 1),
  title text not null check (char_length(title) between 3 and 150),
  body text not null check (char_length(body) between 20 and 100000),
  change_summary text check (change_summary is null or char_length(change_summary) <= 500),
  published boolean not null default false,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  unique (kind, version)
);
create table if not exists legal_acceptances (
  user_id uuid not null references auth.users(id) on delete cascade,
  doc_id bigint not null references legal_documents(id) on delete restrict,
  accepted_at timestamptz not null default now(),
  primary key (user_id, doc_id)
);
alter table legal_documents enable row level security; alter table legal_acceptances enable row level security;
revoke all on legal_documents, legal_acceptances from anon, authenticated;

-- une version publiée ne peut plus être modifiée ni supprimée
create or replace function public._legal_freeze() returns trigger language plpgsql as $$
begin
  if tg_op = 'DELETE' then
    if old.published then raise exception 'legal_figee : une version publiée ne peut pas être supprimée'; end if; return old;
  end if;
  if old.published and (new.body is distinct from old.body or new.title is distinct from old.title or new.version is distinct from old.version or new.kind is distinct from old.kind or new.published = false)
  then raise exception 'legal_figee : une version publiée ne peut pas être modifiée, créez une nouvelle version'; end if;
  return new;
end $$;
drop trigger if exists legal_documents_freeze on legal_documents;
create trigger legal_documents_freeze before update or delete on legal_documents for each row execute function public._legal_freeze();

-- modèles de départ (version 1), publiés pour que l'application fonctionne ; à remplacer par vos textes
insert into legal_documents(kind, version, title, body, change_summary, published, published_at) values
 ('terms', 1, 'Conditions d''utilisation',
  E'MODÈLE À FAIRE RELIRE PAR UN JURISTE.\n\n1. Objet : Candidax est une plateforme de recrutement mettant en relation entreprises et candidats.\n2. Comptes : vous êtes responsable de la confidentialité de vos identifiants et de l''exactitude des informations fournies.\n3. Abonnements et paiements : les forfaits, prix et moyens de paiement sont indiqués dans l''application ; l''abonnement est activé après confirmation du paiement.\n4. Usages interdits : fraude, contenus illicites, tentative d''accès non autorisé.\n5. Intelligence artificielle : les analyses automatiques sont une aide à la décision ; la décision finale appartient à l''entreprise.\n6. Responsabilité et résiliation : Candidax peut suspendre un compte en cas de manquement.\n7. Contact : voir la page Paramètres de l''application.',
  'Version initiale', true, now()),
 ('privacy', 1, 'Politique de confidentialité',
  E'MODÈLE À FAIRE RELIRE PAR UN JURISTE.\n\n1. Données collectées : identité, coordonnées, pays et ville, CV et candidatures, données d''utilisation, données de paiement déclarées.\n2. Finalités : fonctionnement du service, mise en relation, sécurité, facturation, amélioration du service.\n3. Intelligence artificielle : des fournisseurs d''IA peuvent traiter le texte des CV pour produire des analyses.\n4. Partage : les entreprises voient les candidatures qui leur sont adressées ; des prestataires techniques (hébergement, paiement, e-mail) traitent des données pour notre compte.\n5. Durée de conservation et suppression : vous pouvez exporter et supprimer vos données depuis Paramètres.\n6. Vos droits : accès, rectification, suppression, opposition, portabilité.\n7. Contact : voir la page Paramètres de l''application.',
  'Version initiale', true, now())
on conflict (kind, version) do nothing;

-- Lecture publique des textes en vigueur (page d'inscription)
create or replace function public.legal_current() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title, 'body', d.body, 'published_at', d.published_at, 'change_summary', d.change_summary) order by d.kind), '[]')
  from (select distinct on (kind) * from legal_documents where published order by kind, version desc) d $$;

-- Ce que l'utilisateur doit encore accepter
create or replace function public.legal_pending() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title, 'body', d.body, 'change_summary', d.change_summary) order by d.kind), '[]')
  from (select distinct on (kind) * from legal_documents where published order by kind, version desc) d
  where auth.uid() is not null and not exists (select 1 from legal_acceptances a where a.user_id = auth.uid() and a.doc_id = d.id) $$;

create or replace function public.legal_accept(p_doc_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare d legal_documents;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into d from legal_documents where id = p_doc_id and published;
  if not found then raise exception 'Document introuvable'; end if;
  if d.version < (select max(version) from legal_documents where kind = d.kind and published) then raise exception 'legal_obsolete : une version plus récente est en vigueur'; end if;
  insert into legal_acceptances(user_id, doc_id) values (auth.uid(), p_doc_id) on conflict do nothing;
  perform public.log_event('legal.accept', d.kind || ' v' || d.version);
end $$;

create or replace function public.my_legal_history() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('kind', d.kind, 'version', d.version, 'title', d.title, 'accepted_at', a.accepted_at) order by a.accepted_at desc), '[]')
  from legal_acceptances a join legal_documents d on d.id = a.doc_id where a.user_id = auth.uid() $$;

-- Fondateur
create or replace function public.founder_legal_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title, 'body', d.body, 'change_summary', d.change_summary,
    'published', d.published, 'published_at', d.published_at, 'created_at', d.created_at, 'accepted', (select count(*) from legal_acceptances a where a.doc_id = d.id)) order by d.kind, d.version desc) from legal_documents d), '[]');
end $$;

create or replace function public.founder_legal_save(p_kind text, p_title text, p_body text, p_summary text) returns bigint
language plpgsql security definer set search_path = public as $$
declare did bigint; v int;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if p_kind not in ('terms','privacy') then raise exception 'Type invalide'; end if;
  select id into did from legal_documents where kind = p_kind and not published;           -- un seul brouillon par type
  if did is not null then
    update legal_documents set title = p_title, body = p_body, change_summary = nullif(btrim(p_summary), '') where id = did;
  else
    select coalesce(max(version), 0) + 1 into v from legal_documents where kind = p_kind;
    insert into legal_documents(kind, version, title, body, change_summary) values (p_kind, v, p_title, p_body, nullif(btrim(p_summary), '')) returning id into did;
  end if;
  return did;
end $$;

-- Publier = nouvelle version en vigueur : tous les utilisateurs devront l'accepter
create or replace function public.founder_legal_publish(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare d legal_documents;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select * into d from legal_documents where id = p_id and not published for update;
  if not found then raise exception 'Brouillon introuvable'; end if;
  if coalesce(btrim(d.change_summary), '') = '' and d.version > 1 then raise exception 'Résumé des changements obligatoire (affiché aux utilisateurs)'; end if;
  update legal_documents set published = true, published_at = now() where id = p_id;
  perform public.log_event('legal.publish', d.kind || ' v' || d.version);
  perform public._notify_founders('legal_published', '📜 ' || d.title || ' v' || d.version || ' publiée : les utilisateurs doivent la ré-accepter.', 'legal', 'legalpub:' || p_id);
end $$;

create or replace function public.founder_legal_delete_draft(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  delete from legal_documents where id = p_id and not published;
end $$;

-- Tableau de suivi : acceptation de la version en vigueur
create or replace function public.founder_legal_dashboard() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare total int;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select count(*) into total from profiles;
  return jsonb_build_object('users', total, 'docs', coalesce((select jsonb_agg(jsonb_build_object('kind', d.kind, 'version', d.version, 'published_at', d.published_at,
      'accepted', (select count(*) from legal_acceptances a where a.doc_id = d.id), 'pending', total - (select count(*) from legal_acceptances a where a.doc_id = d.id)) order by d.kind)
    from (select distinct on (kind) * from legal_documents where published order by kind, version desc) d), '[]'),
    'recent', coalesce((select jsonb_agg(x) from (select jsonb_build_object('email', p.email, 'kind', d.kind, 'version', d.version, 'at', a.accepted_at) x from legal_acceptances a
        join legal_documents d on d.id = a.doc_id join profiles p on p.id = a.user_id order by a.accepted_at desc limit 30) r), '[]'));
end $$;

revoke execute on function public.legal_pending(), public.legal_accept(bigint), public.my_legal_history(), public.founder_legal_list(), public.founder_legal_save(text, text, text, text),
  public.founder_legal_publish(bigint), public.founder_legal_delete_draft(bigint), public.founder_legal_dashboard() from public, anon;
grant execute on function public.legal_pending(), public.legal_accept(bigint), public.my_legal_history(), public.founder_legal_list(), public.founder_legal_save(text, text, text, text),
  public.founder_legal_publish(bigint), public.founder_legal_delete_draft(bigint), public.founder_legal_dashboard() to authenticated;
revoke execute on function public.legal_current() from public; grant execute on function public.legal_current() to anon, authenticated;
