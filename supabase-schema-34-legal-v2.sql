-- =====================================================================
-- CANDIDAX — Script 34 : conditions v2 (documents par type de compte, clauses, restauration, refus,
-- preuves d'acceptation, CONDITIONS GUARDIAN = analyse avant publication, tableau de bord par type de compte)
-- À exécuter APRÈS le script 33. Relançable sans danger.
-- Rien n'est jamais publié automatiquement : seul le fondateur publie (confirmation explicite si problème critique).
-- Le Guardian est un contrôle automatique par règles, il NE GARANTIT PAS la conformité juridique.
-- =====================================================================
alter table legal_documents drop constraint if exists legal_documents_kind_check;
alter table legal_documents add constraint legal_documents_kind_check check (kind in ('terms','privacy','terms_company','terms_candidate'));
alter table legal_documents add column if not exists clauses jsonb not null default '[]'::jsonb;
alter table legal_documents add column if not exists restored_from bigint;
alter table legal_acceptances add column if not exists account_type text;
alter table legal_acceptances add column if not exists status text not null default 'accepted' check (status in ('accepted','refused'));
alter table legal_acceptances add column if not exists doc_ref text;           -- référence exacte : type, version, empreinte du texte accepté
alter table legal_acceptances add column if not exists refused_at timestamptz;

create or replace function public._legal_norm(t text) returns text language sql immutable as $$
  select translate(lower(coalesce(t, '')), 'àâäéèêëîïôöùûüçœ', 'aaaeeeeiioouuucc') $$;

-- clauses d'un document (anciens documents sans clauses : découpage par paragraphes)
create or replace function public._legal_clauses(d legal_documents) returns jsonb language plpgsql immutable as $$
declare r jsonb := '[]'; p text; i int := 0;
begin
  if jsonb_typeof(d.clauses) = 'array' and jsonb_array_length(d.clauses) > 0 then return d.clauses; end if;
  for p in select btrim(x) from regexp_split_to_table(d.body, E'\n\\s*\n') x where btrim(x) <> '' loop
    i := i + 1; r := r || jsonb_build_array(jsonb_build_object('title', 'Paragraphe ' || i, 'text', p));
  end loop;
  return r;
end $$;
create or replace function public._legal_compose(c jsonb) returns text language sql immutable as $$
  select coalesce(string_agg((ord::text || '. ' || (e ->> 'title') || E'\n' || (e ->> 'text')), E'\n\n' order by ord), '')
  from jsonb_array_elements(c) with ordinality t(e, ord) $$;
create or replace function public._legal_applies(p_kind text, p_role text) returns boolean language sql immutable as $$
  select case p_kind when 'terms_company' then p_role = 'entreprise' when 'terms_candidate' then p_role = 'candidat' else p_role in ('entreprise','candidat') end $$;
create or replace function public._legal_hash(d legal_documents) returns text language sql immutable as $$
  select encode(sha256(convert_to(d.kind || '|' || d.version || '|' || d.title || '|' || d.body, 'UTF8')), 'hex') $$;
revoke execute on function public._legal_clauses(legal_documents), public._legal_compose(jsonb), public._legal_hash(legal_documents) from public, anon, authenticated;

-- gel : les clauses aussi sont figées une fois publiées
create or replace function public._legal_freeze() returns trigger language plpgsql as $$
begin
  if tg_op = 'DELETE' then
    if old.published then raise exception 'legal_figee : une version publiée ne peut pas être supprimée'; end if; return old;
  end if;
  if old.published and (new.body is distinct from old.body or new.title is distinct from old.title or new.version is distinct from old.version
     or new.kind is distinct from old.kind or new.clauses is distinct from old.clauses or new.published = false)
  then raise exception 'legal_figee : une version publiée ne peut pas être modifiée, créez une nouvelle version'; end if;
  return new;
end $$;

-- ---------- lecture / acceptation ----------
create or replace function public.legal_current() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title, 'body', d.body, 'published_at', d.published_at, 'change_summary', d.change_summary) order by d.kind), '[]')
  from (select distinct on (kind) * from legal_documents where published order by kind, version desc) d $$;

create or replace function public.legal_pending() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title, 'body', d.body, 'published_at', d.published_at, 'change_summary', d.change_summary) order by d.kind), '[]')
  from (select distinct on (kind) * from legal_documents where published order by kind, version desc) d
  where auth.uid() is not null
    and public._legal_applies(d.kind, (select role from profiles where id = auth.uid()))
    and not coalesce((select p.is_founder from profiles p where p.id = auth.uid()), false)
    and not exists (select 1 from legal_acceptances a where a.user_id = auth.uid() and a.doc_id = d.id and a.status = 'accepted') $$;

create or replace function public.legal_accept(p_doc_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare d legal_documents; r text;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into d from legal_documents where id = p_doc_id and published;
  if not found then raise exception 'Document introuvable'; end if;
  select role into r from profiles where id = auth.uid();
  if not public._legal_applies(d.kind, r) then raise exception 'Ce document ne s''applique pas à votre type de compte'; end if;
  if d.version < (select max(version) from legal_documents where kind = d.kind and published) then raise exception 'legal_obsolete : une version plus récente est en vigueur'; end if;
  insert into legal_acceptances(user_id, doc_id, account_type, status, doc_ref) values (auth.uid(), p_doc_id, r, 'accepted', d.kind || ' v' || d.version || ' #' || left(public._legal_hash(d), 16))
  on conflict (user_id, doc_id) do update set status = 'accepted', accepted_at = now(), account_type = excluded.account_type, doc_ref = excluded.doc_ref, refused_at = null;
  perform public.log_event('legal.accept', d.kind || ' v' || d.version);
end $$;

-- Refus : enregistré (jamais une acceptation), le compte reste bloqué sur les fonctions protégées
create or replace function public.legal_refuse(p_doc_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare d legal_documents; r text;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into d from legal_documents where id = p_doc_id and published;
  if not found then raise exception 'Document introuvable'; end if;
  select role into r from profiles where id = auth.uid();
  if not public._legal_applies(d.kind, r) then raise exception 'Ce document ne s''applique pas à votre type de compte'; end if;
  insert into legal_acceptances(user_id, doc_id, account_type, status, doc_ref, refused_at, accepted_at)
  values (auth.uid(), p_doc_id, r, 'refused', d.kind || ' v' || d.version || ' #' || left(public._legal_hash(d), 16), now(), now())
  on conflict (user_id, doc_id) do update set status = 'refused', refused_at = now() where legal_acceptances.status <> 'accepted';
  perform public.log_event('legal.refuse', d.kind || ' v' || d.version);
end $$;

create or replace function public.my_legal_history() returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('kind', d.kind, 'version', d.version, 'title', d.title, 'accepted_at', a.accepted_at, 'status', a.status, 'doc_ref', a.doc_ref) order by a.accepted_at desc), '[]')
  from legal_acceptances a join legal_documents d on d.id = a.doc_id where a.user_id = auth.uid() $$;

