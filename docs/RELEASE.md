# Publier Go Dépanne (Android et iOS)

Ce document décrit la procédure de publication, ce qui est automatisé et ce qui reste
manuel. Les builds finaux sont produits par la CI ou par vous, jamais par un agent.

## Ce que contient un build

| Élément | Android | iOS |
|---|---|---|
| Identifiant (production) | `com.godepanne.app` | `com.godepanne.app` |
| Identifiant (préproduction) | `com.godepanne.app.staging` | schéma `Runner` + `APP_ENV=staging` |
| Nom affiché | « Go Dépanne » / « Go Dépanne test » | « Go Dépanne » |
| Signature | `upload-keystore.jks` + `android/key.properties` (jamais commités) | certificat de distribution + profil App Store |
| Environnement | `--dart-define=APP_ENV=production` | idem |

Règle absolue : **`APP_ENV` doit correspondre à la variante**. Un APK `production` qui
interrogerait un backend de test est un incident, pas une commodité.

## Secrets GitHub requis

| Secret | Usage |
|---|---|
| `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` | production, obligatoires |
| `STAGING_SUPABASE_URL`, `STAGING_SUPABASE_PUBLISHABLE_KEY` | APK staging (facultatif) |
| `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD` | signature Android, obligatoires |
| `MAPS_API_KEY` | clé Maps Android restreinte (voir `docs/SETUP.md` §7 sexies) |
| `GOOGLE_SERVICES_JSON_BASE64` | Firebase Android — **obligatoire** pour le workflow APK |
| `STAGING_GOOGLE_SERVICES_JSON_BASE64` | Firebase de préproduction (projet distinct), facultatif |
| `GOOGLE_SERVICE_INFO_PLIST_BASE64` | Firebase iOS — **obligatoire** pour l'archive TestFlight |
| `IOS_TEAM_ID`, `IOS_DISTRIBUTION_CERT_P12_BASE64`, `IOS_DISTRIBUTION_CERT_PASSWORD`, `IOS_PROVISIONING_PROFILE_BASE64`, `IOS_KEYCHAIN_PASSWORD` | signature iOS |
| `APPSTORE_CONNECT_KEY_ID`, `APPSTORE_CONNECT_ISSUER_ID`, `APPSTORE_CONNECT_KEY_P8` | envoi TestFlight |

Aucun de ces fichiers n'est commité : `google-services.json`,
`GoogleService-Info.plist`, `key.properties`, `*.jks`, `*.p8`, `Maps.xcconfig` sont dans
`.gitignore`.

## Android

### Build de test sur téléphone

Workflow **APK de test** (`apk-test.yml`, manuel ou poussée sur `apk-test`) → release
`test-<n>` avec **un seul fichier** `Go-Depanne-test.apk` (32 et 64 bits, même clé de
signature que la production) + le même fichier en artefact du run. Pas de zip à ouvrir,
pas de désinstallation nécessaire.

### Version

`pubspec.yaml` → `version: X.Y.Z+CODE`. La CI remplace le `versionCode` par
`1 000 000 + numéro de run` : toujours croissant, jamais réutilisé. Play Console refuse
deux builds au même code.

### Procédure

1. Mettre à jour `version:` dans `pubspec.yaml` (partie sémantique uniquement).
2. Lancer le workflow **APK** (déclenchement manuel). Il enchaîne : analyse, tests,
   décodage des secrets, **validation de `google-services.json`** (paquet
   `com.godepanne.app` obligatoire, JSON illisible = échec), build `production`,
   **vérification de l'APK produit** (`FirebaseInitProvider`, `google_app_id`,
   `POST_NOTIFICATIONS`, canal `missions`), build `staging` avec un Firebase distinct,
   dépôt des artefacts et publication d'une *release* GitHub.
   Le fichier Firebase est supprimé du runner en fin de job, même en cas d'échec.
3. Avant de lancer ce workflow, exécuter `scripts/preflight-production.sh` : il vérifie
   la configuration du binaire **et** l'état du backend distant.
