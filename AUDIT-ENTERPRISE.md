# Audit CANDIDAX → CANDIDAX Enterprise (Phase 1 / Phase 2)

Légende : ✅ existe et fonctionne · 🟡 partiel · ❌ absent

## État actuel par module
| # | Module | État | Détail |
|---|---|---|---|
| 1 | Talent Sourcing | 🟡 | Recherche web via SerpAPI (sites autorisés), sauvegarde des profils, vivier (talent pool). Manquent : recherche sémantique IA dans la base, détection de doublons, alertes nouveaux profils, historique/sauvegarde des recherches, import GitHub |
| 2 | Apply | 🟡 | Liens de candidature, QR code, pages publiques, upload de CV, suivi côté candidat, extraction de texte du CV. Manquent : formulaires personnalisés (questions), campagnes, cooptation, import multiple |
| 3 | AI CV Screening | 🟡 | Score de correspondance, mots-clés, assistant IA, comparaison. Manquent : explication détaillée du score, Talent DNA, analyse qualité du CV, rapport par candidat, test de biais |
| 4 | HR Dashboard | 🟡 | Tableau de bord, pipeline par étapes, équipe, statistiques. Note : le délai d’embauche existait déjà ; indicateurs, tâches et sources ajoutés à l’étape B (reste : Cost per Hire) |
| 5 | Interviews | 🟡 | Planification, scorecards, agenda des entretiens à venir. Manquent : bibliothèque de questions, génération IA, modèles, comparaison des évaluations, rappels automatiques |
| 6 | Candidate CRM | 🟡 | Fiches, notes, tags, vivier. Manquent : segmentation, historique des communications, campagnes d'e-mails, consentements, réactivation |
| 7 | Automation Builder | ❌ | Aucun moteur de workflows (déclencheur → conditions → actions) |
| 8 | Onboarding | ❌ | |
| 9 | Analytics | 🟡 | Statistiques de base. Manquent : exports PDF/Excel, comparaison de périodes, analyse par source/recruteur/département |
| 10 | Enterprise | 🟡 | Entreprise isolée (RLS), équipe par invitation, journal d'audit, RGPD. Manquent : départements, filiales, rôles/permissions personnalisés, MFA, API publique |
| 11 | Voice AI | ❌ | |
| 12 | Trust & Verification | 🟡 | Vérification d'identité (fondateur), modération des offres. Manquent : doublons de CV, candidatures répétées, cohérence |
| 13-15 | Workforce / Mobilité / Assessment | ❌ | |
| 16 | Connect | ❌ | Pas d'API publique ni de clés API ni de webhooks sortants |
| 17 | Security Center | ✅/🟡 | RLS, CSP, rate-limit, audit, RGPD, secrets serveur. Manquent : MFA, déconnexion à distance, détection de connexions inhabituelles |
| 18 | Super Admin | 🟡 | Entreprises, candidats, abonnements, suspension/suppression, audit, santé, agents. Manquent : suivi des coûts IA, quotas, factures, support |
| 19 | Forfaits dynamiques | 🟡 | **Matrice de fonctionnalités existante mais stockée côté client** (`founderCfg`), 3 forfaits fixes, **non appliquée côté serveur**. Manquent : tables `plans/features/plan_features/overrides/usage`, exceptions par entreprise, quotas, versions |
| 20 | UX | ✅ | Responsive, thème clair/sombre, mobile = PC |
| 21 | i18n | 🟡 | 7 langues (fr, en, zh, it, de, ja, ko). Manquent : espagnol, portugais, arabe + RTL, devises |
| 23 | IA multi-fournisseurs | 🟡 | OpenAI + Anthropic via /api/ai. Manquent : suivi de consommation, coûts, limites par entreprise |
| 24 | Performance | 🟡 | Manquent : pagination serveur, traitement asynchrone des CV en masse |
| 25 | Abonnements | ✅ | Stripe + PayPal automatiques, essais, relances, impayés |
| 26 | Conformité | ✅/🟡 | Consentement, export, suppression, purge. Manquent : durées de conservation configurables, demandes des personnes |
| 27 | Tests | 🟡 | Tests automatisés de sécurité/UI/SQL locaux. Manquent : suite de permissions/quotas |

## Constat important
Le point central de votre cahier des charges — **le fondateur contrôle tout depuis le Super Admin, vérifié côté serveur** — n'est aujourd'hui vrai qu'à moitié : la matrice de fonctionnalités existe mais elle est enregistrée côté navigateur et le blocage d'une fonctionnalité n'est pas imposé par la base de données.

## Plan proposé (progressif, rien n'est supprimé)
- **Étape A — Fondations (Module 19 + 17 + 23)** : tables plans / features / plan_features / overrides / usage / versions / audit ; fonction serveur unique `has_feature(entreprise, fonction)` et `use_quota(...)` ; matrice Super Admin lisant la base ; exceptions par entreprise ; suivi des consommations IA avec limites ; MFA fondateur.
- **Étape B — Cœur métier (Modules 4, 5, 6, 3, 2)** : indicateurs RH (Time to Hire, conversion…), tâches, bibliothèque de questions + génération IA, CRM (segments, communications), formulaires de candidature personnalisés, doublons.
- **Étape C — Automatisations & Connect (Modules 7, 16)** : constructeur de workflows, API publique avec clés, webhooks sortants.
- **Étape D — Avancé (9, 10, 13, 14, 15, 8, 11)** : analytics exportables, départements/filiales/rôles, assessment, onboarding, mobilité, workforce, voix.
- **Étape E — Langues** : espagnol, portugais, arabe (RTL), devises.

Chaque étape : script SQL testé en local, tests automatisés (isolation entre entreprises, quotas, permissions), mise à jour de la documentation, puis livraison.
