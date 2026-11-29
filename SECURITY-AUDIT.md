# CANDIDAX — Relecture de sécurité avant lancement

Date : 16/11/2026 · Périmètre : base de données (scripts 1 à 22), API serveur (`api/`), interface (`app.html`, `index.html`), service worker, en-têtes, secrets.
Méthode : requêtes automatiques sur la base (droits, RLS), **tentatives d'attaque rejouables** (`tests/22-security-attacks.sql`, `tests/22b-after-hardening.sql`), relecture du code serveur et client, recherche de secrets, tests navigateur (XSS, déconnexion).

## Résultat en bref
Aucune faille critique trouvée : l'isolation entre entreprises, l'anti-escalade de privilèges et la protection des fonctions fondateur/serveur tiennent. 4 points de durcissement ont été corrigés (script 22 + code). Les risques restants sont listés plus bas : ils dépendent surtout de réglages Supabase/Vercel que vous devez faire.

## Ce qui a été vérifié et tient bon ✅
| Contrôle | Résultat |
|---|---|
| Toutes les tables ont la sécurité par ligne (RLS) | ✅ aucune table sans RLS |
| Une entreprise lit/modifie/supprime les offres, candidatures, tâches, clés API, webhooks d'une autre | ✅ impossible (0 ligne / refus) |
| Un utilisateur se donne `is_founder`, un autre rôle/forfait/organisation, ou se « vérifie » lui-même | ✅ ignoré par le garde-fou `profiles_guard` |
| Un utilisateur modifie abonnements, forfaits, quotas, exceptions, journal d'audit | ✅ refus (droits de table) |
| Fonctions `founder_*` appelées par un non-fondateur | ✅ toutes contrôlent `is_founder()` |
| Fonctions « serveur » (paiements, IA, API, webhooks, agents) appelées par un navigateur | ✅ réservées à `service_role` |
| Candidature anonyme : sans consentement / sur offre inexistante ou fermée | ✅ refusée ; sur offre active ✅ acceptée |
| Anonyme : lecture des profils | ✅ uniquement les profils publics volontaires, colonnes non sensibles |
| Toutes les fonctions SECURITY DEFINER ont un `search_path` fixé | ✅ |
| API IA : session obligatoire, origine contrôlée, quotas serveur, clé fournie par le client acceptée du seul fondateur | ✅ |
| Webhooks Stripe/PayPal : signature vérifiée puis état relu chez le fournisseur | ✅ |
| Webhooks sortants : https obligatoire, adresses internes refusées (y compris IP littérales et résolution DNS), redirections non suivies | ✅ |
| API publique : clés hachées (SHA-256), lecture seule, 60 req/min, CV non exposés | ✅ |
| XSS : charges `<img onerror>` injectées dans noms, offres, forfaits, tâches, clés… | ✅ 0 exécution |
| Secrets dans le code | ✅ seule la clé *anon* Supabase (publique par conception) ; aucune clé secrète |
| Service worker | ✅ ne met jamais en cache l'API ni Supabase |

## Corrigé dans cette relecture 🔧
1. **Sourcing sans abonnement (moyen)** — `api/source.js` n'exigeait que d'être un compte entreprise : une entreprise sans abonnement pouvait consommer votre quota SerpAPI. Le droit `talentPool` est maintenant vérifié **côté serveur**.
2. **Données personnelles laissées dans le navigateur (moyen)** — après déconnexion, candidatures, textes de CV et annuaire restaient dans le stockage local (lisibles par la personne suivante sur un poste partagé). Ils sont maintenant effacés à la déconnexion, **sauf** si des modifications n'ont pas pu être envoyées au serveur (le travail n'est jamais perdu ; un message l'indique).
3. **Droits excessifs de `anon` (faible, défense en profondeur)** — le rôle public avait des droits d'écriture sur toutes les tables (bloqués par la RLS, mais inutiles). Script 22 : `anon` ne garde que la lecture des offres, le dépôt de candidature et la lecture des colonnes sûres des profils publics. Les fonctions de déclencheur ne sont plus appelables comme des API.
4. **Suppression du CV par le candidat (faible, bug)** — la règle de stockage comparait le chemin du fichier au *nom* du candidat : un candidat ne pouvait pas supprimer son propre CV. Corrigé (et lecture de son propre CV autorisée).

