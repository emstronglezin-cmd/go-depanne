# Go Dépanne — console d'administration : déploiement Vercel

## État final (26/11/2026)

| Élément | Valeur |
|---|---|
| URL de production | **https://go-depanne-console.vercel.app** |
| Projet | `go-depanne-console` = `prj_v64XMpYRFCExzHcmJnB84MeyLHCl` (team `team_4eB2APgi1zCAhLsLaIfcpj00`) |
| Déploiement actif | `dpl_EGmmqRRN4X3GV6u9qK7xhu5fzzsB` (READY, PROMOTED) |
| `index.html` | 21 692 octets, HTTP 200 |
| `app.js` | 94 499 octets (9 modules concaténés), HTTP 200 |
| Modules séparés `app-1.js` … `app-9.js` | également servis (200) |
| Réglages projet | `framework: eleventy`, build `node ./scripts/build.js`, install `echo skip`, output `public`, root `null`, node 26.x |

## Ce qui a été corrigé aujourd'hui

1. **`module.exports` sans appel** : l'ancien `vc/build.js` ne faisait que définir un export, il n'écrivait jamais rien. Il est maintenant un script auto-exécuté.
2. **Mauvais répertoire** : les fichiers envoyés à `create_deployment` atterrissent dans `/vercel/path1`, alors que le build s'exécute dans `/vercel/path0`. Un loader doit écrire dans `process.cwd()`.
3. **`index.html` chargeait `./app.js`** alors que seuls `app-1.js` … `app-9.js` étaient publiés → aucun JavaScript ne s'exécutait. Le build produit désormais un `app.js` unique (concaténation vérifiée par `node --check`).
4. **Transfert de gros fichiers corrompu** : tout `data` de plus de ~8 Ko envoyé en inline arrive altéré (le Brotli échouait). Solution retenue : publier le payload une fois sur `tmpfiles.org`, puis faire télécharger au build avec **vérification SHA-256**.

## Méthode de déploiement reproductible

Le payload `vc/ok/payload2.b64` (36 460 o, SHA-256 `5d67ac4f32bcd1e3…c476f92d1`) contient un JSON Brotli+base64 de 11 fichiers :
`index.html` (21 692), `app.js` (94 499), `app-1.js` … `app-9.js`, `vercel.json` (1 422).

1. Ré-uploader le payload sur un hébergeur public (`tmpfiles.org` : POST `file=@payload2.b64` sur `https://tmpfiles.org/api/v1/upload`, puis récupérer l'URL directe `/dl/<horodatage>.<jeton>/<id>/fichier` depuis la page).
2. Vérifier localement : `sha256sum payload2.b64`.
3. `create_deployment` avec un seul fichier `scripts/build.js` (voir `vc/ok/build.js`) où `SRC` et `SHA` sont mis à jour.
4. Lire `get_deployment_events` : attendre les 12 lignes `ecrit public/…` puis `TABLEAU DE BORD RECONSTRUIT : 11 fichiers`.
5. Vérifier en HTTP : `/` → 200, `/app.js` → 200 (content-length 94 499).

## Limites connues (à traiter ensuite)

- **En-têtes de sécurité non appliqués.** Un `vercel.json` valide fourni dans l'arbre fonctionne, mais tout en-tête ajouté par le connecteur passe par `data` en chaîne : dès que le contenu est du JSON, il est transformé en objet et Vercel répond `files[0].data should be string`. Contournements essayés et écartés : BOM UTF-8 (`invalid_vercel_json`), commentaire final, retour à la ligne final, `install_command` (256 caractères max). **Piste recommandée** : un `api/headers.js` (fonction serverless) qui réécrit `vercel.json` sur disque avant le build, ou un `vercel.json` livré via un dépôt Git.
  Conséquence actuelle : pas de CSP, pas de `X-Frame-Options` (mais HSTS `max-age=63072000; preload` est injecté par Vercel par défaut).
- `GET /vercel.json` renvoie 404 : le fichier n'est pas publié (et n'expose donc rien), mais n'agit pas non plus.
- Le déploiement dépend d'un payload hébergé sur `tmpfiles.org` (lien temporaire). Pour un build durable, re-publier le payload ou passer par Git.

## Comptes de test

Les 27 tests Phase 5 et 17 tests Phase 7 étaient au vert (`CAMPAGNE : SUCCÈS`). L'écran de connexion refuse bien un compte non-admin (« Accès refusé : rôle administrateur requis »). La connexion réelle doit se faire depuis le navigateur de l'utilisateur : Supabase n'est pas joignable depuis l'environnement de prévisualisation.
