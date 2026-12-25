# 🚀 CANDIDAX — Tout ce qu'il faut lancer (Supabase, Vercel, fournisseurs)

Je n'ai pu tester aucun de ces points sur votre vraie installation (Supabase, Vercel, Stripe, PayPal). Si un script SQL renvoie une erreur, copiez le message exact.

---

## 1. Supabase → SQL Editor
Pour chaque script : **New query** → coller tout le contenu du fichier → **Run**.
Ordre obligatoire. Un script déjà exécuté peut être relancé sans danger.

| # | Fichier |
|---|---|
| 1 | `supabase-schema.sql` |
| 2 | `supabase-schema-2-contact.sql` |
| 3 | `supabase-schema-3-location.sql` |
| 4 | `supabase-schema-4-orgs.sql` |
| 5 | `supabase-schema-5-passport.sql` |
| 6 | `supabase-schema-6-verified-photos.sql` |
| 7 | `supabase-schema-7-founder-auth.sql` |
| 8 | `supabase-schema-8-language.sql` |
| 9 | `supabase-schema-9-dual-role.sql` |
| 10 | `supabase-schema-10-apply.sql` |
| 11 | `supabase-schema-11-security.sql` |
| 12 | `supabase-schema-12-subscriptions.sql` |
| 13 | `supabase-schema-13-founder-admin.sql` |
| 14 | `supabase-schema-14-directory-i18n.sql` |
| 15 | `supabase-schema-15-stripe-errors.sql` |
| 16 | `supabase-schema-16-paypal-agents.sql` |
| 17 | `supabase-schema-17-weekly-analyst.sql` |
| 18 | `supabase-schema-18-plans-features.sql` |
| 19 | `supabase-schema-19-hr-core.sql` |
| 20 | `supabase-schema-20-integrations.sql` |
| 21 | `supabase-schema-21-languages.sql` |
| 22 | `supabase-schema-22-hardening.sql` |
| 23 | `supabase-schema-23-ai-hub.sql` |
| 24 | `supabase-schema-24-email-digest.sql` |
| 25 | `supabase-schema-25-agent-ai-hub.sql` |
| 26 | `supabase-schema-26-skill-tests-activity.sql` |
| 27 | `supabase-schema-27-reports-perf.sql` |
| 28 | `supabase-schema-28-agent-status.sql` |
| 29 | `supabase-schema-29-founder-mfa.sql` |
| 30 | `supabase-schema-30-orange-money-manual.sql` |
| 31 | `supabase-schema-31-geo.sql` |
| 32 | `supabase-schema-32-legal.sql` |
| 33 | `supabase-schema-33-conditions-guardian.sql` |
| 34 | `supabase-schema-34-legal-v2.sql` (4 documents à clauses, Guardian par analyse, tableau de bord, preuves d'acceptation) |
| 35 | `supabase-schema-35-payment-config.sql` (devises et pays par moyen de paiement) |
| 36 | `supabase-schema-36-feature-catalog.sql` (catalogue complet des fonctionnalités : équipe, lien de candidature, résumé e-mail ; badge « vérifié serveur / interface ») |
| 37 | `supabase-schema-37-activation.sql` (parcours de démarrage, mesure d'usage, tableau Activation & rétention) |
| 38 | `supabase-schema-38-billing-comms.sql` (rappels d'échéance, identité de facturation, reçus Orange Money) |
| 39 | `supabase-schema-39-careers.sql` (espace de recrutement public + candidats qui rejoignent l'entreprise) |
| 40 | `supabase-schema-40-offer-link-expiry.sql` (expiration du lien de chaque offre, choisie par l'entreprise) — **à exécuter AVANT de déployer** |
| 41 | `supabase-schema-41-growth.sql` (badge « Propulsé par CANDIDAX », bilan avant expiration, radar fondateur, parrainage) — **à exécuter AVANT de déployer** |
| 42 | `supabase-schema-42-plan-version-fix.sql` (corrige l’erreur « duplicate key … plan_versions ») |

**Si vous avez déjà exécuté 1 à 22 : faites seulement 23 à 33.**

### Créer votre compte fondateur (une fois)
1. Inscrivez-vous d'abord sur le site avec l'e-mail qui sera le vôtre.
2. Dans le SQL Editor, lancez :
```sql
update profiles set is_founder = true where email = 'votre-email@exemple.com';
```

---

## 2. Supabase → Authentication
- **URL Configuration** : Site URL = `https://candidax.vercel.app` ; Redirect URLs = `https://candidax.vercel.app/**` (nécessaire pour « mot de passe oublié »).
- **SMTP personnalisé** (Resend, Brevo…) : sans lui, Supabase limite fortement les e-mails de confirmation et de réinitialisation. À faire avant le lancement.
- **Email Templates** : traduire en français (facultatif).

---

## 3. Vercel → Settings → Environment Variables
Après les ajouts : **Redeploy**.

**Obligatoires**
| Variable | Valeur |
|---|---|
| `SUPABASE_URL` | URL du projet Supabase |
| `SUPABASE_ANON_KEY` | clé « anon public » |
| `SUPABASE_SERVICE_ROLE_KEY` | clé « service_role » (secrète, jamais publiée) |
| `CRON_SECRET` | chaîne aléatoire longue |
| `AI_HUB_SECRET` | 16 caractères aléatoires ou plus. **Ne plus la changer** : elle chiffre vos clés IA |

**Paiement (au moins un des deux)**
- Stripe : `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `STRIPE_PRICE_STARTER`, `STRIPE_PRICE_PRO`
- PayPal : `PAYPAL_CLIENT_ID`, `PAYPAL_CLIENT_SECRET`, `PAYPAL_WEBHOOK_ID`, `PAYPAL_PLAN_STARTER`, `PAYPAL_PLAN_PRO`

**Facultatives**
- `SERPAPI_KEY` : sourcing web
- `RESEND_API_KEY`, `RESEND_FROM`, `FOUNDER_EMAIL` : e-mails (résumé quotidien, rapport hebdomadaire)
- `SITE_URL`, `ALLOWED_ORIGINS`
- `GEMINI_API_KEY`, `GROQ_API_KEY`, `MISTRAL_API_KEY`, `OPENROUTER_API_KEY`, `OLLAMA_BASE_URL` : seulement si vous préférez ne pas saisir les clés IA dans l'application

---

## 4. Chez les fournisseurs externes
- **Stripe** : webhook vers `https://candidax.vercel.app/api/stripe-webhook`
- **PayPal** : webhook vers `https://candidax.vercel.app/api/paypal-webhook`
- **Clés IA gratuites** : Google AI Studio (Gemini), console.groq.com, console.mistral.ai, openrouter.ai (modèles « :free » seulement).
  **N'enregistrez aucune carte bancaire et désactivez toute recharge automatique.** CANDIDAX ne déclenche jamais de paiement, mais ne peut pas contrôler la facturation des fournisseurs. Détails : `GUIDE-IA.md`.
- **Resend** : vérifier votre domaine pour écrire à d'autres adresses que la vôtre.

---

## 5. GitHub Desktop
**Commit** puis **Push origin**. Vercel redéploie automatiquement.
Les tâches planifiées sont déjà dans `vercel.json` : agents chaque jour à 7 h UTC, rapport hebdomadaire le lundi à 7 h UTC.

---

## 6. Vérifications après déploiement
1. Connectez-vous avec votre compte fondateur.
2. Fondateur → Agents → cliquer sur **▶ Exécuter les agents maintenant**, puis lire **✅ Statut réel des agents** : chaque agent doit afficher « OK il y a … ». Un agent ⚪ jamais exécuté, ❌ en échec ou ⚠️ en retard indique précisément quoi corriger. Lire aussi l'**Agent Santé** (configuration).
   Note : le bouton lance les agents SQL ; webhooks, e-mails, performances et rapport hebdomadaire s'enregistrent au passage du cron (chaque jour 7 h UTC, lundi pour le rapport).
3. Fondateur → **🧠 AI Hub** : collez les clés, puis **🧪 Tester** chaque fournisseur.
4. Fondateur → **Forfaits & Fonctionnalités** : relisez prix, limites et fonctionnalités par forfait.
5. Créez une entreprise de test : offre, candidature, test de compétences, rapport, historique.
6. Testez « Mot de passe oublié » avec un vrai e-mail.
7. Videz le cache du navigateur une fois (nouveau service worker).

---

## 🔐 Candidax Founder : accès privé et double authentification (MFA)

L'application Founder est une entrée **séparée** de l'application Business :
- Adresse : `https://candidax.vercel.app/founder` (sans cache, non référencée par les moteurs de recherche).
- Facultatif, si vous possédez le domaine : Vercel → Settings → Domains → ajouter `founder.votre-domaine.com` (enregistrement DNS CNAME indiqué par Vercel). Toute adresse commençant par `founder.` ouvre automatiquement l'application Founder (déjà configuré dans `vercel.json`).
- Aucune inscription possible sur Founder. Un compte Business ne peut pas y entrer ; un compte Founder ne peut plus ouvrir Business → **utilisez un autre compte pour tester Candidax Business**.

### Première connexion (dans cet ordre)
1. Exécuter le script SQL 29, déployer (commit + Push origin).
2. Ouvrir `/founder`, saisir e-mail et mot de passe : un QR code s'affiche.
3. Le scanner avec une application d'authentification (Google Authenticator, Authy, 1Password…), saisir le code à 6 chiffres.
   **Notez aussi la clé manuelle affichée sous le QR code dans votre gestionnaire de mots de passe : c'est votre sauvegarde si vous perdez le téléphone.**
4. Dans la console Founder, cliquer sur **« Rendre la MFA obligatoire »** (bandeau en bas). À partir de là, le serveur refuse toute session fondateur sans code MFA.
   Tant que ce bouton n'est pas cliqué, la MFA n'est pas imposée par le serveur (le bandeau le rappelle).

### MFA : récupération (téléphone perdu)
Seul un accès à l'éditeur SQL Supabase permet de réinitialiser (c'est voulu : personne ne peut le faire depuis le site).
```sql
update platform_settings set value = 'false' where key = 'founder_require_mfa';
delete from auth.mfa_factors where user_id = (select id from auth.users where email = 'votre-email@exemple.com');
```
Puis rouvrir `/founder`, enrôler un nouvel appareil, et recliquer sur « Rendre la MFA obligatoire ».
Pour **ajouter ou remplacer un appareil** après l'imposition : même procédure (le serveur compare la liste des facteurs enregistrés ; un facteur ajouté par quelqu'un qui n'aurait que votre mot de passe n'ouvre pas l'accès, et un message « facteurs MFA modifiés » s'affiche).
Déconnexion automatique de Founder après 30 minutes d'inactivité.

---

## 7. Sécurité
Relire `SECURITY-AUDIT.md`. Ne jamais publier `SUPABASE_SERVICE_ROLE_KEY`, les clés Stripe/PayPal ni `AI_HUB_SECRET`.


## 🟠 Paiement manuel Orange Money (Guinée) — script 30
Aucune API Orange Money, aucune clé : l'entreprise vous envoie l'argent depuis son téléphone, déclare son transfert, et **vous** confirmez après avoir vérifié la réception dans votre propre application Orange Money.

### Mise en route (5 minutes)
1. Exécuter le script SQL 30, déployer (commit + Push origin).
2. Ouvrir `/founder` → **🟠 Paiements Orange Money** → renseigner : numéro destinataire, nom du bénéficiaire, taux « 1 € = … GNF », délai estimé, instructions (ex. : « Composez *144# … »).
3. Cocher **Activer Orange Money**. Tant que c'est désactivé, aucune information de paiement n'est visible côté entreprise (l'activation est refusée si numéro, bénéficiaire ou taux manquent).
4. Les prix en euros se règlent dans « Forfaits & Fonctionnalités » ; le GNF est calculé automatiquement (prix × taux, arrondi à l'unité supérieure).

### Parcours
- **Entreprise** (Mon abonnement, ou page de paiement) : choisit un forfait → voit prix en €, **montant exact en GNF**, numéro (bouton Copier), bénéficiaire, instructions → fait le transfert → clique « J'ai effectué mon paiement » → renseigne référence, montant, date, numéro émetteur, preuve facultative (JPG/PNG/WebP/PDF, 5 Mo).
- **Vous** (Founder → Paiements Orange Money) : liste filtrable, détails, voir la preuve (lien signé de 2 minutes), puis : Confirmer (vous saisissez le **montant réellement reçu**), Refuser, Demander des infos, Paiement incomplet, Suspect, Historique.
- **Seule votre confirmation active l'abonnement** (début, expiration, forfait, montant reçu enregistrés ; l'entreprise est notifiée). Un renouvellement du même forfait prolonge à partir de l'échéance sans perdre de jours.
- Le taux est **figé dans chaque demande** : changer le taux ne modifie que les nouvelles demandes.
- Anti-fraude : une même référence ne peut jamais être confirmée deux fois (index unique en base, insensible à la casse) ni réutilisée par une autre demande ; alertes ⚠️ « montant différent » et « doublon » ; statut « suspect » jamais montré à l'entreprise.
- Rappels : l'agent facturation prévient l'entreprise 7/3/1 jours avant l'échéance ; un agent dédié passe les abonnements échus en « expiré » et vous alerte si des paiements attendent depuis plus de 48 h.
- Les interrupteurs Stripe / PayPal de la même page bloquent aussi leur création de paiement côté serveur. Orange Money API : non disponible (aucune API branchée) — pourra s'ajouter plus tard sans refaire le système.

### Limites à connaître
- La vérification de réception est **humaine** : Candidax ne peut pas lire votre compte Orange Money. Le risque principal est donc l'erreur de saisie du montant reçu ou de la référence : vérifiez toujours dans votre application Orange Money.
- Les dates de paiement acceptées vont de 60 jours en arrière à demain. Une preuve déposée ne peut être ni remplacée ni supprimée par l'entreprise (traçabilité).


## 🌍 Pays & villes (script 31)
Inscription : le pays d'abord, puis seulement les villes de ce pays (recherche intégrée, bouton « ↺ Réinitialiser »). La base refuse toute ville qui n'appartient pas au pays, même si l'interface est contournée. Founder → **🌍 Pays & villes** : ajouter pays/villes, activer ou désactiver. La liste de départ (20 pays, ~120 villes) est volontairement modeste : complétez-la depuis cette page. Les profils existants ne sont revérifiés que si leur pays ou ville change.

## 📜 Conditions, confidentialité et Conditions Guardian (scripts 32-33)
- Founder → **📜 Conditions & confidentialité** : brouillon, résumé des changements, publication. Une version publiée est figée (même en SQL) ; publier une nouvelle version oblige chaque utilisateur à l'accepter avant de continuer (écran bloquant). Historique d'acceptation par utilisateur et tableau de suivi (acceptées / en attente).
- **⚠️ Les textes v1 sont des modèles génériques** : faites-les relire par un juriste, puis publiez votre version.
- **Agent Conditions Guardian** (quotidien, visible dans l'état des agents) : alerte si un texte manque, n'a pas été relu depuis un an, est encore le modèle de départ, n'est pas accepté par des utilisateurs après 7 jours, ou si un moyen de paiement / l'IA actif n'est pas mentionné. Il ne modifie jamais un texte.
- Limite : l'acceptation obligatoire est appliquée par l'application (écran bloquant), pas par la base pour chaque requête ; les contrôles du Guardian sont des mots-clés, pas une revue juridique.


## Moyens de paiement : devises, pays, test
- Espace Fondateur → Paiements : pour Stripe et PayPal, saisissez devises (ex. EUR, USD) et pays (noms exacts de « Pays & villes ») ; vide = tout autoriser.
- Les clés secrètes restent UNIQUEMENT dans Vercel (STRIPE_SECRET_KEY, STRIPE_WEBHOOK_SECRET, PAYPAL_CLIENT_ID, PAYPAL_CLIENT_SECRET, PAYPAL_WEBHOOK_ID, PAYPAL_ENV).
- Bouton « Tester la configuration » : appelle `/api/payment-test` (fondateur uniquement) ; vérifie réellement la connexion au prestataire et la présence du webhook. Il ne teste pas un vrai paiement.
- Un moyen non autorisé pour le pays/la devise est masqué côté entreprise ET refusé côté serveur.
- Textes légaux (script 34) : le Guardian est un contrôle automatique par règles, pas un avis juridique ; faites relire les textes par un juriste avant publication.

## 🚪 Clé d'accès à l'espace Fondateur (recommandé)
1. Vercel → Settings → Environment Variables : `FOUNDER_ACCESS_KEY` = une longue valeur secrète (20+ caractères, aléatoire). Redéployer.
2. Première visite sur chaque appareil : `https://candidax.vercel.app/founder?k=VOTRE_CLE` → cookie sécurisé de 12 h, puis `/founder` s'ouvre normalement.
3. Sans clé, `/founder` répond « page introuvable » comme n'importe quelle adresse inconnue. 8 essais ratés / 10 min / IP → blocage.
4. Si la variable n'est pas définie, la porte reste ouverte (seuls l'e-mail, le mot de passe et la MFA protègent).

### 🔒 Verrouiller la porte Fondateur (après votre installation)
1. Avec `FOUNDER_ACCESS_KEY` définie, ouvrez `/founder?k=VOTRE_CLE` sur chaque appareil à autoriser (téléphone, PC) : un cookie d'appareil de 180 jours, lié au navigateur, est enregistré.
2. Vercel → Environment Variables : ajoutez `FOUNDER_GATE_SEALED` = `1`, puis redéployez.
3. Résultat : plus aucun nouvel appareil ne peut entrer, même avec la bonne clé. Seuls vos appareils déjà enregistrés passent.
4. Pour ajouter un appareil : mettre `FOUNDER_GATE_SEALED` à `0`, enregistrer l'appareil, remettre `1`. Pour couper tous les appareils d'un coup : changer `FOUNDER_ACCESS_KEY`.

## 📞 Appels audio/vidéo : serveur TURN (recommandé)
Sans TURN, certains réseaux (pare-feu, 4G stricte) empêchent la connexion directe. Pour la fiabiliser, souscrivez à un service TURN (Metered, Twilio, Xirsys…) ou hébergez coturn, puis dans Vercel : `TURN_URLS` (ex. `turn:serveur:3478,turns:serveur:5349`), `TURN_USERNAME`, `TURN_CREDENTIAL`. Les appels le prennent automatiquement via `/api/ice`. Une salle accepte 2 participants maximum. Test : `tests/call-ui.test.py`.


## 🧩 Fonctionnalités par forfait : décision du fondateur
Espace Fondateur → Forfaits & Fonctionnalités : une ligne par fonctionnalité (31 au catalogue), une colonne par forfait. Cochez ou saisissez un quota (−1 = illimité). Badge « Vérifié serveur » : la base ou l'API refuse l'accès. Badge « Interface » : appliqué seulement dans l'écran (contournable par un utilisateur technique) ; à ne pas considérer comme une barrière de sécurité. Les nouvelles fonctionnalités du script 36 sont ouvertes à tous les forfaits par défaut.

### Fonctionnalités « Interface » : pourquoi pas côté serveur
Statistiques avancées, exports, comparaison de profils, rapport par offre, détection des doublons/compétences, scoring pondéré, recrutement anonyme, multi-pays, automatisations (ancienne clé) : ces calculs se font dans le navigateur sur des données que l'entreprise possède déjà ; il n'y a pas de donnée serveur à protéger, donc le badge « Interface » est normal. Entretiens audio/vidéo : les salles sont éphémères et ouvertes aux invités par lien, un contrôle serveur ne serait pas contraignant. Lien/QR de candidature : les candidatures arrivent aussi hors lien, bloquer l'insertion pénaliserait les candidats. Quota « CV analysés / mois » : appliqué à l'affichage ; le bloquer à l'insertion refuserait des candidats légitimes.


## 🚀 Activation et mesure d'usage (script 37)
- Entreprise : une carte « Démarrez en 6 étapes » en haut du tableau de bord (profil, offre, partage, candidat, équipe, forfait). Chaque étape est cochée d'après les données réelles, jamais à la main. Bouton « Masquer » définitif.
- Fondateur → Statistiques : panneau « Activation & rétention » (inscrites, avec offre, avec candidature, payantes, actives 7/30 jours, entreprises à relancer, essais qui se terminent).
- Mesure d'usage : 1 ouverture par utilisateur et par jour, noms d'événements en liste blanche, aucun contenu de CV ni de candidat. Tout reste dans votre base (aucun service tiers). Les erreurs de l'application étaient déjà collectées (table client_errors, agent de surveillance).
- À mentionner dans votre politique de confidentialité : mesure d'audience interne anonymisée par compte entreprise.


## 💳 Rappels et reçus (script 38)
- E-mails automatiques (cron quotidien, nécessite RESEND_API_KEY) : essai qui se termine (≤ 3 jours), abonnement manuel à renouveler (≤ 3 jours), abonnement expiré (7 derniers jours). Un seul e-mail par échéance. Pas de rappel pour un abonnement Stripe/PayPal qui se renouvelle automatiquement.
- Fondateur → Paiements Orange Money : « Identité de facturation » (nom, adresse, n° fiscal, mention).
- Entreprise → Abonnement : « Mes reçus de paiement » (paiements Orange Money confirmés), imprimable / PDF.
- ⚠️ Ce sont des **reçus**, pas des factures légales. Le format légal dépend de votre pays : faites-le valider par un comptable. Les factures Stripe sont dans le portail Stripe.
- Non fait : relance automatique d'un paiement carte échoué (Stripe/PayPal gèrent leurs propres relances), page tarifs dynamique (la page d'accueil contient des tarifs statiques).


## 🔗 Espace de recrutement public (script 39)
- Entreprise : en haut du tableau de bord, « Votre espace de recrutement public » : lien `…/app.html?c=<code>` à copier, QR code, message d'accueil, activation/désactivation, nouveau lien (l'ancien cesse de fonctionner), liste des candidats qui ont rejoint.
- Candidat qui clique : voit l'entreprise, ses offres ouvertes (bouton « Voir et postuler » = page de candidature existante) et peut **créer son compte candidat** ou se connecter.
- Après connexion, une fenêtre demande **explicitement** s'il rejoint l'entreprise. Si oui, l'entreprise voit nom, e-mail, titre, compétences, ville, pays (jamais le téléphone). Il peut se retirer depuis son profil.
- Rien n'est enregistré sans le clic « Oui, rejoindre ». Le lien mémorisé expire après 7 jours.
- À mentionner dans la politique de confidentialité : partage volontaire de ces champs avec l'entreprise choisie.


## ⏳ Lien de chaque offre et son expiration (script 40)
- Chaque offre créée a son lien et son QR immédiatement : la fenêtre « Lien & QR » s'ouvre juste après la création, et un bouton 📋 copie le lien depuis la liste des offres.
- L'entreprise choisit : « n'expire jamais » ou « expire après N heures / jours / semaines / mois » (de 1 à 999, plafonné à 5 ans). Le délai commence à l'enregistrement. Elle peut le prolonger, le raccourcir ou le supprimer à tout moment (« Conserver l'échéance actuelle » par défaut).
- Une fois l'échéance passée, la base refuse toute nouvelle candidature (pas seulement l'écran), la page du lien affiche « Ce lien a expiré » et l'offre disparaît de l'espace de recrutement public. Les candidatures déjà reçues restent.
- La liste des offres indique pour chacune : sans expiration / expire le … (dans …) / expiré le ….
- Si vous déployez avant d'exécuter le script 40, l'application continue de fonctionner mais l'échéance n'est pas enregistrée.

## 🚀 Croissance et revenus (script 41)
- **Jauge de quota** : bandeau dès 80 % (offres, CV, requêtes IA), rouge à 100 %. **Fonctions verrouillées** : aperçus flous avec données d'EXEMPLE fictives (jamais vos candidats).
- **Badge « Propulsé par CANDIDAX »** sur les pages publiques. Nouvelle fonctionnalité `removeBranding` dans Forfaits & Fonctionnalités (Pro et Premium par défaut). Retiré seulement avec un abonnement payant actif (pas en essai, sauf exception accordée depuis la page des exceptions). Serveur injoignable : le badge reste.
- **Bilan avant expiration** : 7 derniers jours, jamais si le renouvellement automatique Stripe/PayPal est actif.
- **Radar & parrainage** (menu fondateur) : entreprises à 80 % d'un quota, entreprises inactives (14 jours ; ne s'active que lorsque la mesure d'usage a 14 jours d'existence).
- **Parrainage** : récompense +1 mois accordée par VOUS, une seule fois, après un vrai paiement du filleul. Si le parrain est en renouvellement automatique, la date n'est pas modifiée : appliquez l'avoir dans Stripe/PayPal puis confirmez.