## Risques restants (à connaître / à traiter) ⚠️
| # | Risque | Gravité | Que faire |
|---|---|---|---|
| R1 | **Réglages Supabase Auth** non vérifiables d'ici : confirmation d'e-mail, protection contre les mots de passe compromis, longueur minimale | Élevée si non faits | Supabase → Authentication : activer « Confirm email », « Leaked password protection », mot de passe ≥ 8-10 caractères, et limiter les inscriptions/envois d'e-mails |
| R2 | **Compte fondateur** = un seul mot de passe donne tous les pouvoirs | Élevée | Mot de passe long et unique, double authentification (MFA) activée sur ce compte dans Supabase ; ne partagez pas ce compte |
| R3 | **Dépôt de CV anonyme** : un robot peut téléverser des PDF (5 Mo) dans une offre active ; la limite de candidatures est par offre et par minute | Moyenne | Activer CAPTCHA (Supabase Auth/Cloudflare Turnstile) ou la protection anti-bots Vercel ; surveiller le stockage |
| R4 | **CSP avec `unsafe-inline`** : l'application utilise des scripts en ligne ; la CSP limite les domaines mais n'arrête pas une injection de script en ligne | Moyenne | Mitigé par l'échappement systématique (testé). Une vraie CSP stricte demande de sortir les scripts dans des fichiers : chantier à part |
| R5 | **Limites de débit en mémoire** (IA, sourcing, CV) : par instance serverless, donc contournables en partie | Faible/moyenne | Acceptable au lancement ; Upstash/Vercel KV ensuite si abus |
| R6 | **Profils publics** : un candidat qui se rend « public » expose e-mail/téléphone aux utilisateurs connectés (par conception) | Info | Le texte d'activation doit être clair ; déjà volontaire |
| R7 | **`account_roles` / `check_invite`** appelables sans compte : permettent de savoir si un e-mail existe et son rôle | Faible | Inhérent au parcours d'inscription ; Supabase limite déjà les inscriptions |
| R8 | **Clé IA saisie par le fondateur dans les Paramètres** est gardée dans son navigateur | Faible | Préférez la variable Vercel (`ANTHROPIC_API_KEY`) et laissez ce champ vide |
| R9 | Variables Vercel : `SITE_URL`, `ALLOWED_ORIGINS`, `CRON_SECRET`, `SUPABASE_SERVICE_ROLE_KEY` doivent être définies ; `SITE_URL` évite de dépendre de l'en-tête Host | Moyenne | Voir README « Variables » |
| R10 | Suspension d'un compte : la session reste valable jusqu'à l'expiration du jeton (≈ 1 h) | Faible | Réduire la durée du JWT dans Supabase si besoin |

## Avant de lancer — liste de contrôle
1. Exécuter les scripts SQL 18 → 22 dans l'ordre (22 en dernier).
2. Définir les variables Vercel (README) ; générer un `CRON_SECRET` long.
3. Supabase Auth : R1 + R2 ci-dessus. Vérifier « Site URL » et les URL de redirection autorisées (uniquement votre domaine).
4. Stripe/PayPal : passer en mode live, **webhooks enregistrés** (URL + secret), tester un paiement réel de petit montant.
5. Tester avec 2 comptes entreprise de test qu'aucune donnée ne passe de l'un à l'autre (reproduit par `tests/22-*.sql`).
6. Activer la sauvegarde quotidienne (Supabase → Database → Backups) et noter la procédure de restauration.
7. Déclarer le traitement de données (RGPD) : durée de conservation des candidatures (fonction de purge existante), page de confidentialité, contact DPO/fondateur.

## Ce que cette relecture ne couvre pas
Test d'intrusion externe, configuration réelle de votre projet Supabase/Vercel, revue juridique RGPD, tests de charge. Les tests de ce dossier tournent sur une base locale reproduisant le schéma, pas sur votre production.

## Addendum — AI Hub (script 23)
- Clés fournisseurs : chiffrées AES-256-GCM (clé dérivée de `AI_HUB_SECRET`), lisibles uniquement par `service_role`, jamais renvoyées au navigateur (seuls les 4 derniers caractères).
- `/api/ai-hub` : réservé au fondateur (vérifié en base), contrôle d'origine, aucune table accessible aux rôles `anon`/`authenticated`.
- Ollama : https uniquement, adresses privées/locales refusées (anti-SSRF).
- `/api/ai` : plus de clé d'environnement pour Anthropic/OpenAI ; seul le fondateur peut les utiliser avec une clé explicite.
- Passage en mode payant : confirmation textuelle + trace.

