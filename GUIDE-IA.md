# 🧠 GUIDE — Configurer l'IA gratuite de CANDIDAX (AI Hub)

Toute l'IA de CANDIDAX passe par l'**AI Hub** (Fondateur → 🧠 AI Hub). Objectif : fonctionner avec les offres **gratuites**, sans aucune dépense automatique.

## 1. Préparer le serveur (une fois)
1. Supabase → SQL Editor : exécuter `supabase-schema-23-ai-hub.sql` (puis 25).
2. Vercel → Settings → Environment Variables : ajouter `AI_HUB_SECRET` = une phrase aléatoire de 16 caractères ou plus (ne la changez plus ensuite : elle chiffre vos clés). Redéployer.

## 2. Obtenir des clés gratuites (sans carte bancaire)
| Fournisseur | Rôle conseillé | Où |
|---|---|---|
| Google Gemini | Principal | aistudio.google.com → Get API key |
| Groq | Secondaire | console.groq.com → API Keys |
| Mistral | Secours | console.mistral.ai → plan « Experiment » |
| OpenRouter | Secours | openrouter.ai → clé ; uniquement les modèles « :free » |
| Ollama | Optionnel | votre serveur, joignable en https depuis Internet |

**Règle d'or : n'enregistrez aucune carte bancaire et désactivez toute recharge automatique chez ces fournisseurs.** CANDIDAX ne déclenche jamais de paiement, mais ne peut pas contrôler leur facturation.

## 3. Saisir les clés
Fondateur → 🧠 AI Hub → collez chaque clé → **Enregistrer** → **🧪 Tester**. Les clés sont chiffrées sur le serveur et ne sont plus jamais affichées.

## 4. Fonctionnement
- Ordre d'essai : Principal → Secondaire → Secours. Bascule automatique si panne, quota épuisé ou clé refusée.
- Plafonds jour / mois / minute modifiables ; un fournisseur à son plafond est sauté, puis bloqué automatiquement s'il refuse.
- Mode « Payant autorisé » : jamais par défaut ; il faut taper « JE CONFIRME ».
- Alertes : l'agent quotidien vous prévient (blocage, 80 % du plafond, plus aucune IA disponible).
- Les clés Anthropic/OpenAI directes ne servent plus que pour vos propres tests (Paramètres → fournisseur payant direct).

Détails techniques : voir README (section AI Hub) et SECURITY-AUDIT.md.