-- ---------- fondateur : rédaction ----------
create or replace function public.founder_legal_list() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title, 'body', d.body, 'clauses', public._legal_clauses(d),
    'change_summary', d.change_summary, 'published', d.published, 'published_at', d.published_at, 'created_at', d.created_at, 'restored_from', d.restored_from,
    'accepted', (select count(*) from legal_acceptances a where a.doc_id = d.id and a.status = 'accepted')) order by d.kind, d.version desc) from legal_documents d), '[]');
end $$;

drop function if exists public.founder_legal_save(text, text, text, text);
create or replace function public.founder_legal_save(p_kind text, p_title text, p_clauses jsonb, p_summary text, p_body text default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare did bigint; v int; c jsonb := '[]'; e jsonb; v_body text; n int := 0;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  if p_kind not in ('terms','privacy','terms_company','terms_candidate') then raise exception 'Type invalide'; end if;
  if p_clauses is not null and jsonb_typeof(p_clauses) = 'array' then
    for e in select * from jsonb_array_elements(p_clauses) loop
      n := n + 1; if n > 80 then raise exception 'Trop de clauses (80 maximum)'; end if;
      if char_length(btrim(coalesce(e ->> 'title', ''))) not between 1 and 150 or char_length(btrim(coalesce(e ->> 'text', ''))) not between 1 and 8000 then raise exception 'Clause % invalide (titre 1-150, texte 1-8000 caractères)', n; end if;
      c := c || jsonb_build_array(jsonb_build_object('title', btrim(e ->> 'title'), 'text', btrim(e ->> 'text')));
    end loop;
  end if;
  v_body := case when jsonb_array_length(c) > 0 then public._legal_compose(c) else p_body end;
  if char_length(coalesce(v_body, '')) < 20 then raise exception 'Le document est vide'; end if;
  select id into did from legal_documents where kind = p_kind and not published;
  if did is not null then
    update legal_documents set title = p_title, body = v_body, clauses = c, change_summary = nullif(btrim(p_summary), '') where id = did;
  else
    select coalesce(max(version), 0) + 1 into v from legal_documents where kind = p_kind;
    insert into legal_documents(kind, version, title, body, clauses, change_summary) values (p_kind, v, p_title, v_body, c, nullif(btrim(p_summary), '')) returning id into did;
  end if;
  return did;
end $$;

-- Restaurer une ancienne version = la recopier dans le brouillon (jamais de republication automatique)
create or replace function public.founder_legal_restore(p_id bigint) returns bigint language plpgsql security definer set search_path = public as $$
declare o legal_documents; did bigint; v int;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select * into o from legal_documents where id = p_id; if not found then raise exception 'Version introuvable'; end if;
  select id into did from legal_documents where kind = o.kind and not published;
  if did is not null then
    update legal_documents set title = o.title, body = o.body, clauses = public._legal_clauses(o), change_summary = 'Restauration de la version ' || o.version, restored_from = o.id where id = did;
  else
    select max(version) + 1 into v from legal_documents where kind = o.kind;
    insert into legal_documents(kind, version, title, body, clauses, change_summary, restored_from) values (o.kind, v, o.title, o.body, public._legal_clauses(o), 'Restauration de la version ' || o.version, o.id) returning id into did;
  end if;
  perform public.log_event('legal.restore', o.kind || ' v' || o.version);
  return did;
end $$;

-- ---------- CONDITIONS GUARDIAN : analyse avant publication ----------
create table if not exists legal_guardian_reports (
  id bigserial primary key,
  doc_id bigint not null references legal_documents(id) on delete cascade,
  kind text not null, version int not null,
  doc_hash text not null,                         -- le rapport concerne exactement ce texte
  created_at timestamptz not null default now(), created_by uuid,
  critical int not null default 0, high int not null default 0, medium int not null default 0, low int not null default 0,
  report jsonb not null
);
create index if not exists legal_guardian_reports_idx on legal_guardian_reports(doc_id, created_at desc);
alter table legal_guardian_reports enable row level security; revoke all on legal_guardian_reports from anon, authenticated;

create or replace function public._gf(sev text, title text, expl text, clause text, fix text, human boolean default false) returns jsonb
language sql immutable as $$ select jsonb_build_object('severity', sev, 'title', title, 'explanation', expl, 'clause', clause, 'fix', fix, 'human_review', human) $$;

create or replace function public.founder_legal_analyze(p_id bigint) returns jsonb language plpgsql security definer set search_path = public as $$
declare d legal_documents; pv legal_documents; t text; f jsonb := '[]'; cl jsonb; e jsonb; ct text; tp record; m text[]; found_terms text; nc int := 0;
  added jsonb := '[]'; removed jsonb := '[]'; modified jsonb := '[]'; important jsonb := '[]'; pc jsonb; ps text; sens text := 'responsab|rembours|donnees|\mia\M|intelligence|resili|suspen|paiement|conserv|droit';
  rep jsonb; cr int; hi int; me int; lo int; rid bigint; human jsonb; ai boolean; pay text;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select * into d from legal_documents where id = p_id; if not found then raise exception 'Document introuvable'; end if;
  t := public._legal_norm(d.body); cl := public._legal_clauses(d);

  -- 1) clauses manquantes (par type de document)
  for tp in select * from (values
    ('terms','Fonctionnement de Candidax','moyen','plateforme|service|fonctionnement','Décrivez ce que fait Candidax et comment le service fonctionne.'),
    ('terms','Responsabilités de Candidax','eleve','responsabilites? de (la plateforme|candidax)|candidax (est|n.est pas|ne peut) ?(pas )?responsable|candidax s.engage','Ajoutez une clause précisant ce dont Candidax répond (disponibilité, sécurité, traitement des données).'),
    ('terms','Responsabilités des entreprises','eleve','responsabilites? des entreprises|entreprises? (est|sont) responsables?|l.entreprise (est|reste) responsable','Précisez que l''entreprise reste responsable de ses décisions de recrutement et du respect de la loi.'),
    ('terms','Responsabilités des candidats','eleve','responsabilites? des candidats|candidats? (est|sont) responsables?|le candidat (est|reste) responsable','Précisez l''exactitude des informations fournies par le candidat.'),
    ('terms','Utilisation de l''intelligence artificielle','critique','intelligence artificielle|\mia\M','Expliquez où et comment l''IA est utilisée (analyse et classement des CV).'),
    ('terms','Erreurs possibles de l''IA','critique','erreurs? (de l.ia|de l.intelligence artificielle|algorithmiques?)|(l.ia|l.intelligence artificielle|elle|ils?) (peut|peuvent) (se tromper|commettre|comporter)|peut commettre des erreurs|peuvent comporter des erreurs','Indiquez clairement que l''IA peut se tromper.'),
    ('terms','Limites des résultats de l''IA','eleve','ne (constitue|constituent) pas une garantie|limites? des resultats|aide a la decision|doivent etre verifie','Précisez que les résultats de l''IA ne garantissent pas l''exactitude et doivent être vérifiés par des personnes compétentes.'),
    ('terms','Erreurs humaines de l''équipe Candidax','eleve','erreurs? humaines?|notre equipe (peut|peuvent)|equipe de candidax .*erreur|candidax et son equipe peuvent','Indiquez que Candidax et son équipe peuvent aussi commettre des erreurs et comment les signaler.'),
    ('terms','Paiements et abonnements','eleve','paiement|abonnement|tarif','Décrivez les forfaits, moyens de paiement et l''activation après confirmation.'),
    ('terms','Résiliation','eleve','resili','Décrivez comment et quand l''abonnement ou le compte peut être résilié.'),
    ('terms','Remboursements','eleve','rembours','Décrivez les cas de remboursement (ou l''absence de remboursement) de façon claire.'),
    ('terms','Suspension et fermeture de compte','eleve','suspen|fermeture|desactivation','Décrivez les motifs, la procédure et les recours en cas de suspension.'),
    ('terms','Contact et réclamations','moyen','contact|reclamation','Donnez un moyen de contact et une procédure de réclamation.'),
    ('privacy','Protection des données personnelles','critique','donnees personnelles|donnees a caractere personnel','Décrivez les données collectées et leurs finalités.'),
    ('privacy','Traitement des CV','eleve','\mcv\M|curriculum','Expliquez comment les CV sont traités.'),
    ('privacy','Conservation des données','eleve','conserv|duree de','Indiquez les durées de conservation par type de donnée.'),
    ('privacy','Droits des personnes','critique','droit d.acces|rectification|suppression|portabilite|vos droits','Listez les droits (accès, rectification, suppression, opposition, portabilité) et comment les exercer.'),
    ('privacy','Intelligence artificielle et CV','eleve','intelligence artificielle|\mia\M','Expliquez le traitement des CV par l''IA et les fournisseurs concernés.'),
    ('privacy','Prestataires et sous-traitants','moyen','prestataire|sous-traitant|hebergeur','Citez les catégories de prestataires (hébergement, paiement, e-mail, IA).'),
    ('privacy','Contact et réclamations','moyen','contact|reclamation|delegue','Donnez un contact pour exercer vos droits.'),
    ('terms_company','Décision humaine de recrutement','critique','decision (finale|de recrutement|humaine)|supervision humaine|controle humain','Précisez que l''entreprise garde la décision finale et ne se fonde pas uniquement sur l''IA.'),
    ('terms_company','Non-discrimination','eleve','discrimin','Rappelez l''interdiction de discriminer dans le recrutement.'),
    ('terms_company','Données des candidats','eleve','donnees des candidats|confidentialite des candidats|donnees personnelles des candidats','Encadrez l''usage des données des candidats par l''entreprise.'),
    ('terms_company','Responsabilités de l''entreprise','eleve','responsabilit','Détaillez les responsabilités de l''entreprise.'),
    ('terms_candidate','Exactitude des informations','eleve','exact|veracite|sincere','Précisez l''exactitude attendue des informations et des CV.'),
    ('terms_candidate','Analyse du CV par l''IA','eleve','analyse.*(cv|candidature)|(cv|candidature).*(analys|intelligence artificielle|\mia\M)','Informez le candidat que son CV peut être analysé par l''IA et classé.'),
    ('terms_candidate','Droits du candidat','eleve','droit','Rappelez les droits du candidat.'),
    ('terms_candidate','Suppression du compte','moyen','suppression|supprimer','Expliquez comment supprimer son compte et ses données.')
  ) as v(k, label, sev, pat, fix) where v.k = d.kind loop
    if t !~ tp.pat then f := f || jsonb_build_array(public._gf(tp.sev, 'Clause manquante : ' || tp.label, 'Aucune clause ne semble traiter ce sujet.', null, tp.fix, true)); end if;
  end loop;

  -- 2) clauses abusives, garanties excessives, pouvoir unilatéral
  for e in select * from jsonb_array_elements(cl) loop
    ct := public._legal_norm(e ->> 'text');
    if ct ~ '(decline|exclut|exclue?s?|exclusion) (toute|toutes|de toute) ?(responsabilite|garantie)|aucune responsabilite|en aucun cas.{0,40}(responsable|tenu)' then
      f := f || jsonb_build_array(public._gf('critique', 'Exclusion de responsabilité excessive', 'Cette formulation exclut la responsabilité de façon générale, ce qui peut être jugé abusif et contredit l''objectif d''équilibre des conditions.', e ->> 'title', 'Limitez l''exclusion aux cas permis par la loi et reconnaissez les erreurs possibles de Candidax et de l''IA.', true)); end if;
    if ct ~ 'sans erreur|infaillible|100 ?%|zero erreur|exactitude garantie|resultats? (sont|est) (toujours )?(exacts?|fiables?)' then
      f := f || jsonb_build_array(public._gf('critique', 'Promesse d''exactitude absolue', 'Le texte laisse entendre que les résultats sont toujours exacts, ce qui contredit l''avertissement sur les erreurs de l''IA.', e ->> 'title', 'Remplacez par : les résultats sont une aide à la décision, peuvent comporter des erreurs et doivent être vérifiés.', true)); end if;
    if ct ~ '(?<!ne )(?<!pas )garantit (que|la|les|l.|le)' then
      f := f || jsonb_build_array(public._gf('eleve', 'Garantie affirmée', 'Candidax « garantit » quelque chose : vérifiez que la promesse est tenable.', e ->> 'title', 'Reformulez en engagement de moyens ou précisez les limites.', true)); end if;
    if ct ~ 'a (sa|notre) seule discretion|sans preavis|a tout moment et sans|sans (avoir a )?(justifier|motiver)' then
      f := f || jsonb_build_array(public._gf('eleve', 'Pouvoir unilatéral sans garde-fou', 'Une décision peut être prise « à sa seule discrétion » ou « sans préavis » sans motif ni recours.', e ->> 'title', 'Prévoyez un motif, un préavis raisonnable et un recours.', true)); end if;
    if char_length(btrim(e ->> 'text')) < 40 then
      f := f || jsonb_build_array(public._gf('faible', 'Clause très courte', 'Une clause de moins de 40 caractères est souvent trop vague.', e ->> 'title', 'Développez ou fusionnez cette clause.')); end if;
  end loop;

  -- 3) formulations ambiguës
  select string_agg(distinct x[1], ', ') into found_terms from regexp_matches(t, '(etc\.|dans les meilleurs delais|dans un delai raisonnable|par tout moyen|selon les cas|le cas echeant|eventuel[a-z]*|certaines? donnees|toute autre|tout autre)', 'g') x;
  if found_terms is not null then f := f || jsonb_build_array(public._gf('moyen', 'Formulations ambiguës', 'Expressions imprécises détectées : ' || found_terms || '.', null, 'Remplacez par des délais, des listes ou des critères précis.')); end if;

  -- 4) contradictions
  if t ~ '(non rembours|aucun rembours|pas de rembours|ne sont pas rembours)' and t ~ '(sera rembourse|seront rembourse|remboursement (integral|partiel|sous)|droit au remboursement|nous remboursons)' then
    f := f || jsonb_build_array(public._gf('eleve', 'Contradiction sur les remboursements', 'Le texte affirme à la fois qu''il n''y a pas de remboursement et qu''un remboursement est possible.', null, 'Unifiez la règle et listez les exceptions explicitement.', true)); end if;
  if t ~ '(indefiniment|sans limite de duree|illimitee)' and t ~ '(supprim|duree de conservation|sont conserves (pendant|pour))' then
    f := f || jsonb_build_array(public._gf('eleve', 'Contradiction sur la conservation des données', 'Conservation « indéfinie » et suppression/durée limitée apparaissent ensemble.', null, 'Fixez une durée par type de donnée.', true)); end if;
  if t ~ '(ne (vendons|partageons|cedons) (jamais|pas))' and t ~ '(nous (vendons|partageons|cedons)|sont partages avec|cedees? a des tiers)' then
    f := f || jsonb_build_array(public._gf('moyen', 'Contradiction possible sur le partage des données', 'Le texte dit ne jamais partager les données puis évoque un partage.', null, 'Précisez les cas de partage (prestataires, entreprises destinataires) et retirez « jamais » si inexact.', true)); end if;
  if t ~ 'decision(s)? (entierement |totalement )?automatis' and t ~ '(decision humaine|supervision humaine|decision finale)' then
    f := f || jsonb_build_array(public._gf('moyen', 'Décision automatisée vs décision humaine', 'Le texte évoque des décisions automatisées et une décision humaine finale.', null, 'Clarifiez que l''IA assiste mais ne décide pas seule.', true)); end if;

  -- 5) cohérence avec la configuration réelle de la plateforme
  if d.kind in ('terms','privacy') then
    select exists (select 1 from ai_providers where role <> 'off') into ai;
    if ai and t !~ 'intelligence artificielle|\mia\M' then f := f || jsonb_build_array(public._gf('eleve', 'IA active mais non mentionnée', 'Des fournisseurs d''IA sont activés alors que le texte n''en parle pas.', null, 'Ajoutez une clause sur l''utilisation de l''IA.', true)); end if;
  end if;
  if d.kind = 'terms' then
    select string_agg(id, ', ') into pay from payment_methods where enabled;
    if pay is not null and t !~ 'paiement' then f := f || jsonb_build_array(public._gf('moyen', 'Moyens de paiement actifs non décrits', 'Actifs : ' || pay || '. Le texte ne parle pas de paiement.', null, 'Décrivez les paiements acceptés.')); end if;
    if exists (select 1 from payment_methods where id = 'orange_money_manual' and enabled) and t !~ 'orange' then
      f := f || jsonb_build_array(public._gf('moyen', 'Paiement manuel Orange Money non décrit', 'Le paiement est activé après vérification manuelle par l''équipe ; les utilisateurs doivent le savoir.', null, 'Mentionnez le délai de vérification et l''activation après confirmation.')); end if;
  end if;
  if t ~ 'modele a faire relire' then f := f || jsonb_build_array(public._gf('critique', 'Texte modèle non personnalisé', 'Le marqueur « modèle à faire relire » est encore présent.', null, 'Remplacez le modèle par votre texte validé.', true)); end if;
  if jsonb_array_length(cl) < 3 then f := f || jsonb_build_array(public._gf('moyen', 'Document très court', 'Moins de 3 clauses : le document est probablement incomplet.', null, 'Structurez le document en clauses.')); end if;

  -- 6) comparaison avec la version précédente publiée
  select * into pv from legal_documents where kind = d.kind and published and version < d.version order by version desc limit 1;
  if found then
    pc := public._legal_clauses(pv);
    for e in select * from jsonb_array_elements(cl) loop
      select x into ps from (select regexp_replace(public._legal_norm(p ->> 'text'), '\s+', ' ', 'g') x from jsonb_array_elements(pc) p where public._legal_norm(p ->> 'title') = public._legal_norm(e ->> 'title') limit 1) q;
      if ps is null then added := added || jsonb_build_array(e ->> 'title');
        if public._legal_norm(e::text) ~ sens then important := important || jsonb_build_array('Clause ajoutée sensible : ' || (e ->> 'title')); end if;
      elsif ps <> regexp_replace(public._legal_norm(e ->> 'text'), '\s+', ' ', 'g') then modified := modified || jsonb_build_array(e ->> 'title');
        if public._legal_norm(e::text) ~ sens then important := important || jsonb_build_array('Clause modifiée sensible : ' || (e ->> 'title')); end if;
      end if;
    end loop;
    for e in select * from jsonb_array_elements(pc) loop
      if not exists (select 1 from jsonb_array_elements(cl) c where public._legal_norm(c ->> 'title') = public._legal_norm(e ->> 'title')) then
        removed := removed || jsonb_build_array(e ->> 'title');
        important := important || jsonb_build_array('Clause supprimée : ' || (e ->> 'title'));
        if public._legal_norm(e::text) ~ sens then f := f || jsonb_build_array(public._gf('eleve', 'Clause sensible supprimée', 'La clause « ' || (e ->> 'title') || ' » de la version ' || pv.version || ' n''existe plus.', e ->> 'title', 'Vérifiez que la suppression est voulue et que le sujet reste couvert ailleurs.', true)); end if;
      end if;
    end loop;
    if jsonb_array_length(modified) + jsonb_array_length(added) + jsonb_array_length(removed) = 0 then
      f := f || jsonb_build_array(public._gf('faible', 'Aucun changement par rapport à la version précédente', 'Le texte est identique à la version ' || pv.version || '.', null, 'Inutile de republier sans changement.')); end if;
    if d.change_summary is null and pv.version >= 1 then f := f || jsonb_build_array(public._gf('moyen', 'Résumé des changements manquant', 'Il est obligatoire pour publier et sera montré aux utilisateurs.', null, 'Rédigez un résumé clair.')); end if;
  end if;

  select count(*) filter (where x ->> 'severity' = 'critique'), count(*) filter (where x ->> 'severity' = 'eleve'), count(*) filter (where x ->> 'severity' = 'moyen'), count(*) filter (where x ->> 'severity' = 'faible')
    into cr, hi, me, lo from jsonb_array_elements(f) x;
  human := jsonb_build_array('Conformité au droit applicable (Guinée et pays de vos utilisateurs ; RGPD si vous traitez des données de résidents européens).',
    'Clauses de remboursement, résiliation et droits des consommateurs.', 'Base légale, durées de conservation et transferts internationaux de données.',
    'Identité de l''éditeur, du responsable du traitement et mentions légales obligatoires.');
  rep := jsonb_build_object('disclaimer', 'Analyse automatique par règles. Elle ne garantit en aucun cas la conformité juridique : faites valider ce texte par un professionnel du droit.',
    'counts', jsonb_build_object('critique', cr, 'eleve', hi, 'moyen', me, 'faible', lo), 'findings', f,
    'diff', jsonb_build_object('previous_version', pv.version, 'added', added, 'removed', removed, 'modified', modified, 'important', important), 'human_review', human);
  insert into legal_guardian_reports(doc_id, kind, version, doc_hash, created_by, critical, high, medium, low, report)
  values (d.id, d.kind, d.version, public._legal_hash(d), auth.uid(), cr, hi, me, lo, rep) returning id into rid;
  perform public.log_event('legal.guardian', d.kind || ' v' || d.version, jsonb_build_object('critique', cr, 'eleve', hi));
  return rep || jsonb_build_object('report_id', rid, 'doc_id', d.id, 'created_at', now());