## Addendum — Étape E (scripts 26 et 27)
- Tests de compétences : tables sans accès direct des candidats ; bonnes réponses lisibles uniquement par les membres de l'organisation ; notation, chronomètre et essai unique appliqués par fonctions serveur ; réponses brutes non lisibles (accès colonne limité) ; vérifié par test d'attaques SQL (tests/26).
- Historique : écriture par liste blanche de types, limitée à 60 évènements/minute/utilisateur ; lecture limitée à l'organisation ; consultation fondateur via fonction vérifiant `is_founder()`.
- Performances : tables sans accès client ; écriture réservée à `service_role` ; lecture fondateur seulement.
- Comparaison de profils et détection de compétences : traitements côté navigateur sur des données déjà visibles par l'entreprise ; l'activation par forfait est appliquée dans l'interface (pas par le serveur).

## Addendum — Founder / Business séparés et MFA (script 29)
- La décision « fondateur » est prise par la base (`is_founder()`), qui exige une session aal2 et une empreinte de facteurs MFA inchangée dès que la MFA est imposée ; les 5 routes serveur Founder l'utilisent au lieu de lire un profil.
- L'imposition de la MFA est irréversible depuis le site (retour arrière par SQL seulement) ; impossible de l'imposer sans facteur validé (pas d'auto-blocage).
- Risque résiduel : fenêtre d'amorçage avant l'imposition (voir ARCHITECTURE-DUAL-APP.md). Rappel : le bundle JavaScript reste commun à Founder et Business.
- Les droits par défaut de Supabase (ALL pour anon/authenticated sur les nouvelles tables) rendent la RLS indispensable : les 57 vérifications de `tests/30-part9-matrix.sql` la contrôlent sur une base reconstruite avec ces droits, 29 scripts appliqués à la suite sans erreur.

## Addendum — Paiement manuel Orange Money (script 30)
- Tables `payment_methods`, `manual_payments`, `manual_payment_events` : aucun accès direct pour `anon`/`authenticated` ; tout passe par des fonctions `SECURITY DEFINER` (`search_path` fixé).
- L'abonnement n'est écrit que par `founder_payment_action('confirm')` (réservé au fondateur, donc MFA si imposée) ; le montant reçu est saisi par le fondateur, jamais repris de la déclaration ; confirmation refusée si montant < attendu, si la demande n'a pas été déclarée, ou si la référence est déjà confirmée (index unique `lower(reference)` en base).
- Taux EUR→GNF figé à la création de la demande ; ligne verrouillée (`FOR UPDATE`) contre la double confirmation concurrente.
- Preuves : bucket privé `payment-proofs` (5 Mo, JPG/PNG/WebP/PDF), dépôt uniquement dans `<id de la demande>/…` par l'entreprise propriétaire tant que la demande n'est pas close, lecture entreprise propriétaire + fondateur, ni modification ni suppression.
- Entreprise : 10 demandes/jour maximum ; validations de format (référence, montant, date, numéro) ; texte du fondateur et de l'entreprise échappé à l'affichage.
- Le statut « suspect » est présenté à l'entreprise comme « vérification en cours » et ne génère aucune notification.
- Limite : la réception de l'argent n'est pas vérifiable par le système (aucune API) ; elle repose sur le contrôle du fondateur dans son application Orange Money. 27 vérifications dans `tests/31-orange-manual.sql`, 30 dans `tests/orange-ui.test.py`.

## Addendum — pays/villes, textes légaux, Guardian (scripts 31-33)
- Pays/villes : tables sans accès direct ; lecture via fonctions ; trigger `profiles_geo_check` refuse pays inconnu ou ville hors pays ; gestion réservée au fondateur.
- Textes légaux : version publiée immuable (trigger), acceptation tracée (utilisateur, version, date), seule la version en vigueur est acceptable, brouillon unique par type, publication réservée au fondateur avec résumé obligatoire.
- Guardian : exécution isolée et journalisée, alertes dédupliquées, aucune écriture sur les textes. Tests : `tests/32-geo.sql`, `tests/33-legal.sql`, `geo-ui.test.py`, `legal-ui.test.py`.

## Addendum — scripts 34-35
- Publication légale : serveur refuse sans analyse du texte exact ou sans confirmation explicite en cas de critique ; versions publiées immuables ; acceptations avec référence + empreinte.
- Paiements : listes devises/pays validées côté serveur (`_pm_clean_list`), refus à la création Stripe/PayPal/Orange hors pays ; `/api/payment-test` vérifie la session fondateur côté base, limité à 6/min, ne renvoie jamais de clé. Tests : `tests/34*`, `tests/35-payment-config.sql`.
