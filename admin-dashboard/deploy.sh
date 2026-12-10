#!/usr/bin/env bash
# Déploiement de la console d'administration sur Vercel.
#
# Deux méthodes, au choix :
#   1) CLI (recommandé) :  VERCEL_TOKEN=xxxx ./deploy.sh
#      Le script construit dist/, cible le projet « go-depanne-admin »
#      puis publie en production.
#   2) Glisser-déposer : ouvrir https://vercel.com/new, importer le dossier
#      admin-dashboard/dist (ou le déposer dans l'onglet « Deploy »).
set -euo pipefail
cd "$(dirname "$0")"

node src/build.mjs
node --check dist/app.js

if [ -z "${VERCEL_TOKEN:-}" ]; then
  cat <<'MSG'

VERCEL_TOKEN absent.
  → soit : VERCEL_TOKEN=xxxx ./deploy.sh
  → soit : npx vercel@latest deploy --prod dist --yes
           (après « npx vercel@latest link » dans ce dossier, projet go-depanne-admin)

Le dossier à publier est : admin-dashboard/dist
MSG
  exit 1
fi

cd dist
npx --yes vercel@latest deploy --prod --yes \
  --token "$VERCEL_TOKEN" \
  --scope team_4eB2APgi1zCAhLsLaIfcpj00 \
  --project go-depanne-admin