end $$;

create or replace function public.founder_legal_reports(p_doc_id bigint default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'doc_id', r.doc_id, 'kind', r.kind, 'version', r.version, 'created_at', r.created_at, 'critique', r.critical, 'eleve', r.high, 'moyen', r.medium, 'faible', r.low,
      'current', r.doc_hash = (select public._legal_hash(d) from legal_documents d where d.id = r.doc_id), 'report', case when p_doc_id is not null then r.report end) order by r.created_at desc)
    from (select * from legal_guardian_reports where p_doc_id is null or doc_id = p_doc_id order by created_at desc limit 60) r), '[]');
end $$;

-- Publication : le rapport doit concerner le texte actuel ; problème critique => confirmation explicite obligatoire
drop function if exists public.founder_legal_publish(bigint);
create or replace function public.founder_legal_publish(p_id bigint, p_ack_critical boolean default false) returns void language plpgsql security definer set search_path = public as $$
declare d legal_documents; r legal_guardian_reports;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select * into d from legal_documents where id = p_id and not published for update;
  if not found then raise exception 'Brouillon introuvable'; end if;
  if coalesce(btrim(d.change_summary), '') = '' and d.version > 1 then raise exception 'Résumé des changements obligatoire (affiché aux utilisateurs)'; end if;
  select * into r from legal_guardian_reports where doc_id = p_id and doc_hash = public._legal_hash(d) order by created_at desc limit 1;
  if not found and not coalesce(p_ack_critical, false) then raise exception 'guardian_non_execute : lancez Conditions Guardian sur ce texte exact avant de publier (ou confirmez explicitement une publication sans analyse)'; end if;
  if found and r.critical > 0 and not coalesce(p_ack_critical, false) then raise exception 'guardian_critique : % problème(s) critique(s) détecté(s) par Conditions Guardian, confirmation explicite requise', r.critical; end if;
  update legal_documents set published = true, published_at = now() where id = p_id;
  perform public.log_event('legal.publish', d.kind || ' v' || d.version, jsonb_build_object('guardian_report', r.id, 'critique', coalesce(r.critical, null), 'acknowledged', coalesce(p_ack_critical, false), 'analysed', found));
  perform public._notify_founders('legal_published', '📜 ' || d.title || ' v' || d.version || ' publiée : les comptes concernés doivent la ré-accepter.', 'legal', 'legalpub:' || p_id);
