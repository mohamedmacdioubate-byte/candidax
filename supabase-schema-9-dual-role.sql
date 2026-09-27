-- =========================================================================
-- CANDIDAX — Migration additive : comptes candidat + entreprise fusionnés
-- =========================================================================
-- À exécuter APRÈS les 8 scripts précédents, de la même façon :
-- SQL Editor → New query → coller → Run.
--
-- Permet à une même personne d'avoir un compte candidat ET un compte
-- entreprise avec le même email. À l'inscription, si l'email existe déjà
-- avec l'autre rôle, l'application propose de les fusionner (après
-- vérification du mot de passe) plutôt que de bloquer avec "email déjà
-- utilisé". Au login, si les deux rôles existent, l'utilisateur choisit
-- avec lequel continuer.
-- =========================================================================

alter table profiles add column if not exists secondary_role text
  check (secondary_role in ('candidat','entreprise'));
