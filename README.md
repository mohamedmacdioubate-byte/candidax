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