end $$;

-- ---------- tableau de bord par type de compte ----------
create or replace function public.founder_legal_dashboard() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare ent int; cand int;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select count(*) filter (where role = 'entreprise' and not is_founder), count(*) filter (where role = 'candidat' and not is_founder) into ent, cand from profiles;
  return jsonb_build_object('totals', jsonb_build_object('entreprise', ent, 'candidat', cand),
    'docs', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'version', d.version, 'title', d.title, 'published_at', d.published_at,
        'roles', (select jsonb_agg(r) from unnest(array['entreprise','candidat']) r where public._legal_applies(d.kind, r)),
        'entreprise', case when public._legal_applies(d.kind, 'entreprise') then jsonb_build_object('total', ent,
            'accepted', (select count(*) from legal_acceptances a join profiles p on p.id = a.user_id where a.doc_id = d.id and a.status = 'accepted' and p.role = 'entreprise' and not p.is_founder),
            'refused', (select count(*) from legal_acceptances a join profiles p on p.id = a.user_id where a.doc_id = d.id and a.status = 'refused' and p.role = 'entreprise')) end,
        'candidat', case when public._legal_applies(d.kind, 'candidat') then jsonb_build_object('total', cand,
            'accepted', (select count(*) from legal_acceptances a join profiles p on p.id = a.user_id where a.doc_id = d.id and a.status = 'accepted' and p.role = 'candidat' and not p.is_founder),
            'refused', (select count(*) from legal_acceptances a join profiles p on p.id = a.user_id where a.doc_id = d.id and a.status = 'refused' and p.role = 'candidat')) end) order by d.kind)
      from (select distinct on (kind) * from legal_documents where published order by kind, version desc) d), '[]'),
    'history', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'version', version, 'title', title, 'published_at', published_at, 'summary', change_summary) order by published_at desc) from legal_documents where published), '[]'),
    'recent', coalesce((select jsonb_agg(x) from (select jsonb_build_object('email', p.email, 'account_type', a.account_type, 'kind', d.kind, 'version', d.version, 'status', a.status, 'doc_ref', a.doc_ref, 'at', a.accepted_at) x
        from legal_acceptances a join legal_documents d on d.id = a.doc_id join profiles p on p.id = a.user_id order by a.accepted_at desc limit 30) r), '[]'));
