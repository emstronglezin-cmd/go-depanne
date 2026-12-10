#!/usr/bin/env bash
# Campagne de tests complète du tableau de bord, contre le backend réel.
# Prérequis : comptes QA présents (voir docs/TESTS_TABLEAU_ADMIN.md).
set -u
cd "$(dirname "$0")/.."
echo "### 1/3 — Réinitialisation de l'état QA"
echo "   (à exécuter côté Supabase : tests/reset_qa_state.sql)"
echo
echo "### 2/3 — Phase 5 : accès, statistiques, RLS, KYC, journal"
node tests/dashboard.test.mjs; P1=$?
echo
echo "### 3/3 — Phase 7 (hors SasPay) : mission → KYC → statuts → espèces → commission"
node tests/e2e.mjs; P2=$?
echo
if [ $P1 -eq 0 ] && [ $P2 -eq 0 ]; then echo "CAMPAGNE : SUCCÈS"; else echo "CAMPAGNE : ÉCHEC (dashboard=$P1 e2e=$P2)"; fi
exit $(( P1 + P2 ))