## ⚠️ Déploiement Vercel : limite de 12 fonctions
L'offre gratuite (Hobby) limite à 12 fonctions serveur. Les petits services (`ice`, `health`, `payment-test`, `stripe-portal`, `paypal-cancel`, `webhook-dispatch`, `source`, `v1/*`) sont regroupés dans `api/util.js` et `api/v1.js` ; les adresses `/api/...` restent identiques (réécritures dans `vercel.json`). Les fichiers dans `lib/h/` (hors du dossier api) ne sont pas des fonctions. Total : 11 fonctions. Ne créez pas de nouveau fichier directement dans `api/` sans en regrouper un autre.

**Important quand vous remplacez les fichiers du dossier** : supprimez d'abord l'ancien dossier `api` (ou videz-le) AVANT de copier le nouveau contenu du zip. Sinon les anciens fichiers (`api/ice.js`, `api/health.js`, `api/v1/…`) restent à côté des nouveaux et Vercel recompte plus de 12 fonctions. Le dossier `api` ne doit contenir que 11 fichiers sans `_` au début du nom (+ les fichiers `_...`).

## 🔄 Mises à jour de l'application (sans réinstaller)
- À chaque nouveau déploiement, les utilisateurs qui ont déjà installé l'application voient un bandeau « Une nouvelle version de CANDIDAX est disponible » avec la liste des nouveautés, et les boutons **Mettre à jour** / **Plus tard**. Aucune suppression ni réinstallation.
- La vérification se fait au lancement, au retour sur l'application, à la reconnexion et toutes les 30 minutes.
- **Pour que le bandeau apparaisse, `sw.js` doit changer à chaque version** (le numéro `CACHE_NAME`, ex. `candidax-v38`). C'est fait dans chaque zip livré. Si vous modifiez l'application vous-même, changez ce numéro.
- Les nouveautés affichées viennent du fichier `whatsnew.json` (4 lignes maximum). Modifiez-le à chaque version.
- Les utilisateurs qui ont une très ancienne version recevront la mise à jour automatiquement une fois, puis le bandeau dès la suivante.

## 🔑 Clés Supabase : nouvelles (sb_publishable / sb_secret) ou anciennes (eyJ…)
- Les deux formats fonctionnent côté serveur : une clé `sb_secret_…` est envoyée seulement dans l'en-tête `apikey`, une clé `eyJ…` (legacy service_role) aussi dans `Authorization`.
- Où les trouver : Supabase → Project Settings → API Keys (onglet « Publishable and secret API keys » ou « Legacy »).
- La clé secrète (`SUPABASE_SERVICE_ROLE_KEY`) ne va que dans Vercel, cochée « Secret ».