end $$;

create or replace function public.founder_legal_pending_accounts(p_doc_id bigint, p_limit int default 200) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d legal_documents;
begin
  if not public.is_founder() then raise exception 'Réservé au fondateur'; end if;
  select * into d from legal_documents where id = p_doc_id and published; if not found then raise exception 'Document introuvable'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('email', p.email, 'name', p.name, 'role', p.role, 'created_at', p.created_at, 'status', coalesce(a.status, 'pending')) order by p.created_at desc)
    from profiles p left join legal_acceptances a on a.user_id = p.id and a.doc_id = d.id
    where not p.is_founder and public._legal_applies(d.kind, p.role) and coalesce(a.status, 'pending') <> 'accepted' limit least(greatest(p_limit, 1), 500)), '[]');
end $$;

revoke execute on function public.legal_refuse(bigint), public.founder_legal_restore(bigint), public.founder_legal_analyze(bigint), public.founder_legal_reports(bigint),
  public.founder_legal_publish(bigint, boolean), public.founder_legal_pending_accounts(bigint, int), public.founder_legal_save(text, text, jsonb, text, text) from public, anon;
grant execute on function public.legal_refuse(bigint), public.founder_legal_restore(bigint), public.founder_legal_analyze(bigint), public.founder_legal_reports(bigint),
  public.founder_legal_publish(bigint, boolean), public.founder_legal_pending_accounts(bigint, int), public.founder_legal_save(text, text, jsonb, text, text) to authenticated;
