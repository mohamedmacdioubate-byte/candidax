# Candidax Founder / Candidax Business — ce qui est réellement séparé

Rapport honnête établi après le PROMPT 4 (deux applications indépendantes). Légende : ✅ fait et testé · 🟡 partiel · ❌ pas fait.

## Séparation réelle (code, authentification, autorisations, API, données)
| Exigence | État | Détail |
|---|---|---|
| Entrée Founder distincte | ✅ | `/founder` (ou `founder.*`) ; l'écran Business n'a plus aucun accès caché au mode fondateur |
| Pas d'inscription Founder | ✅ | Aucun formulaire d'inscription ; le drapeau fondateur ne peut être posé que depuis l'éditeur SQL (testé : un utilisateur ne peut pas le modifier) |
| Un compte Business n'ouvre pas Founder | ✅ | Refus + journal, message identique à un mauvais mot de passe |
| Un compte Founder n'ouvre pas Business | ✅ | Refus à la connexion et à la restauration de session |
| MFA fondateur obligatoire, **appliquée par le serveur** | ✅ | Script 29 : une fois imposée, la base refuse toute fonction fondateur sans session aal2 **et** si la liste des facteurs MFA a changé depuis l'imposition |
| Routes API Founder (AI Hub, santé, rapports, IA, sourcing) | ✅ | La décision vient de la base (`is_founder()`), jamais d'un rôle envoyé par le navigateur |
| Journal des connexions Founder | ✅ | `founder.login`, `founder.denied`, `founder.mfa_enrolled`, `founder.mfa_failed` (liste blanche, limitée) |
| Protection contre les essais répétés | 🟡 | Limites de Supabase Auth + blocage d'une minute après 5 échecs côté écran (contournable par un script : la vraie limite est celle de Supabase) |
| Session | 🟡 | Déconnexion après 30 min d'inactivité (côté navigateur). Durée de vie des jetons : réglage Supabase |
| Isolation multi-entreprises (RLS) | ✅ | 57 vérifications automatiques (`tests/30-part9-matrix.sql`) |
| Les 9 tests de la Partie 9 | ✅ | Voir ci-dessous |

## Ce qui n'est PAS séparé (à savoir)
- ❌ **Un seul dépôt, un seul projet Vercel, un seul fichier d'application** : Founder et Business partagent le même code JavaScript. Le code Founder est donc présent dans ce que télécharge un utilisateur Business. Ce n'est pas une faille (toutes les données et actions Founder sont refusées par la base), mais ce n'est pas une séparation de code.
- ❌ **Déploiements séparés** (deux projets Vercel avec deux domaines) : l'architecture le permet (deuxième projet Vercel sur le même dépôt, domaine `founder.`), mais le contenu des deux bundles reste identique tant que l'application n'est pas scindée en deux sources.
- ❌ **Réécriture en Next.js / React / TypeScript / Tailwind** : non entreprise. L'application actuelle est du HTML/JavaScript sans compilation, connectée à Supabase et déployée sur Vercel ; la réécrire reviendrait à reconstruire des dizaines de milliers de lignes testées. Elle serait à planifier comme un projet à part entière.
- ❌ Tables listées dans le prompt mais non créées : `founder_permissions` (un seul fondateur par conception), `invoices` (les factures sont chez Stripe/PayPal), `ai_agents` (les « agents » sont des tâches serveur fixes ; leurs prompts ne sont pas modifiables depuis Founder), signalements de candidats.
- ❌ Fenêtre d'amorçage de la MFA : avant que vous ayez cliqué sur « Rendre la MFA obligatoire », quelqu'un qui connaîtrait déjà votre mot de passe pourrait enrôler son propre appareil. Faites l'enrôlement tout de suite après avoir posé le drapeau fondateur.

## Pistes pour aller plus loin (non faites)
1. Scinder `app.html` en deux sources générées par un script (build) et déployer deux projets Vercel.
2. Imposer les sessions courtes côté Supabase (durée du jeton, abonnement Pro requis pour certaines options).
3. SSO / clés de sécurité (WebAuthn) pour le fondateur.

## Les 9 tests de sécurité demandés
Fichier : `tests/30-part9-matrix.sql` (base de test uniquement, rôles Postgres réels, jetons simulés). Résultat : **57 PASS / 0 FAIL**.
1. Candidat → Founder : refusé · 2. Entreprise → Founder : refusé · 3. Modification de son rôle : refusée, profil inchangé · 4. Données d'une autre entreprise : 0 ligne, écritures refusées · 5. Appel direct de fonctions serveur : refusé (authentifié et anonyme) · 6. CV sans autorisation : refusé (témoins : propriétaire et candidat y accèdent) · 7. Contournement des limites : 4e offre refusée, fonction non incluse refusée, matrice et exceptions non modifiables · 8. Session expirée (équivalent anonyme côté base ; côté serveur : `tests/founder-api.test.mjs`) : refusé · 9. Modification d'abonnement : refusée.
Compléments : `tests/29-founder-mfa.sql` (MFA : aal1 refusé, facteur ajouté/remplacé refusé, aucune possibilité de s'auto-bloquer), `tests/founder-app-ui.test.py` (écran Founder, enrôlement, refus Business).
Ces tests tournent sur une base locale reconstruite avec les droits par défaut de Supabase, pas sur votre production.
