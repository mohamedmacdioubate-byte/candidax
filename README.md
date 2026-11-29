# CANDIDAX

Plateforme intelligente de recrutement : dépôt et tri de CV par points, pipeline de recrutement (Kanban), tests candidats, IA (matching, chatbot, extraction de CV), vivier de talents, profils publics partageables, et espace fondateur pour piloter les forfaits, l'IA et les vérifications.

Application statique (HTML/CSS/JS, un seul fichier par page), pensée pour être déployée sur **Vercel**, avec **Supabase** comme base de données et système d'authentification.

---

## 1. Structure du projet

| Fichier | Rôle |
|---|---|
| `index.html` | Page d'accueil publique (présentation, tarifs) |
| `app.html` | L'application entière (connexion, espace candidat, espace entreprise, espace fondateur) |
| `supabase-schema-10-apply.sql` | Offres, candidatures et CV partagés (Candidax Apply) — **à exécuter**, voir §Candidax Apply |
| `api/ai.js` | Fonction serverless Vercel — relaie les appels vers Anthropic/OpenAI sans exposer la clé API au navigateur |
| `sw.js` | Service Worker — permet l'installation en PWA et l'usage hors ligne |
| `manifest.json` | Métadonnées de l'application installable |
| `vercel.json` | Configuration des en-têtes HTTP |
| `supabase-schema*.sql` | Scripts de création/mise à jour de la base de données (voir §3) |
| `GUIDE-IA.md` | Notes détaillées sur la configuration de l'IA |

---

## 2. Déploiement sur Vercel

1. Dépose l'ensemble des fichiers de ce dossier à la racine de votre projet Vercel (pas de sous-dossier autour — `index.html` et `app.html` doivent être directement à la racine).
2. Déploie (import GitHub ou glisser-déposer).
3. Vérifiez que `https://votre-domaine.vercel.app/` et `.../app.html` s'ouvrent correctement.

---

## 3. Base de données Supabase