revoke execute on function public._gf(text, text, text, text, text, boolean), public._legal_norm(text), public._legal_applies(text, text) from public, anon, authenticated;

-- ---------- Brouillons proposés (à relire, lancer Conditions Guardian puis publier VOUS-MÊME) ----------
insert into legal_documents(kind, version, title, body, clauses, change_summary)
select 'terms', coalesce((select max(version) from legal_documents where kind = 'terms'), 0) + 1, 'Conditions générales d''utilisation',
  public._legal_compose('[{"title": "Fonctionnement de Candidax", "text": "Candidax est une plateforme de recrutement : les entreprises publient des offres et gèrent leurs candidatures, les candidats postulent. Le service comprend un suivi des candidatures (pipeline), des outils d''analyse assistés par intelligence artificielle et des abonnements payants."}, {"title": "Responsabilités de Candidax", "text": "Candidax s''engage à fournir le service avec soin, à protéger les données qui lui sont confiées et à corriger les anomalies signalées dans un délai raisonnable. Candidax ne maîtrise pas les décisions de recrutement des entreprises ni l''exactitude des informations saisies par les utilisateurs."}, {"title": "Responsabilités des entreprises", "text": "L''entreprise est responsable de ses offres, de ses décisions de recrutement et du respect de la loi, notamment l''interdiction de toute discrimination. Elle utilise les données des candidats uniquement pour le recrutement."}, {"title": "Responsabilités des candidats", "text": "Le candidat est responsable de l''exactitude des informations et documents qu''il fournit et de la confidentialité de ses identifiants."}, {"title": "Utilisation de l''intelligence artificielle", "text": "Candidax utilise l''intelligence artificielle pour analyser et classer des CV et pour proposer des synthèses. Ces résultats sont une aide à la décision : ils ne remplacent pas l''examen par une personne."}, {"title": "Erreurs possibles de l''IA et limites des résultats", "text": "L''intelligence artificielle peut se tromper (omission, mauvaise interprétation, biais). Ses résultats ne constituent pas une garantie d''exactitude et doivent pouvoir être vérifiés par des personnes compétentes avant toute décision."}, {"title": "Erreurs humaines et de l''équipe Candidax", "text": "Candidax et son équipe peuvent également commettre des erreurs (saisie, configuration, traitement d''un paiement). Toute erreur signalée sera examinée et corrigée ; les utilisateurs peuvent demander une vérification à tout moment."}, {"title": "Paiements et abonnements", "text": "Les forfaits, prix et moyens de paiement disponibles sont indiqués dans l''application. Un abonnement est activé après confirmation réelle du paiement ; pour un paiement manuel (par exemple Orange Money), l''activation intervient après vérification de la réception par l''équipe, dans le délai indiqué."}, {"title": "Résiliation et remboursements", "text": "L''abonnement peut être résilié à tout moment et reste actif jusqu''à la fin de la période payée. Un remboursement est possible en cas d''erreur de facturation ou de paiement en double, sur demande motivée ; en dehors de ces cas, la période en cours n''est pas remboursée, sans préjudice des droits que la loi vous reconnaît."}, {"title": "Suspension et fermeture de compte", "text": "Un compte peut être suspendu en cas de fraude, d''usage illicite ou de non-paiement, après information de l''utilisateur par message indiquant le motif. L''utilisateur peut contester la mesure en écrivant au contact ci-dessous. Il peut aussi fermer son compte lui-même depuis les Paramètres."}, {"title": "Contact et réclamations", "text": "Pour toute question, erreur ou réclamation, écrivez à l''adresse de contact indiquée dans l''application (Paramètres). Nous répondons dans un délai maximum de 15 jours."}]'::jsonb), '[{"title": "Fonctionnement de Candidax", "text": "Candidax est une plateforme de recrutement : les entreprises publient des offres et gèrent leurs candidatures, les candidats postulent. Le service comprend un suivi des candidatures (pipeline), des outils d''analyse assistés par intelligence artificielle et des abonnements payants."}, {"title": "Responsabilités de Candidax", "text": "Candidax s''engage à fournir le service avec soin, à protéger les données qui lui sont confiées et à corriger les anomalies signalées dans un délai raisonnable. Candidax ne maîtrise pas les décisions de recrutement des entreprises ni l''exactitude des informations saisies par les utilisateurs."}, {"title": "Responsabilités des entreprises", "text": "L''entreprise est responsable de ses offres, de ses décisions de recrutement et du respect de la loi, notamment l''interdiction de toute discrimination. Elle utilise les données des candidats uniquement pour le recrutement."}, {"title": "Responsabilités des candidats", "text": "Le candidat est responsable de l''exactitude des informations et documents qu''il fournit et de la confidentialité de ses identifiants."}, {"title": "Utilisation de l''intelligence artificielle", "text": "Candidax utilise l''intelligence artificielle pour analyser et classer des CV et pour proposer des synthèses. Ces résultats sont une aide à la décision : ils ne remplacent pas l''examen par une personne."}, {"title": "Erreurs possibles de l''IA et limites des résultats", "text": "L''intelligence artificielle peut se tromper (omission, mauvaise interprétation, biais). Ses résultats ne constituent pas une garantie d''exactitude et doivent pouvoir être vérifiés par des personnes compétentes avant toute décision."}, {"title": "Erreurs humaines et de l''équipe Candidax", "text": "Candidax et son équipe peuvent également commettre des erreurs (saisie, configuration, traitement d''un paiement). Toute erreur signalée sera examinée et corrigée ; les utilisateurs peuvent demander une vérification à tout moment."}, {"title": "Paiements et abonnements", "text": "Les forfaits, prix et moyens de paiement disponibles sont indiqués dans l''application. Un abonnement est activé après confirmation réelle du paiement ; pour un paiement manuel (par exemple Orange Money), l''activation intervient après vérification de la réception par l''équipe, dans le délai indiqué."}, {"title": "Résiliation et remboursements", "text": "L''abonnement peut être résilié à tout moment et reste actif jusqu''à la fin de la période payée. Un remboursement est possible en cas d''erreur de facturation ou de paiement en double, sur demande motivée ; en dehors de ces cas, la période en cours n''est pas remboursée, sans préjudice des droits que la loi vous reconnaît."}, {"title": "Suspension et fermeture de compte", "text": "Un compte peut être suspendu en cas de fraude, d''usage illicite ou de non-paiement, après information de l''utilisateur par message indiquant le motif. L''utilisateur peut contester la mesure en écrivant au contact ci-dessous. Il peut aussi fermer son compte lui-même depuis les Paramètres."}, {"title": "Contact et réclamations", "text": "Pour toute question, erreur ou réclamation, écrivez à l''adresse de contact indiquée dans l''application (Paramètres). Nous répondons dans un délai maximum de 15 jours."}]'::jsonb, 'Brouillon complet proposé : à relire par un juriste avant publication'