3. Récupérer `dist/Go-Depanne.aab` pour Play Console, `dist/Go-Depanne.apk` pour la
   distribution directe (site, WhatsApp).
4. Sur Play Console : nouvelle version → téléverser l'`.aab` → notes de version →
   déploiement en test interne d'abord.
5. Vérifier après publication : ouverture de l'application, connexion, création d'une
   mission, réception d'une notification.

### Préproduction

`dist/Go-Depanne-staging.apk` ne s'installe pas par-dessus la version de production
(package différent), ce qui permet de tester les deux en parallèle. Il n'est **jamais**
publié sur un store. Il exige `STAGING_GOOGLE_SERVICES_JSON_BASE64` : le workflow refuse
d'utiliser le Firebase de production pour cet APK (contrôle sur `project_id`).

## iOS

### Prérequis (une seule fois)

1. Compte Apple Developer actif, app enregistrée sur App Store Connect avec le bundle
   `com.godepanne.app`.
2. Certificat de distribution + profil App Store, exportés en `.p12`/`.mobileprovision`
   puis encodés en base64 dans les secrets.
3. Clé APNs `.p8` téléversée dans Firebase (Cloud Messaging) — voir `NOTIFICATIONS.md`.
4. `Runner.entitlements` (Release/Profile) fournit `aps-environment = production` et
   `RunnerDebug.entitlements` (Debug) `aps-environment = development`. `Info.plist`
   déclare `UIBackgroundModes = remote-notification`. La capability *Push Notifications*
   doit être active sur l'App ID dans le portail Apple, et **deux profils** doivent
   exister : développement (sandbox) et distribution (production).
5. `PrivacyInfo.xcprivacy` présent (obligatoire), sinon l'envoi échoue avec
   `ITMS-91053/91056`.

### Procédure

1. Workflow **iOS** (manuel) : vérification des secrets, **contrôle des entitlements
   par configuration**, décodage et validation de `GoogleService-Info.plist` (bundle
   `com.godepanne.app` obligatoire), signature, `flutter build ipa`, **vérification de
   l'entitlement signé dans l'IPA** (`scripts/verify-apns-entitlement.sh <ipa> production`),
   envoi automatique sur TestFlight.
2. TestFlight : tester sur **appareil physique** (push, localisation, caméra).
3. App Store Connect : remplir les mentions, joindre les captures (masquer les prix dans
   les captures : voir la note ci-dessous), soumettre.
4. Après approbation : publication manuelle (« Release manually » recommandé) pour
   maîtriser le moment.

### Règles App Store à ne pas réintroduire

- **Aucun achat numérique dans l'application** : Premium et mise en avant sont vendus
  depuis l'espace web professionnel. Ne pas réafficher de prix, de bouton ou de lien de
  paiement, y compris dans les textes de la fiche App Store (règle 2.3).
- Ne pas réintroduire `in_app_purchase` sans offre d'achat intégré validée.
- Le paiement d'une intervention réelle et le règlement de commission restent dans
  l'application (service réel à un tiers, règle 3.1.3(e)).

## Variante de préproduction : ce qui reste à faire

- **iOS** : la variante n'est pas créée côté Xcode (schéma/flavor). En attendant, tester
  en `APP_ENV=staging` demande un build local avec `--dart-define=APP_ENV=staging` et un
  bundle distinct si l'on veut installer les deux applications en parallèle.
- **Backend de préproduction** : aucun projet Supabase de préproduction n'est décrit ici.
  Tant qu'il n'existe pas, l'APK staging ne doit pas être distribué.

## Après chaque publication

1. Consigner la version publiée dans `docs/CHANGELOG-FIXES.md` (une ligne suffit).
2. Vérifier `ops_alerts` et `push_attempts` dans les 24 h.
3. Contrôler les rapports de plantage (symboles Android activés au lot 3,
   `debugSymbolLevel = SYMBOL_TABLE`).