Créez un projet sur [supabase.com](https://supabase.com), puis dans **SQL Editor → New query**, exécute **les 9 scripts ci-dessous, dans cet ordre exact** (un script à la fois, `Run`, attendre "Success" avant de passer au suivant) :

1. `supabase-schema.sql` — tables de base (profils, offres, candidatures, paiements)
2. `supabase-schema-2-contact.sql` — moyen de contact du candidat
3. `supabase-schema-3-location.sql` — pays / ville / téléphone
4. `supabase-schema-4-orgs.sql` — organisations multi-utilisateurs (équipe, codes d'invitation)
5. `supabase-schema-5-passport.sql` — Candidate Passport (profil public partageable)
6. `supabase-schema-6-verified-photos.sql` — photos de profil (Storage) + Candidax Verified
7. `supabase-schema-7-founder-auth.sql` — authentification fondateur sécurisée
8. `supabase-schema-8-language.sql` — langue préférée (choisie selon le pays à l'inscription, modifiable ensuite)
9. `supabase-schema-9-dual-role.sql` — comptes candidat + entreprise fusionnés (même email, double rôle)

### Connecter l'app à ce projet

Dans `app.html`, repère les lignes (recherche `SUPABASE_URL`) :

```js
var SUPABASE_URL = 'https://xxxxxxxxxxxx.supabase.co';
var SUPABASE_ANON_KEY = 'eyJ...';
```

Remplace-les par les valeurs de **Project Settings → API** de votre projet Supabase (**Project URL** et clé **anon public**).

### Authentification

Dans **Authentication → URL Configuration**, mettez votre vrai domaine (pas `localhost`) :

- **Site URL** : `https://votre-domaine.vercel.app`
- **Redirect URLs** : `https://votre-domaine.vercel.app/**`

Sinon les liens de confirmation d'inscription par email pointeront vers `localhost` et ne fonctionneront pas.

---

## 4. Créer le compte fondateur

Le mot de passe fondateur n'est plus un simple mot de passe local : c'est un vrai compte CANDIDAX, marqué comme fondateur en base.

1. Inscrivez-vous normalement sur le site (rôle Entreprise ou Candidat, peu importe) avec l'email que vous voulez utiliser comme fondateur.
2. Dans Supabase → SQL Editor, exécute (en remplaçant l'email) :
   ```sql
   update profiles set is_founder = true where email = 'votre-email@exemple.com';
   ```
3. Sur le site, cliquez sur le point discret en bas à droite de la page de connexion, entrez cet email et son mot de passe.

---

## 5. Activer l'IA (optionnel)

Dans l'espace fondateur → **⚙️ Paramètres → Configuration IA** :

1. Choisissez un fournisseur (Anthropic ou OpenAI).
2. Collez votre clé API (`console.anthropic.com` ou `platform.openai.com/api-keys`).
3. Cliquez sur **🧪 Tester la connexion**, puis **💾 Enregistrer**.
4. Dans **🧩 Forfaits & Fonctionnalités**, coche les fonctionnalités IA (Suggestions, Analyse CV, Chatbot, Ask Candidax) pour les forfaits qui doivent en bénéficier.

Sans clé API valide et sans crédit sur le compte Anthropic/OpenAI, les fonctionnalités IA restent invisibles pour les entreprises (pas d'erreur affichée, juste masquées).

Voir `GUIDE-IA.md` pour plus de détails.

---

## 6. Configurer le paiement

Dans l'espace fondateur → **💰 Paiement (Stripe/PayPal)** :

- Choisissez Stripe ou PayPal comme moyen actif.
- Collez les liens de paiement pour chaque forfait (Starter, Pro, Premium).
- Règle la durée de l'essai gratuit et la durée des abonnements.

---

## 7. Mode hors ligne / installation

Le site est installable comme une application (bouton "Installer" visible sur la page d'accueil et dans l'application) et reste consultable hors ligne une fois visité en ligne au moins une fois. La connexion (authentification) nécessite toujours une connexion internet.

---

## Design system, responsive et animations

Un design system commun (variables CSS, boutons, cartes, modales, mouvements) est intégré à `app.html` et `index.html` (blocs `CDX-UI`). La page `/brand.html` documente la charte (logo, couleurs, typographies, mouvement, points de rupture).

- **Mobile/Android (≤ 860 px)** : menu en tiroir, barre d'onglets en bas, modales en feuille du bas, kanban à défilement accroché, champs en 16 px (pas de zoom automatique).
- **PC** : barre latérale, cartes en relief avec inclinaison 3D au survol, scène 3D sur la page d'accueil.
- Les animations respectent « réduire les animations » du système, et les effets 3D sont coupés sur écrans tactiles.
- **Mode sombre** : bouton ☀️/🌙 (connexion, barre du haut sur mobile, barre latérale sur PC). Suit le thème du téléphone par défaut ; le choix est mémorisé.
- **Flèches de retour** : bouton rond avec vraie flèche animée, bien visible, collant en haut sur mobile (zone tactile 44 px), accessible au clavier, et glissement depuis le bord gauche de l'écran pour revenir en arrière.
- **Décor 3D** : cubes, anneaux et sphères translucides qui tournent derrière tous les écrans, avec parallaxe souris / inclinaison du téléphone / défilement. Composition et couleurs différentes pour chaque écran. Désactivé automatiquement sur appareils faibles (≤ 2 cœurs / 2 Go) et avec « réduire les animations ».
- Fichiers ajoutés à déployer : `favicon.svg`, `og-image.png`, `brand.html`. Le cache hors ligne passe en `candidax-v4`.

---

## Candidax CV Screening (scoring pondéré explicable)

Activé par le fondateur via l'option « Scoring pondéré / rapports » de chaque forfait (Pro et Premium par défaut).

- **Lecture des CV** : texte extrait des PDF/Word (déjà en place), puis profil détecté : années d'expérience (mentions et périodes datées, sans jamais utiliser l'âge), niveau de formation, langues, compétences (dictionnaire).
- **Offre → ⚖️ Scoring pondéré** : poids modifiables (défaut 35 % compétences, 25 % expérience, 20 % formation, 10 % langues, 10 % autres), expérience minimale, niveau demandé, langues exigées, autres mots-clés. Un critère non renseigné est ignoré et les autres sont rééquilibrés.
- **Pipeline** : score /100 sur chaque carte, tri par score, recherche (nom, compétence, texte), filtre par score minimum, filtre « doublons » (même e-mail, même téléphone ou CV quasi identique).
- **📊 Rapport d'analyse** par candidat : détail point par point, profil extrait, avertissement de doublon, impression / PDF.
- **Équité** : seuls des critères professionnels sont évalués ; le classement est une aide à la décision, la décision finale reste humaine.

Limites : l'extraction est basée sur des règles (français/anglais) ; un CV scanné sans texte, ou une mise en page inhabituelle, peut donner un profil incomplet. Le recruteur peut toujours ouvrir le PDF.

---

## Candidax Apply (liens, QR codes, candidatures partagées)

1. Exécutez `supabase-schema-10-apply.sql` dans Supabase > SQL Editor (crée `job_offers`, `offer_data`, `job_applications`, le bucket privé `cvs` et toutes les règles RLS).
2. Entreprise → **Mes offres** → **🔗 Lien & QR** : lien unique, QR code (téléchargeable), partage, statut de campagne (active / suspendue / fermée), date limite, couleur de la page.
3. Le candidat ouvre le lien (sans compte) : nom, e-mail, téléphone, formation, expérience, compétences, **CV PDF (5 Mo max, vérifié)**, lettre facultative, consentement. Il reçoit un numéro de dossier `CDX-…`.
4. La candidature arrive chez l'entreprise (récupération à la connexion puis toutes les 45 s), avec la source (🔗 lien / 📱 QR / 🌐 plateforme), le numéro et le bouton **📄 CV PDF** (lien signé de 5 min).

Sécurité : une entreprise ne lit que les candidatures de ses offres (RLS) ; un même e-mail ne peut postuler qu'une fois par offre ; le dépôt est refusé si la campagne est suspendue, fermée ou expirée ; les CV ne sont lisibles que par l'organisation propriétaire.

Limites actuelles : pas d'e-mail de confirmation automatique (le numéro est affiché à l'écran) ; en cas de modification de la même offre sur deux appareils, la dernière sauvegarde l'emporte ; la page publique est en français.

---

## 8. Appels audio / vidéo et partage par lien / QR code

Depuis le pipeline, une entreprise peut lancer un **entretien vidéo** ou un **appel vocal** avec un candidat (bouton sur sa carte). Un lien (`/app.html?call=...`) et un **QR code** sont générés : l'entreprise les copie ou les partage, et le candidat rejoint **sans créer de compte**. Pendant l'appel : micro, caméra, raccrocher.

- Technique : WebRTC (pair à pair) ; la mise en relation passe par Supabase Realtime (à garder activé — par défaut oui). Aucun SQL à exécuter.
- Fonctionnalité pilotée par le fondateur : interrupteur « Entretiens audio/vidéo » dans Fondateur → Fonctionnalités par forfait.
- **Limite** : seul un serveur STUN public est utilisé (pas de TURN). Sur certains réseaux d'entreprise ou 4G très restrictifs, l'appel peut ne pas se connecter. Pour une fiabilité maximale, ajoutez un service TURN (Twilio, Metered, coturn) dans `joinCallRoom`.
- Pas d'enregistrement ni de chat vidéo de groupe (appels à 2).

---

## 9. Limites connues de cette version

- **Emails automatiques et calendrier** (confirmation de candidature, relances, Google Calendar/Zoom) ne sont pas branchés : ça demande un service externe (SMTP/Resend, OAuth Google/Microsoft) que vous n'avez pas encore configuré.
- **Retirer un membre d'une équipe** n'est pas encore possible (seulement inviter/lister).
- Le modèle de confiance de l'espace fondateur reste volontairement simple à ce stade (voir les commentaires dans `supabase-schema-7-founder-auth.sql`).

## 🔐 Sécurité (script 11)

1. Dans Supabase → SQL Editor, lancez dans l'ordre les scripts 1 à 10, puis **`supabase-schema-11-security.sql`**.
2. Ce script : verrouille les profils (RLS + colonnes publiques seulement), empêche l'auto-promotion de rôle ou d'organisation, protège les codes d'invitation, limite les candidatures (25/min/offre), ajoute le journal d'audit (lecture fondateur) et les fonctions RGPD (export, suppression, purge).
3. **Vercel → Settings → Environment Variables** : ajoutez `ANTHROPIC_API_KEY` (et/ou `OPENAI_API_KEY`). `/api/ai` exige désormais une session connectée, limite à 20 requêtes/min/utilisateur, 2000 tokens et 60 000 caractères. Seul le fondateur peut fournir sa propre clé depuis les Paramètres. Optionnel : `ALLOWED_ORIGINS` (liste d'origines séparées par des virgules).
4. `vercel.json` ajoute CSP, HSTS, nosniff, Referrer-Policy et Permissions-Policy (caméra/micro autorisés pour les appels).
5. Dans l'app : Journal d'audit (fondateur), « Confidentialité & données » (export, suppression de compte, purge de rétention).

Limite connue : l'état des abonnements est encore stocké côté navigateur ; il ne sera inviolable qu'avec des paiements vérifiés côté serveur.

## 💳 Abonnements côté serveur (script 12)

Lancez **`supabase-schema-12-subscriptions.sql`** après le script 11. Les abonnements sont alors stockés dans Supabase : seul le fondateur peut activer, renouveler ou révoquer (page Abonnements), et une entreprise ne peut démarrer qu'**un seul essai de 7 jours** (durée fixée côté serveur).

⚠️ Après le script 12, les anciens abonnements (stockés dans le navigateur) ne comptent plus : réactivez vos clients payants depuis Fondateur → Abonnements.
Limite restante : le paiement Stripe/PayPal reste confirmé à la main par le fondateur ; les fonctions réservées à un forfait sont bloquées dans l'interface, mais pas encore par la base de données.

## 🛠️ Administration fondateur (script 13)

Lancez **`supabase-schema-13-founder-admin.sql`** après le script 12. Dans Fondateur → Entreprises / Candidats, chaque compte a des boutons **Suspendre / Réactiver** (connexion réellement bloquée côté Supabase Auth) et **Supprimer** (profil, offres, candidatures et CV effacés après saisie de « SUPPRIMER »). Le tableau de bord affiche désormais les chiffres exacts du serveur. Un compte suspendu reste connecté jusqu'à l'expiration de son jeton (au plus environ 1 heure), puis ne peut plus se reconnecter.

## 🔎 Talent Sourcing

Menu **Sourcing** (forfaits avec vivier de talents) : recherche de profils publics via SerpAPI (LinkedIn, GitHub, Behance, Malt ou tout le web). Dans Vercel → Environment Variables, ajoutez `SERPAPI_KEY` (clé gratuite sur serpapi.com), puis redéployez. La recherche exige une session entreprise, est limitée à 10 requêtes par minute et par utilisateur, et la clé reste côté serveur. Informez les personnes contactées de l'origine de leurs données (RGPD, art. 14).

## ⚙️ Paramètres

La déconnexion, le thème, la langue, le changement de rôle et la confidentialité (export, suppression du compte) sont dans **⚙️ Paramètres** pour les trois types de compte. Le bouton n'est plus en bas du menu.

## 🌍 Traduction complète de l'application (script 14)

Lancez **`supabase-schema-14-directory-i18n.sql`** après le script 13. Quand un utilisateur choisit une langue dans ⚙️ Paramètres, tous les textes de l'interface sont traduits (anglais, chinois, italien, allemand, japonais, coréen). Seuls les textes écrits dans le code sont traduits : les noms, CV, offres et messages des utilisateurs ne sont **jamais** envoyés à l'IA.
- La traduction utilise l'IA configurée (variable Vercel `ANTHROPIC_API_KEY` ou `OPENAI_API_KEY`). Chaque appareil garde les traductions en mémoire.
- **Fondateur → Paramètres → « Traductions de l'interface »** : choisissez une langue et cliquez sur « Traduire et partager ». Les traductions sont alors disponibles instantanément pour tous les utilisateurs, sans appel IA. Refaites-le après une mise à jour qui ajoute des textes.

## 🔄 Mobile et PC identiques

Les données (comptes, offres, candidatures, abonnements) viennent du serveur. Si un téléphone affiche une ancienne version, ouvrez ⚙️ Paramètres → **Forcer la mise à jour**. L'application se recharge d'elle-même quand une nouvelle version est publiée.

## 📋 Listes

Entreprises, candidats et abonnements s'affichent en cartes avec recherche, tri et filtres (sans abonnement, en essai, abonnées, suspendues…). Le fondateur voit toutes les entreprises inscrites, même sans abonnement. Sur mobile, tous les tableaux de l'application deviennent des cartes lisibles.

---

## 💳 Paiement automatique par carte (Stripe) — script 15

Les entreprises paient par carte directement dans CANDIDAX : essai gratuit de 7 jours, puis prélèvement mensuel automatique. L'abonnement est mis à jour **par le serveur** (webhook Stripe), jamais par le navigateur. Les anciens liens de paiement restent un repli si Stripe n'est pas configuré.

### Mise en place (une seule fois)
1. **Supabase → SQL Editor** : exécutez `supabase-schema-15-stripe-errors.sql`.
2. **Stripe (stripe.com)** — activez le mode test d'abord :
   - Produits → créez **Starter** et **Pro** avec un prix **mensuel récurrent** ; notez les identifiants de prix (`price_…`).
   - Paramètres → Portail client → activez-le (annulation, changement de carte, factures).
   - Développeurs → Webhooks → *Ajouter un point de terminaison* : URL `https://VOTRE-SITE.vercel.app/api/stripe-webhook`, événements : `checkout.session.completed`, `customer.subscription.created`, `customer.subscription.updated`, `customer.subscription.deleted`. Copiez la **clé de signature** (`whsec_…`).
3. **Vercel → Settings → Environment Variables** (puis redéployez) :

| Variable | Valeur |
|---|---|
| `STRIPE_SECRET_KEY` | clé secrète Stripe (`sk_test_…` puis `sk_live_…`) |
| `STRIPE_WEBHOOK_SECRET` | `whsec_…` du webhook |
| `STRIPE_PRICE_STARTER` | `price_…` du forfait Starter |
| `STRIPE_PRICE_PRO` | `price_…` du forfait Pro |
| `SUPABASE_SERVICE_ROLE_KEY` | Supabase → Settings → API → *service_role* (**secrète**, ne jamais la mettre dans le code) |
| `STRIPE_TRIAL_DAYS` | optionnel, 7 par défaut |

### Fonctionnement
- `api/stripe-checkout.js` : crée la page de paiement Stripe (un essai gratuit seulement par organisation).
- `api/stripe-webhook.js` : vérifie la signature, relit l'abonnement chez Stripe, puis appelle `stripe_apply_subscription` (réservée à la clé service_role).
- `api/stripe-portal.js` : bouton « Gérer mon abonnement » (carte, factures, annulation).
- Après paiement, l'app attend la confirmation du webhook et ouvre l'espace entreprise.
- Statuts : essai Stripe → *trial* ; payé ou impayé en cours de relance → *active* jusqu'à la fin de période ; annulé/expiré → *revoked*.
- Forfait **Premium** : toujours sur devis (contact fondateur).

## 🛡️ Agent de suivi des erreurs — script 15

Chaque navigateur surveille les erreurs JavaScript, les promesses rejetées et les erreurs serveur `/api/*` (5xx). Données personnelles retirées (e-mails, jetons, nombres longs), 1 signalement par erreur et par session.

**Réparations automatiques** (sûres, 3 max par minute, sans boucle) : données locales corrompues → `normalizeData()` + rechargement de la vue ; session expirée → renouvellement du jeton ; réseau coupé → nouvelle synchronisation ; fichiers périmés → mise à jour forcée (une fois).

**Espace fondateur → 🛡️ Agent de suivi** : erreurs regroupées (compteur, version, page), statut *à traiter / réparée automatiquement / résolue / ignorée*, bouton **Analyser avec l'IA** (cause probable, gravité, correctif conseillé) — nécessite la clé IA configurée dans Paramètres.

Limite honnête : l'agent répare l'état de l'application chez l'utilisateur ; il ne réécrit pas le code. Un vrai bug de code est signalé et diagnostiqué, puis corrigé par vous (ou par moi) et redéployé.

---

## 🅿️ Paiement automatique PayPal + 🤖 Agents — script 16

### PayPal (abonnement automatique)
1. **Supabase** : exécutez `supabase-schema-16-paypal-agents.sql` (après le 15).
2. **PayPal Developer (developer.paypal.com)** — commencez en *Sandbox* :
   - Apps & Credentials → créez une app → copiez *Client ID* et *Secret*.
   - Produits d'abonnement : créez deux **plans** mensuels, Starter et Pro, avec un **cycle d'essai gratuit de 7 jours** puis le cycle payant. Notez les identifiants `P-…`.
   - Webhooks → URL `https://VOTRE-SITE.vercel.app/api/paypal-webhook`, événements : `BILLING.SUBSCRIPTION.ACTIVATED`, `.UPDATED`, `.CANCELLED`, `.SUSPENDED`, `.EXPIRED`, `.PAYMENT.FAILED`, `PAYMENT.SALE.COMPLETED`. Notez le *Webhook ID*.
3. **Vercel** (puis redéployer) : `PAYPAL_CLIENT_ID`, `PAYPAL_CLIENT_SECRET`, `PAYPAL_WEBHOOK_ID`, `PAYPAL_PLAN_STARTER`, `PAYPAL_PLAN_PRO`, et `PAYPAL_ENV=sandbox` pour les tests (à retirer en production).

Fonctionnement : même principe que Stripe — l'abonnement n'est écrit que par le webhook, après relecture chez PayPal. L'entreprise peut annuler depuis « Mon abonnement » (accès gardé jusqu'à la fin de la période payée).

### Les agents (page fondateur « 🤖 Agents »)
| Agent | Où il vit | Ce qu'il fait |
|---|---|---|
| 💰 **Facturation** | Serveur (SQL + cron) + bannière côté entreprise + panneau fondateur | Rappels automatiques 7, 3 et 1 jours avant la fin d'un essai ou d'un abonnement manuel/annulé, alerte de paiement échoué, revenu mensuel estimé, bouton « Envoyer un rappel » |
| 🔎 **Modération** | Serveur (règles SQL, sans coût IA) + panneau fondateur | Repère les offres-arnaques (frais demandés, documents sensibles, Western Union/crypto, gains irréalistes, contact WhatsApp seul…). Vous choisissez : mettre en pause ou « offre légitime » |
| 🧪 **Qualité des offres** | Navigateur (IA) dans « Nouvelle offre » | Note l'offre sur 100, repère le flou et les formulations discriminatoires, propose une version améliorée |
| 🩺 **Santé** | `api/health.js` + panneau fondateur | Feux verts/rouges : base de données, IA, SerpAPI, Stripe, PayPal, cron, avec temps de réponse |
| 🛡️ **Suivi des erreurs** | Navigateur + panneau fondateur | (script 15) voir plus haut |

**Exécution quotidienne** : `vercel.json` déclenche `/api/agents-cron` chaque jour à 7 h UTC. Ajoutez `CRON_SECRET` (une longue valeur aléatoire) dans Vercel. Le bouton « Exécuter les agents maintenant » fait la même chose à la demande.

---

## 📈 Agent Analyste — rapport hebdomadaire — script 17

Chaque **lundi à 7 h (UTC)**, l'agent analyse toute l'application et vous prévient :
- **Chiffres** (7 derniers jours comparés aux 7 précédents) : nouvelles entreprises et candidats, offres, candidatures, abonnements (actifs, essais, perdus, impayés, échéances), erreurs, offres suspectes.
- **Signaux d'activation** : entreprises inscrites depuis 14 jours sans aucune offre, offres actives sans candidature, vérifications d'identité en attente.
- **Rapport rédigé** : avec une clé IA serveur (`ANTHROPIC_API_KEY` ou `OPENAI_API_KEY`), l'IA rédige « ce qui va bien / ce qui inquiète / 3 actions prioritaires » ; le rapport chiffré, calculé sans IA, est toujours ajouté. Sans clé IA, vous recevez uniquement le rapport chiffré.
- **Alerte** : bannière « 📈 Votre rapport hebdomadaire est prêt » dans l'app fondateur, rapport conservé dans **🤖 Agents → 📈 Agent Analyste** (12 dernières semaines), bouton « Générer le rapport maintenant ».
- **E-mail (optionnel)** : ajoutez `RESEND_API_KEY` (compte gratuit sur resend.com), `FOUNDER_EMAIL` et éventuellement `RESEND_FROM` dans Vercel.

Mise en place : exécutez `supabase-schema-17-weekly-analyst.sql` ; `CRON_SECRET` et `SUPABASE_SERVICE_ROLE_KEY` doivent déjà être dans Vercel (voir script 15/16). Le cron est déclaré dans `vercel.json`.

---

## 🎛️ Étape A — Forfaits, fonctionnalités, quotas et exceptions pilotés par le fondateur — script 18

**Avant** : la configuration des forfaits était enregistrée dans le navigateur du fondateur (donc non partagée) et les blocages n'étaient que visuels.
**Maintenant** : tout est en base de données et **vérifié par le serveur**.

### Mise en place
1. Supabase → SQL Editor : exécutez `supabase-schema-18-plans-features.sql` (après le 17). Il reprend exactement vos forfaits et fonctionnalités actuels (Starter 50 €, Pro 150 €, Premium sur devis).
2. Vercel : `SUPABASE_SERVICE_ROLE_KEY` doit être présente (journal de consommation IA). Poussez le code avec GitHub Desktop.

### Super Admin → 🧩 Forfaits & Fonctionnalités
- **Matrice** forfaits × fonctionnalités : cochez pour inclure, saisissez un nombre pour un quota (−1 = illimité). Enregistrement immédiat.
- **Forfaits** : créer, renommer, prix, devise, mensuel/annuel, jours d'essai, « sur devis », actif/inactif, identifiants Stripe (`price_…`) et PayPal (`P-…`) par forfait, suppression (refusée s'il a des abonnés), **historique des versions**.
- **Exceptions par entreprise** : accorder, retirer ou ajuster un quota, avec date de fin et note ; prioritaires sur le forfait ; révocables ; tracées dans le journal d'audit.
- **Consommation IA** du mois par entreprise (requêtes, jetons) ; coût en dollars si vous saisissez les tarifs de votre fournisseur.
- Les nouveaux forfaits apparaissent automatiquement sur la page de paiement des entreprises.

### Ce que le serveur impose
| Règle | Où |
|---|---|
| Quota d'offres actives et abonnement requis pour publier | trigger `job_offers` (base de données) |
| Fonctionnalité IA incluse dans le forfait + plafond mensuel de requêtes IA (`aiRequests`) | `api/ai.js` → `use_ai()` |
| Une entreprise ne peut appeler l'IA qu'avec une fonction identifiée ; l'extraction de CV est bridée (20/h, 800 jetons) | `api/ai.js` |
| Essai gratuit uniquement sur un forfait public (plus de Premium gratuit), durée fixée par le fondateur | `start_my_trial` |
| Droits d'une entreprise = abonnement → forfait → exceptions | `_entitlement()` / `my_entitlements()` |

### Limites connues
- Seules les fonctionnalités **réellement présentes** dans l'application figurent au catalogue (offres, CV, IA, vivier, anonyme, automatisations, entretiens vidéo, statistiques…). Les nouvelles fonctionnalités des étapes suivantes s'y ajouteront en même temps que leur code.
- Le plafond mensuel « CV analysés » (`cvLimit`) est affiché et configurable, mais n'est pas encore imposé par le serveur (les CV sont analysés dans le navigateur).
- Les « options en supplément » ne sont pas encore facturables séparément.
- Tests : `tests/18-permissions-quotas.sql` (base de test uniquement) et `tests/ai-enforcement.test.mjs`.

### ⚠️ Sécurité
Un mot de passe en clair (`pass`) figurait dans le code public de `app.html` (valeur par défaut inutilisée). Il a été supprimé. **S'il correspond à un de vos mots de passe réels, changez-le.**

## 👥 Étape B — Cœur métier RH — script 19

### Mise en place
Dans Supabase → SQL Editor : exécutez `supabase-schema-19-hr-core.sql` **après** le script 18, puis déployez le code (commit + Push origin).

### Ce qui est ajouté
- **✅ Tâches** (partagées par l'équipe, échéance, offre liée, retard signalé).
- **🎤 Questions d'entretien** : bibliothèque par catégorie + génération IA (comptée dans le quota IA `aiInterviewQuestions`) ; vous choisissez celles à conserver. Le prompt interdit les questions discriminatoires.
- **Statistiques** : Time to Hire, Time to Fill, taux d'embauche/refus, comparaison 30 j vs 30 j précédents, durée par étape, performance par source, activité par recruteur (enregistrée seulement à partir de cette version).
- **Doublons potentiels** (même e-mail, téléphone ou nom) : à vérifier à la main, jamais fusionnés ni refusés automatiquement ; « Ce n'est pas un doublon » est mémorisé dans le navigateur.
- **Exports** CSV (Excel) des candidats et des indicateurs, impression/PDF.

### Contrôle fondateur
Nouvelles fonctionnalités dans la matrice Forfaits : `tasks` (tous les forfaits), `interviewLibrary`, `aiInterviewQuestions`, `duplicateDetection`, `hrExports` (Pro et plus par défaut). Les droits sont imposés par la base (RLS), pas seulement par l'interface.

### Limites connues
CRM/segments et formulaires de candidature personnalisés ne sont pas inclus (reportés). Cost per Hire et qualité d'embauche exigent des données non saisies : non affichés plutôt qu'inventés. Les exports et doublons sont calculés dans le navigateur à partir des offres chargées.

## 🔌 Étape C — Intégrations : API publique, webhooks, règles — script 20

### Mise en place
1. Supabase → SQL Editor : exécutez `supabase-schema-20-integrations.sql` (après 18 et 19).
2. Déployez (commit + Push origin). Aucune nouvelle variable obligatoire ; `CRON_SECRET` (déjà utilisée) sert aussi à l'envoi quotidien des webhooks.

### Contrôle fondateur
Trois fonctionnalités dans la matrice Forfaits : `publicApi`, `webhooks`, `workflowRules` (Pro et plus par défaut). Droit retiré = clé refusée (403), plus d'envoi, plus de création de règle.

### Page « 🔌 Intégrations » (entreprise)
- **Clés API** : créées côté serveur, affichées une seule fois, seul le hachage SHA-256 est stocké ; 5 clés actives max ; révocables. Endpoints : `GET /api/v1/offers`, `GET /api/v1/applications?offer=&since=&limit=&offset=`. Lecture seule, 60 requêtes/minute/clé, CV et lettres non exposés.
- **Webhooks** : https obligatoire, signature `X-Candidax-Signature` (HMAC-SHA256 de `timestamp.corps`), 5 tentatives avec délai croissant, journal des envois, bouton test. Évènements : `application.created`, `candidate.stage_changed`, `automation.triggered`. Protection SSRF (adresses privées/internes refusées, y compris après résolution DNS, redirections non suivies).
- **Règles d'automatisation** : « quand une candidature arrive (score ≥ N) ou qu'un candidat change d'étape → créer une tâche / émettre un webhook ».

### Limites connues
- Les règles et les évènements de changement d'étape s'exécutent dans le navigateur d'un recruteur connecté (les étapes sont stockées côté application). Les tâches sont dédoublonnées entre navigateurs ; pas de rattrapage sur les candidatures antérieures à la règle.
- Une candidature déposée pendant que personne n'est connecté déclenche son webhook au plus tard au passage quotidien (cron 7 h UTC), sinon dans les minutes suivant l'ouverture de CANDIDAX.
- L'API n'écrit rien (pas de création/modification) pour l'instant ; pas de modèle « workflow visuel » à étapes multiples.
- Les tests `tests/20-integrations.sql` et `tests/integrations.test.mjs` sont à lancer sur une base de test uniquement.

## 🌍 Étape D — Espagnol, portugais, arabe (RTL) et devises — script 21

### Mise en place
Supabase → SQL Editor : exécutez `supabase-schema-21-languages.sql` (après le script 14), puis déployez. Sans ce script, choisir une de ces langues dans les Paramètres échouerait à l'enregistrement.

### Ce qui est ajouté
- **Langues** : Español, Português, العربية — menu, écrans de connexion/inscription et libellés principaux sont écrits ; le reste de l'interface est traduit comme pour les autres langues (IA à la demande, ou traductions partagées).
- **Arabe de droite à gauche** : la page passe en `dir="rtl"` (menu à droite, tiroir mobile côté droit, flèches inversées, champs e-mail/téléphone/mot de passe restent en écriture gauche→droite).
- **Fondateur** : Paramètres → « Traductions de l'interface » propose les 3 nouvelles langues. Lancez « Traduire et partager » pour chacune afin que vos utilisateurs n'attendent plus.
- **Devises** : prix des forfaits formatés selon la langue (`Intl`), devise au choix par forfait (liste de suggestions : EUR, USD, GBP, GNF, XOF, XAF, MAD…).

### Limites connues
- Les traductions es/pt/ar de l'interface sont générées par IA : faites relire par un locuteur natif, surtout l'arabe, avant de les promouvoir.
- Le paiement reste dans la devise du prix Stripe / du plan PayPal configurés : PayPal ne gère pas toutes les devises (ex. GNF non pris en charge) ; vérifiez que la devise du forfait est acceptée par votre moyen de paiement.
- Les listes de pays d'inscription n'ont pas été étendues (Espagne, Brésil, Maroc…) ; les e-mails et PDF envoyés restent en français.

## 🔒 Relecture de sécurité — script 22
Exécutez `supabase-schema-22-hardening.sql` en dernier (après 21), puis lisez **`SECURITY-AUDIT.md`** : résultats, corrections, risques restants et liste de contrôle avant lancement (réglages Supabase Auth, MFA du compte fondateur, CAPTCHA, variables Vercel).

## 🧠 AI Hub gratuit — script 23

Toute l'IA de Candidax passe par une porte unique côté serveur (`api/_hub.js`, pilotée depuis **Fondateur → 🧠 AI Hub**). Fournisseurs : Google Gemini (principal), Groq (secondaire), Mistral (secours), OpenRouter (modèles `:free` uniquement), Ollama (modèles locaux, désactivé par défaut).

**Mise en route**
1. Supabase → SQL Editor : exécuter `supabase-schema-23-ai-hub.sql` (**avant** de déployer le code, sinon « AI Hub non initialisé »).
2. Vercel → Environment Variables : `AI_HUB_SECRET` (16 caractères aléatoires ou plus, ne jamais le changer ensuite : il chiffre les clés). Alternative sans stockage en base : `GEMINI_API_KEY`, `GROQ_API_KEY`, `MISTRAL_API_KEY`, `OPENROUTER_API_KEY`, `OLLAMA_BASE_URL`.
3. Redéployer, puis ouvrir 🧠 AI Hub, coller les clés (chiffrées AES-256-GCM, jamais ré-affichées), cliquer 🧪 Tester.

**Fonctionnement**
- Ordre : rôle (principal → secondaire → secours) puis priorité. Jusqu'à 3 fournisseurs essayés par requête ; sinon message générique aux utilisateurs, détails au fondateur seul.
- Plafonds jour / mois / minute par fournisseur (valeurs par défaut prudentes si 0). Au-delà : fournisseur sauté.
- Blocage automatique : quota jour (429) → jusqu'à 00:05 UTC ; limite de débit → `Retry-After` ; clé refusée (401/403) → 6 h ; crédit épuisé (402) → 24 h ; panne (5xx/réseau) → 2 min. Déblocage manuel possible.
- Mode « Payant autorisé » : jamais par défaut, exige la saisie « JE CONFIRME », tracé dans les évènements. En mode gratuit, OpenRouter refuse tout modèle non `:free`.
- Aucun code de recharge ou d'achat n'existe. Les clés Anthropic/OpenAI directes ne servent que pour le fondateur avec une clé saisie explicitement.

**Limites honnêtes**
- Les quotas gratuits réels des fournisseurs ne sont pas lisibles par API : Candidax compte lui-même ses appels et réagit aux refus 429/402. La vraie protection contre toute dépense : ne **pas** enregistrer de carte et désactiver la recharge automatique chez chaque fournisseur.
- Les compteurs « par minute » sont par instance serverless. Noms de modèles et quotas gratuits changent : ils sont modifiables dans la page.
- Ollama doit être joignable en https depuis Internet (adresses locales refusées).

## 🔑 Mot de passe oublié et changement de mot de passe

- **Écran de connexion** : lien « Mot de passe oublié ? » → e-mail de réinitialisation (Supabase Auth). Le message affiché est identique que le compte existe ou non.
- **Lien reçu par e-mail** : ouvre l'application sur un écran « Nouveau mot de passe » (8 caractères min., lettres et chiffres).
- **Paramètres → 🔑 Mot de passe** : changement avec re-saisie obligatoire du mot de passe actuel.
- **À faire une fois dans Supabase** : Authentication → URL Configuration → *Redirect URLs* doit contenir `https://candidax.vercel.app/**` (déjà le cas si l'étape ligne 63 est faite). Le modèle d'e-mail « Reset Password » (Authentication → Email Templates) peut être traduit en français. Sans SMTP personnalisé, Supabase limite fortement le nombre d'e-mails par heure : configurez un SMTP (Resend, Brevo…) avant le lancement.
- Aucun script SQL à exécuter.

## 📬 Résumé quotidien des candidatures par e-mail — script 24

- Supabase → SQL Editor : exécuter `supabase-schema-24-email-digest.sql` (après le 23).
- Vercel : `RESEND_API_KEY` (et idéalement `RESEND_FROM` avec un domaine vérifié chez Resend ; sans cela, Resend n'envoie qu'à votre propre adresse de test). Optionnel : `SITE_URL`.
- Chaque jour à 7 h UTC (cron `agents-cron` existant), chaque entreprise ayant reçu des candidatures reçoit **un** e-mail : total par offre, sans nom ni coordonnées de candidat. Aucun e-mail s'il n'y a rien de nouveau ; un comptes suspendu n'en reçoit pas.
- Interrupteur : Paramètres → 📬 Notifications par e-mail (réservé au propriétaire du compte). Activé par défaut.
- Ce n'est pas du temps réel : le résumé arrive au plus tard le lendemain matin. Les alertes dans l'application restent immédiates.
- Si Resend est en échec, l'envoi est retenté le lendemain (la date de dernier envoi n'est mise à jour qu'après succès, fenêtre maximale de 7 jours).

## 🧠🤖 Agent AI Hub et consommation par fonctionnalité — script 25

- Supabase → SQL Editor : exécuter `supabase-schema-25-agent-ai-hub.sql` (après 23 et 24). Il remplace `agents_daily_run` (même comportement + le nouvel agent).
- **Agent AI Hub** (cron quotidien 7 h UTC, ou bouton « Exécuter les agents maintenant ») : notification dans l'app pour le fondateur si un fournisseur est **bloqué**, atteint **80 % de son plafond du jour**, ou si **aucune IA n'est disponible**. Une alerte par fournisseur et par jour. Le bouton « Voir » ouvre 🧠 AI Hub.
- **🧠 AI Hub → Consommation par fonctionnalité (30 jours)** : requêtes et jetons par fonctionnalité (chatbot, analyse, CV…) et par fournisseur, à partir du journal existant (jamais le contenu des échanges).
- Limite : l'alerte est quotidienne ; pour la réactivité immédiate, regardez la page AI Hub (statut en direct) ou le journal d'évènements.

## 🩺 Agent Santé mis à jour
La carte « Assistant IA » affiche maintenant l'état de l'**AI Hub** (nombre de fournisseurs utilisables, présence de `AI_HUB_SECRET`) et une ligne « Résumé quotidien aux entreprises » (Resend). Les anciennes variables `ANTHROPIC_API_KEY` / `OPENAI_API_KEY` ne sont plus utilisées pour les utilisateurs.

## 🧪 Étape E — tests de compétences, comparaison, compétences, historique — script 26

Exécuter `supabase-schema-26-skill-tests-activity.sql` (après 25), puis commit + Push. Tout est piloté par le fondateur dans **Forfaits & Fonctionnalités** (nouvelles lignes au catalogue, activées par défaut à partir de Pro) :

| Fonctionnalité | Clé | Rôle |
|---|---|---|
| Tests de compétences | `skillTests` | active/désactive les tests par forfait ou par entreprise (exceptions) |
| Tests actifs (limite) | `skillTestsActive` | nombre maximum de tests actifs (5 par défaut en Pro) |
| Comparaison de profils | `profileComparison` | comparer 2 à 4 candidats, impression PDF |
| Détection des compétences | `skillDetection` | compétences repérées dans les CV (dictionnaire, sans IA) |
| Historique des activités | `activityLog` | journal des actions de l'entreprise |

- **Tests sécurisés** : l'entreprise crée un test par offre (fiche de l'offre → 🧪). Notation **par le serveur** ; les bonnes réponses ne sont jamais envoyées au navigateur du candidat ; un seul essai ; chronomètre vérifié côté serveur (hors délai = 0) ; test verrouillé dès qu'un candidat l'a passé. Le candidat passe le test depuis « Mes candidatures » : il faut un compte CANDIDAX (les candidatures anonymes par lien public ne peuvent pas le passer). L'ancien QCM simple reste disponible mais n'est pas sécurisé.
- **Comparaison** : bouton ⚖️ au-dessus du classement ; respecte le mode anonyme. La détection de compétences est indicative.
- **Historique** : menu 🕘 Historique (candidatures reçues, changements d'étape, offres, tests…). Aucune donnée personnelle de candidat dans les textes. Le fondateur consulte l'activité d'une entreprise dans la page Entreprises.
- Limite honnête : la comparaison et la détection sont contrôlées côté interface (elles ne traitent que les données déjà visibles par l'entreprise) ; les tests et l'historique sont contrôlés par le serveur.

## 📊⏱ Rapport par offre et suivi des performances — script 27

Exécuter `supabase-schema-27-reports-perf.sql` (après 26), puis commit + Push.
- **Rapport de recrutement** (fonctionnalité `offerReport`, activée à partir de Pro, modifiable dans Forfaits & Fonctionnalités) : bouton 📊 sur la fiche d'une offre → entonnoir, embauchés/refusés, ancienneté moyenne, 5 meilleurs profils, résultats du test sécurisé, compétences fréquentes ; impression / PDF. Respecte le mode anonyme.
- **Performances** (Fondateur → Agents → Agent Santé) : disponibilité, durée moyenne et p95 de chaque service sur 7 jours. Les mesures sont enregistrées à chaque ouverture de la page Agents et chaque jour à 7 h UTC (cron), conservées 30 jours. Plus vous ouvrez la page, plus les statistiques sont fines.

## ✅ Statut réel des agents — script 28
Exécuter `supabase-schema-28-agent-status.sql` (après 27). Chaque exécution d'agent (facturation, modération, alertes AI Hub, nettoyage, webhooks, résumé e-mail, performances, rapport hebdomadaire) est désormais **enregistrée** (réussite / échec / message d'erreur). Fondateur → Agents → « Statut réel des agents » affiche pour chacun : ✅ OK, ❌ échec (avec la cause), ⚠️ en retard (plus de 26 h, ou 8 jours pour le rapport), ⚪ jamais exécuté. Un agent en échec déclenche une notification (une par agent et par jour). Les agents SQL sont isolés : la panne de l'un ne bloque plus les autres.
Limite : si le cron ne se lance plus du tout, aucune alerte ne peut partir ; l'état « en retard » apparaît alors à l'ouverture de la page.

## 🔐 Founder et Business séparés, MFA obligatoire — script 29
Voir `LANCEMENT.md` (première connexion, récupération), `ARCHITECTURE-DUAL-APP.md` (ce qui est réellement séparé et ce qui ne l'est pas) et `SECURITY-AUDIT.md`. Exécuter `supabase-schema-29-founder-mfa.sql` après le 28, puis ouvrir `/founder`.