where not exists (select 1 from legal_documents where kind = 'terms' and not published)
  and (select max(version) from legal_documents where kind = 'terms') = 1;
insert into legal_documents(kind, version, title, body, clauses, change_summary)
select 'privacy', coalesce((select max(version) from legal_documents where kind = 'privacy'), 0) + 1, 'Politique de confidentialité',
  public._legal_compose('[{"title": "Données personnelles collectées", "text": "Nous collectons : identité et coordonnées, pays et ville, CV et informations de candidature, données d''utilisation de la plateforme et données de paiement déclarées (référence de transaction, montant)."}, {"title": "Finalités", "text": "Les données servent à faire fonctionner la plateforme, mettre en relation entreprises et candidats, assurer la sécurité, gérer les abonnements et améliorer le service."}, {"title": "Traitement des CV", "text": "Les CV sont stockés de façon privée et accessibles uniquement au candidat et aux entreprises auxquelles il a postulé. Ils sont conservés pendant la durée de la candidature puis supprimés sur demande ou à la fermeture du compte."}, {"title": "Intelligence artificielle et CV", "text": "Le texte des CV peut être envoyé à des fournisseurs d''intelligence artificielle afin de produire des analyses. Ces analyses peuvent comporter des erreurs et sont une aide à la décision, jamais une décision automatique."}, {"title": "Prestataires et sous-traitants", "text": "Des prestataires techniques (hébergement, base de données, paiement, e-mail, intelligence artificielle) traitent des données pour notre compte et ne peuvent les utiliser pour leurs propres besoins."}, {"title": "Durées de conservation", "text": "Les données de compte sont conservées tant que le compte est actif ; les données de paiement sont conservées pendant la durée exigée par la loi comptable ; les CV sont supprimés à la demande ou à la suppression du compte."}, {"title": "Droits des personnes", "text": "Vous disposez d''un droit d''accès, de rectification, de suppression, d''opposition et de portabilité. L''export et la suppression de vos données sont disponibles dans Paramètres."}, {"title": "Contact et réclamations", "text": "Pour exercer vos droits ou déposer une réclamation, utilisez le contact indiqué dans l''application (Paramètres)."}]'::jsonb), '[{"title": "Données personnelles collectées", "text": "Nous collectons : identité et coordonnées, pays et ville, CV et informations de candidature, données d''utilisation de la plateforme et données de paiement déclarées (référence de transaction, montant)."}, {"title": "Finalités", "text": "Les données servent à faire fonctionner la plateforme, mettre en relation entreprises et candidats, assurer la sécurité, gérer les abonnements et améliorer le service."}, {"title": "Traitement des CV", "text": "Les CV sont stockés de façon privée et accessibles uniquement au candidat et aux entreprises auxquelles il a postulé. Ils sont conservés pendant la durée de la candidature puis supprimés sur demande ou à la fermeture du compte."}, {"title": "Intelligence artificielle et CV", "text": "Le texte des CV peut être envoyé à des fournisseurs d''intelligence artificielle afin de produire des analyses. Ces analyses peuvent comporter des erreurs et sont une aide à la décision, jamais une décision automatique."}, {"title": "Prestataires et sous-traitants", "text": "Des prestataires techniques (hébergement, base de données, paiement, e-mail, intelligence artificielle) traitent des données pour notre compte et ne peuvent les utiliser pour leurs propres besoins."}, {"title": "Durées de conservation", "text": "Les données de compte sont conservées tant que le compte est actif ; les données de paiement sont conservées pendant la durée exigée par la loi comptable ; les CV sont supprimés à la demande ou à la suppression du compte."}, {"title": "Droits des personnes", "text": "Vous disposez d''un droit d''accès, de rectification, de suppression, d''opposition et de portabilité. L''export et la suppression de vos données sont disponibles dans Paramètres."}, {"title": "Contact et réclamations", "text": "Pour exercer vos droits ou déposer une réclamation, utilisez le contact indiqué dans l''application (Paramètres)."}]'::jsonb, 'Brouillon complet proposé : à relire par un juriste avant publication'
