# Console d'administration Go Dépanne

Page statique (aucun framework, aucune clé secrète) servie en HTTPS, qui parle
directement à Supabase avec la seule clé **publishable** + le JWT de
l'administrateur connecté. Toutes les décisions d'accès sont prises en base
(RLS + `is_admin()` + fonctions `SECURITY DEFINER`).

## Arborescence

```
src/src_app.js     logique applicative (source unique de vérité)
src/template.html  coquille HTML + CSS, avec le marqueur <!-- BUILD:APP_SCRIPT -->
src/build.mjs      génère les deux sorties (aucune dépendance)
index.html         sortie autonome : JS inline → aperçu Arena, tests, archive
dist/              sortie déployée : index.html + app.js + vercel.json (CSP stricte)
tests/             suites Phase 5 (27 contrôles) et Phase 7 e2e (17 contrôles)
deploy.sh          build + publication Vercel
```

## Construire

```bash
node src/build.mjs        # régénère index.html et dist/
node --check dist/app.js  # vérifie la syntaxe
```

**Ne jamais éditer `index.html` ni `dist/` à la main** : modifier `src/` puis
reconstruire. (`index.html` et `dist/app.js` sont produits à partir du même
`src_app.js`, les deux restent donc identiques fonctionnellement.)

## Tester (backend réel)

```bash
# 1. réinitialiser les données QA (SQL Editor Supabase)
#    tests/reset_qa_state.sql
./tests/run.sh            # 27 + 17 contrôles, code retour = nb d'échecs
```

Les tests ouvrent de vraies sessions GoTrue avec `qa.admin@…`,
`qa.client@…`, `qa.tech@…` (mot de passe `QA-Test-2026!x`, surchargeable par
`QA_ADMIN_PASSWORD` etc.) et interrogent PostgREST **en tant que**
`authenticated` : un résultat obtenu en `postgres` ne prouverait rien.

## Déployer

Projet Vercel : `go-depanne-admin` (`prj_h996ODfYtf4yZG7qpqVVdmvbvSt8`),
équipe `team_4eB2APgi1zCAhLsLaIfcpj00`, racine `admin-dashboard/dist`,
build/install `echo static site` / `echo skip`, framework `null`.

```bash
VERCEL_TOKEN=xxxx ./deploy.sh
# ou, sans token : npx vercel@latest deploy --prod dist --yes
```

Les en-têtes de sécurité sont générés dans `dist/vercel.json` : `X-Frame-Options
DENY`, HSTS, `noindex`, et une CSP `script-src 'self'` (pas de `unsafe-inline`
puisque le JS est un fichier séparé) limitée à `'self'` +
`https://ymrrjhxzuvjpgnjebnnm.supabase.co`.