where not exists (select 1 from legal_documents where kind = 'privacy' and not published)
  and (select max(version) from legal_documents where kind = 'privacy') = 1;
insert into legal_documents(kind, version, title, body, clauses, change_summary)
select 'terms_company', coalesce((select max(version) from legal_documents where kind = 'terms_company'), 0) + 1, 'Conditions spécifiques aux entreprises',
  public._legal_compose('[{"title": "Décision humaine de recrutement", "text": "L''entreprise garde la décision finale de recrutement. Les analyses et classements produits par l''intelligence artificielle sont une aide à la décision qui doit être vérifiée par une personne compétente ; l''entreprise ne s''appuie jamais uniquement sur eux."}, {"title": "Non-discrimination", "text": "L''entreprise s''interdit toute discrimination (origine, sexe, âge, religion, handicap, etc.) dans l''usage de la plateforme."}, {"title": "Données des candidats", "text": "Les données des candidats ne sont utilisées que pour le recrutement concerné, sont protégées par l''entreprise et supprimées lorsqu''elles ne sont plus nécessaires."}, {"title": "Responsabilités de l''entreprise", "text": "L''entreprise est responsable des informations publiées dans ses offres, de ses utilisateurs invités et du respect de ses obligations légales d''employeur."}]'::jsonb), '[{"title": "Décision humaine de recrutement", "text": "L''entreprise garde la décision finale de recrutement. Les analyses et classements produits par l''intelligence artificielle sont une aide à la décision qui doit être vérifiée par une personne compétente ; l''entreprise ne s''appuie jamais uniquement sur eux."}, {"title": "Non-discrimination", "text": "L''entreprise s''interdit toute discrimination (origine, sexe, âge, religion, handicap, etc.) dans l''usage de la plateforme."}, {"title": "Données des candidats", "text": "Les données des candidats ne sont utilisées que pour le recrutement concerné, sont protégées par l''entreprise et supprimées lorsqu''elles ne sont plus nécessaires."}, {"title": "Responsabilités de l''entreprise", "text": "L''entreprise est responsable des informations publiées dans ses offres, de ses utilisateurs invités et du respect de ses obligations légales d''employeur."}]'::jsonb, 'Brouillon complet proposé : à relire par un juriste avant publication'
where not exists (select 1 from legal_documents where kind = 'terms_company' and not published)
  and not exists (select 1 from legal_documents where kind = 'terms_company' and published);
insert into legal_documents(kind, version, title, body, clauses, change_summary)
select 'terms_candidate', coalesce((select max(version) from legal_documents where kind = 'terms_candidate'), 0) + 1, 'Conditions spécifiques aux candidats',
  public._legal_compose('[{"title": "Exactitude des informations", "text": "Le candidat s''engage à fournir des informations exactes et à jour."}, {"title": "Analyse de votre CV par l''IA", "text": "Votre CV et votre candidature peuvent être analysés et classés par intelligence artificielle. Ce classement peut comporter des erreurs et ne remplace pas l''examen par l''entreprise."}, {"title": "Droits du candidat", "text": "Vous pouvez accéder à vos données, les corriger, les exporter et les supprimer depuis Paramètres."}, {"title": "Suppression du compte", "text": "Vous pouvez supprimer votre compte et vos données à tout moment ; vos candidatures en cours seront alors retirées."}]'::jsonb), '[{"title": "Exactitude des informations", "text": "Le candidat s''engage à fournir des informations exactes et à jour."}, {"title": "Analyse de votre CV par l''IA", "text": "Votre CV et votre candidature peuvent être analysés et classés par intelligence artificielle. Ce classement peut comporter des erreurs et ne remplace pas l''examen par l''entreprise."}, {"title": "Droits du candidat", "text": "Vous pouvez accéder à vos données, les corriger, les exporter et les supprimer depuis Paramètres."}, {"title": "Suppression du compte", "text": "Vous pouvez supprimer votre compte et vos données à tout moment ; vos candidatures en cours seront alors retirées."}]'::jsonb, 'Brouillon complet proposé : à relire par un juriste avant publication'
where not exists (select 1 from legal_documents where kind = 'terms_candidate' and not published)
  and not exists (select 1 from legal_documents where kind = 'terms_candidate' and published);
