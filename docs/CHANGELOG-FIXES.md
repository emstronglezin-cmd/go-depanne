# Journal des corrections

Une entrée par lot. Pour chaque lot : ce qui est corrigé, ce qui doit encore être validé
sur un téléphone réel, et les points de vigilance pour la mise en production.

---

## Lot 8 — Derniers risques avant tests sur téléphone (10/12/2026)

Sept risques qui empêchaient de considérer les builds Android/iOS comme testables ont été
corrigés dans le code, pas seulement documentés.

### 1. Firebase obligatoire pour un APK de production (`.github/workflows/apk.yml`)

Avant : sans `GOOGLE_SERVICES_JSON_BASE64`, le workflow se contentait d'un
`::warning::` et publiait un APK **sans aucune notification push**. Il était impossible de
distinguer cet APK d'un build complet depuis la page des releases.
Maintenant : le secret est obligatoire, le JSON est validé
(`scripts/verify-google-services.py` : JSON lisible, `project_info.project_id` présent,
`client[].client_info.android_client_info.package_name == com.godepanne.app`, clé API
présente), le fichier n'est jamais affiché ni déposé en artefact et il est supprimé en
`if: always()`. Après compilation, `scripts/verify-apk-firebase.sh` lit le manifeste
fusionné et la table des ressources de l'APK et **fait échouer le job** si
`FirebaseInitProvider`, `google_app_id`, `POST_NOTIFICATIONS` ou le canal `missions`
manquent. La préproduction utilise un fichier Firebase **distinct**
(`STAGING_GOOGLE_SERVICES_JSON_BASE64`, paquet `com.godepanne.app.staging`) et le workflow
refuse explicitement un fichier pointant sur le projet de production.

Vérifié ici : build production réel avec un `google-services.json` de test →
`APK vérifié : paquet com.godepanne.app, Firebase initialisé, POST_NOTIFICATIONS et canal
« missions » présents` ; même script sur un APK construit **sans** Firebase →
`::error::Ressource google_app_id absente` (échec attendu).

### 2. Firebase Messaging et cycle UIScene (`ios/Runner/AppDelegate.swift`)

`FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()` est désormais appelé
dans `didFinishLaunchingWithOptions`, avant le retour vers `super`, comme l'exige
`firebase_messaging` 17.1.0 (vérifié dans le paquet publié :
`ios/firebase_messaging/Sources/firebase_messaging/include/FLTFirebaseMessagingPlugin.h`,
« Apps that adopt the UIScene lifecycle should call this from
application:didFinishLaunchingWithOptions: before returning »). L'import correct est
`firebase_messaging` (module du plugin), pas `FirebaseMessaging` (SDK natif). `FirebaseApp
.configure()` reste unique et conditionné à `FirebaseApp.app() == nil` ;
`GeneratedPluginRegistrant.register` est conservé.

### 3. Entitlements APNs par configuration (`ios/`)

Avant : `aps-environment = production` dans l'unique `Runner.entitlements`, utilisé par
**toutes** les configurations, y compris Debug. Un build de test n'obtenait ainsi qu'un
jeton de production que Firebase tente de joindre en sandbox : aucune notification.
Maintenant : `RunnerDebug.entitlements` (`development`) pour Debug, `Runner.entitlements`
(`production`) pour Release et Profile, câblés dans `project.pbxproj`.
`scripts/verify-apns-entitlement-config.sh` contrôle la cohérence en CI (sans Xcode) et
`scripts/verify-apns-entitlement.sh` lit l'entitlement **signé** d'une IPA/archive et
échoue si la valeur ne correspond pas au type de build.

### 4. `scripts/preflight-production.sh`

Nouveau script, sans affichage de secret : variables de build (`APP_ENV`, refus de
`USE_LOCAL_BACKEND=true`, refus d'une URL locale/de test, refus d'une clé `sb_secret_`
dans un binaire), fichiers Firebase Android/iOS liés au bon paquet, entitlements APNs,
puis backend : migrations appliquées (contrôle par objets réels du schéma), fonctions Edge
déployées, secrets Edge attendus, buckets `issues`/`kyc`/`avatars` privés, file
`push_outbox` non bloquée, aucun paiement `SUCCESS` sans montant vérifié, rapport de santé.
En local un backend non vérifiable est signalé ; en `--ci` tout manque est un échec.

### 5. `.github/workflows/backend-smoke.yml` + `supabase/tests/staging_backend_test.ts`

Workflow `workflow_dispatch` **uniquement**, qui ne lit que les secrets `STAGING_*` et
**refuse explicitement** une URL contenant la référence de production
(`ymrrjhxzuvjpgnjebnnm`). Tests : connexion et profil, profil d'autrui illisible, pièce KYC
d'un tiers inaccessible, bucket `issues` non public, création/suppression d'un appareil,
appareil d'autrui refusé, mission de test avec position approximative avant affectation
(puis suppression), purge appelable par lots de plus de 100, connexion invalide refusée.
Chaque test nettoie dans un `finally`.

### 6. Cible FCM : identifiant d'installation (FID) au lieu du jeton

`firebase_messaging` 17.1.0 déprécie `getToken()`/`onTokenRefresh()`/`deleteToken()` ;
l'API FCM HTTP v1 déprécie `message.token` au profit de `message.fid`. L'application
utilise `register()`/`onRegistered`/`unregister()`, enregistre le FID avec
`token_kind = 'fid'`, et `dispatch-push` envoie `message.fid` pour ces lignes et
`message.token` pour les anciennes. Migration `20261210120000_push_fid.sql` (colonne +
contrainte + trigger de valeur par défaut). L'insertion retente sans `token_kind` si la
migration n'est pas encore appliquée quelque part.

### 7. Documentation alignée

`README.md`, `PAIEMENT.md`, `docs/SETUP.md`, `docs/RELEASE.md` : plus d'achat numérique
dans le mobile, plus de `claimAdmin` ni de Cloud Functions `europe-west1`, secrets
renommés (`FCM_SERVICE_ACCOUNT_JSON`, `CLEANUP_CRON_SECRET`, `HEALTH_REPORT_SECRET`),
Firebase présenté comme obligatoire, `source = 'web_portal'` explicitement décrit comme
non probant.

### Problèmes de build trouvés et corrigés en vérifiant la CI

1. **`scripts/ios_configure_signing.sh` n'était pas exécutable** dans le dépôt (mode
   100644) : le job iOS échouait sur `Permission denied` avant même de compiler. Corrigé
   (`git update-index --chmod=+x`), idem pour les scripts Python ajoutés.
2. **Xcode trop ancien pour Firebase iOS** : `xcodebuild` échouait sur
   « Dependencies could not be resolved because 'firebase-ios-sdk' >= 13.0.0 contains
   incompatible tools version (6.2.0) ». `firebase_messaging` 17.1.0 exige
   `firebase-ios-sdk` 13.2, qui exige Swift 6.2 (Xcode 26). Le workflow utilise l'image
   macOS la plus récente, sélectionne le Xcode le plus élevé installé et vérifie
   `swift >= 6.2` avec un message d'erreur explicite. Job iOS **vert** ensuite
   (compilation sans signature + contrôle des entitlements).
3. **CI** : `dart format --set-exit-if-changed lib test` est désormais vérifié.

### Constat de déploiement (audit du projet distant)

- Migration `push_fid` appliquée en production le 10/12/2026 (colonne, contrainte,
  trigger et index vérifiés juste après).
- Fonctions Edge **non déployées** : `create-portal-payment`, `cleanup-orphan-files`.
- Secrets Edge **absents** : `FCM_SERVICE_ACCOUNT_JSON`, `HEALTH_REPORT_SECRET`,
  `ALERT_WEBHOOK_URL`, `PUSH_WEBHOOK_SECRET`, `CLEANUP_CRON_SECRET`. Sans
  `FCM_SERVICE_ACCOUNT_JSON`, `dispatch-push` ne peut envoyer **aucune** notification,
  même avec un APK parfaitement configuré.
- Secrets GitHub **`STAGING_*` absents** : le workflow `backend-smoke` s'arrête proprement
  (message explicite, aucun repli sur la production) et l'APK staging n'est pas construit.

### 14/12/2026 — APK de test en un fichier + ménage des workflows

- `apk-test.yml` : **un seul APK** (`Go-Depanne-test.apk`, 32 + 64 bits, même clé de
  signature que la production), publié à la fois comme pièce jointe de la release
  `test-<n>` (téléchargement direct, sans zip) **et** comme artefact du run (le fichier
  n'apparaissait pas dans l'onglet du run auparavant).
- Workflows supprimés : `ios.yml` (aucun secret de signature iOS, dépendances SPM
  bloquées sans Xcode 26 installé) et `backend-smoke.yml` (aucun projet Supabase de
  préproduction, secrets `STAGING_*` absents). Les scripts de vérification APNs restent
  dans `scripts/`.
- Historique nettoyé : 42 runs supprimés, seuls les 2 derniers de chaque workflow conservé
  subsistent. Les workflows supprimés restent récupérables dans l'historique Git.

### 26/11/2026 — Mode maintenance + durcissement sécurité

**Fonctionnalité.** Carte « Mode maintenance » dans le tableau de bord admin : activation,
message libre (280 caractères), état courant et horodatage. Les clients et techniciens
voient un écran de maintenance (déconnexion possible) ; l'administration garde l'accès
complet ; la sortie de maintenance est instantanée (flux temps réel `app_settings`).

**Sécurité — défense en profondeur, tout côté serveur** (`maintenance_mode`) :
- `app_settings` : ligne unique `app`, RLS lecture pour tous les authentifiés,
  **aucune écriture directe** (ni politique RLS d'écriture, ni droits `update/insert/delete`) ;
- unique point d'entrée `set_maintenance()` (SECURITY DEFINER) qui exige
  `is_admin()` **et** une session `aal2` — le claim `aal` du JWT est vérifié dans
  Postgres, pas seulement dans l'interface (faille classique des audits : MFA
  vérifiée côté client uniquement, un jeton `aal1` volé passait) ;
- chaque changement inscrit dans `admin_actions` (journal immuable) : acteur,
  e-mail, action `maintenance_on`/`maintenance_off`, message ;
- déclencheur : suppression interdite, toute autre ligne interdite.

**Côté application.** `ensureAdminMfa` (enrôlement TOTP) est proposé avant toute
modification — l'interface ne peut pas contourner le refus serveur. 4 tests unitaires
ajoutés (`AppSettings`), total 45 tests verts, `flutter analyze` sans reproche.

**À activer dans le tableau de bord Supabase** (non pilotable par l'API du connecteur) :
*Authentication → Policies* → « Leaked password protection » et longueur minimale 8
(le formulaire d'inscription impose déjà 8 caractères côté application).

### Reste à valider sur un téléphone

Réception d'une notification app **fermée**, **en arrière-plan** et **ouverte** (Android
et iOS), tap qui ouvre la mission, autorisation refusée puis accordée, et rotation du FID
après réinstallation.

---

## Lot 7 — CI sur PR, release manuelle, tests d'intégration, surveillance (26/11/2026)

### Ajouté

**1. CI sur chaque *pull request* et sur `main`** (`.github/workflows/ci.yml`) : analyse
`--no-fatal-infos` (échec sur erreur **et** sur avertissement), tests, et deux vérifications
de sécurité qui manquaient totalement :
- aucun fichier de secret versionné (`google-services.json`,
  `GoogleService-Info.plist`, `key.properties`, `.env`, `*.jks`, `*.p8`, `*.p12`,
  `*.mobileprovision`) ;
- aucune adresse Supabase ni clé secrète en dur dans `lib/` (garde-fou du lot 1).
Aucun secret n'est injecté en CI : si le code ne compile plus sans Firebase, la CI le dit.

**2. Publication toujours manuelle.** `apk.yml` et `ios.yml` ne se déclenchent que
manuellement : l'approbation humaine est le point de contrôle. `docs/OPERATIONS.md`
explique comment exiger un second regard (protection de branche + *Environment* GitHub
`production` avec approbateurs).

**3. Tests d'intégration** (`test/integration/smoke_test.dart`, étiquette `integration`) :
connexion et profil, expiration des URL signées du stockage privé, montants lus côté
serveur, refus d'achat de pack numérique depuis l'application, refus d'auto-promotion du
rôle. Ils refusent de s'exécuter contre la production et sont exclus de la CI ordinaire
(`flutter test` les ignore : 41 tests verts, 5 ignorés).

**4. Surveillance réelle** : nouvelle fonction `health-report` qui agrège six signaux
(échecs push, file bloquée, événements SasPay en échec, paiements sans montant vérifié,
KYC en attente, alertes non acquittées) et n'écrit une alerte que s'il y a une anomalie.
Documentation complète : `docs/OPERATIONS.md` (seuils, commandes de correction,
sauvegardes, journalisation).

**5. Secret `PORTAL_ORIGIN` posé** sur le projet : l'espace web professionnel est la seule
origine autorisée à vendre les packs numériques (lot 4).

### À faire par vous (réglages hors dépôt)

1. GitHub → Settings → Branches : protéger `main`, exiger le job `ci.yml` et interdire le
   contournement.
2. GitHub → Settings → Environments : créer `production` avec approbateurs, puis ajouter
   `environment: production` aux workflows de publication.
3. Supabase → Edge Functions → Secrets : poser `HEALTH_REPORT_SECRET` et
   `ALERT_WEBHOOK_URL`, sans quoi `health-report` refuse de répondre et les alertes
   restent en base.
4. Planifier `health-report` (cron horaire) et `dispatch-push` (cron minute) : `pg_cron`
   est absent du projet, voir `NOTIFICATIONS.md` et `docs/OPERATIONS.md`.

### Points de vigilance

- `flutter test` **ignore** les tests d'intégration par défaut : un `0` test exécuté n'est
  pas une régression, mais ce n'est pas non plus une validation du backend.
- `ci.yml` utilise `flutter analyze --no-fatal-infos` : les `info` de dépréciation
  (`material.dart` → `material_ui`) restent tolérés, tout le reste est bloquant.
- La fonction `health-report` est en `verify_jwt = false` **volontairement** (le cron ne
  porte pas de jeton) : elle est protégée par `HEALTH_REPORT_SECRET`. Si ce secret est
  supprimé, elle refuse de répondre — ne pas le retirer « pour tester ».

---

## Lot 6 — Builds signés, variantes, clé Maps, procédure de release (26/11/2026)

### Corrigé

**1. Variante de préproduction Android.** Ajout des *flavors* `production` et `staging`
dans `android/app/build.gradle.kts` : identifiants distincts (`com.godepanne.app` et
`com.godepanne.app.staging`), nom affiché distinct, `versionNameSuffix`. Le package de
débogage n'a plus de suffixe : `google-services.json` ne déclare qu'un identifiant, un
suffixe faisait échouer Firebase en debug.

**2. `versionCode` toujours croissant.** La CI force `1 000 000 + numéro de run` au lieu de
réutiliser le code figé du `pubspec.yaml` : Play Console refuse deux builds au même code.

**3. APK de test corrigé.** `apk-test.yml` construisait un APK `flutter build apk --release`
**sans `--dart-define=APP_ENV` ni Supabase** : l'application retombait sur l'écran
d'indisponibilité. Il construit désormais un vrai build `production` (variante dédiée),
avec garde-fou sur les secrets.

**4. Symboles de plantage.** `debugSymbolLevel = SYMBOL_TABLE` sur le build release : les
rapports Play Console deviennent lisibles (sans eux, des adresses brutes).

**5. Firebase en CI.** Les fichiers `google-services.json` / `GoogleService-Info.plist`
sont décodés depuis les secrets au moment du build et **jamais commités** ; leur absence
n'empêche pas de compiler, elle est signalée par un avertissement.

**6. Clé Maps restreinte documentée.** Procédure complète (restriction par package +
empreinte SHA-1, restriction d'API, clé iOS séparée) dans `docs/SETUP.md` §7 sexies.

**7. Procédure de publication.** Nouveau `docs/RELEASE.md` : secrets requis, étapes
Android et iOS, ce qui est automatisé, ce qui reste manuel, et les règles App Store à ne
pas réintroduire.

### Non réalisable depuis cet environnement

- Aucun Android SDK ni Xcode n'est disponible ici : les builds et archives finales sont
  exécutés par vous (CI ou poste local). Le code Gradle et les workflows ont été relus
  mais non compilés.
- Aucune clé de signature, aucun `.p8`, aucune clé Maps n'a été créée ou inventée.

### Points de vigilance

- La variante **iOS** de préproduction n'existe pas côté Xcode : voir `docs/RELEASE.md`.
- Aucun projet Supabase de préproduction n'est décrit : ne pas distribuer l'APK staging
  avant d'en avoir un.
- La clé Maps doit être restreinte **avant** la publication : sans restriction, elle est
  utilisable par n'importe qui.
- `flutter build apk` sans `--flavor` échoue désormais : c'est voulu, mais tout script ou
  habitude locale doit être mis à jour (`--flavor production`).

---

## Lot 5 — Authentification, comptes bloqués, administration, audit (26/11/2026)

### Corrigé

**1. Un compte bloqué n'était bloqué qu'en apparence.** `profiles.blocked` était vérifié
par l'interface et par quelques RPC, jamais par l'authentification : la personne restait
connectée et pouvait rafraîchir son jeton indéfiniment. Désormais `set_user_blocked` pose
`banned_until` dans `auth.users` (GoTrue refuse toute nouvelle session et tout
rafraîchissement), supprime `auth.sessions` de l'intéressé et notifie le compte.
Débloquer lève `banned_until`.

**2. Élévation de privilège possible.** Le rôle admin vivait dans `profiles.role`, table
modifiable par l'intéressé, et `claim_admin` promouvait quiconque avait un e-mail dans la
liste blanche. Le rôle est maintenant lu dans `app_metadata.role` (écrit uniquement par le
serveur), un déclencheur `profiles_role_guard` interdit toute autre modification du rôle,
`claim_admin` refuse toujours (message explicite) et la promotion passe par
`promote_admin`, réservée à `service_role`. Les administrateurs existants ont été migrés
vers `app_metadata` (2 comptes).

**3. Double authentification exigée pour l'administration.** Nouvelle fonction `admin-ops` :
elle vérifie le jeton, le rôle, l'absence de blocage **et** le niveau `aal2` (facteur TOTP
vérifié). Toutes les actions sensibles (blocage, rôle, KYC, réglages, push) passent par
elle. L'application affiche l'écran d'enrôlement TOTP (`lib/core/admin_mfa.dart`) au lieu
d'une erreur sèche, et le bouton d'auto-promotion a disparu du profil.

**4. Anti-robot et limitation de débit côté base.** Table `rate_limits` + `rate_limit_hit`
(fenêtre glissante d'une minute, SECURITY DEFINER). Appliqué aux écritures réelles :
création de mission (5 / 10 min), notation (3 / h, dans `rate_mission`), création de
paiement (20 / h). Une rafale est refusée par la base, pas par l'interface. Les compteurs
sont purgés (`purge_rate_limits`), à planifier si `pg_cron` est activé.

**5. Audit immuable par les droits.** `admin_actions` était protégée par un déclencheur
seulement. Les droits de table sont désormais explicites : `SELECT` pour les administrés,
aucune écriture pour `authenticated`, tout pour `service_role`. Les blocages et
déblocages y sont journalisés.

**6. Suppression de compte incomplète.** `delete-account` ne supprimait qu'une page de
100 fichiers par bucket : au-delà, les pièces d'identité restaient stockées. La suppression
est paginée jusqu'à épuisement, couvre aussi le bucket `issues`, et échoue proprement
(compte non supprimé) si un fichier ne peut pas être effacé.

**7. Redirections d'authentification.** `Site URL` pointait vers le domaine Supabase au
lieu de l'espace web : corrigé vers `https://go-depanne-espace.vercel.app`, liste de
redirections élargie en conséquence, rotation des jetons de rafraîchissement activée.

### Validé en production

Migrations `auth_hardening` et `auth_hardening_guards` appliquées et vérifiées :
`rate_limits` (RLS, aucune lecture publique), fonctions `is_blocked`, `promote_admin`,
`rate_limit_hit`, `purge_rate_limits`, `guard_profile_role`, `enforce_rate_limit`,
`guard_mission_create`, `guard_payment_create`, `rate_mission` durcie ; déclencheurs
`profiles_role_guard`, `missions_create_guard`, `payments_rate_guard` en place ;
2 administrateurs migrés dans `app_metadata`.

### À valider manuellement

1. Bloquer un compte de test : la personne doit être déconnectée et ne plus pouvoir se
   reconnecter ; la débloquer rend l'accès immédiatement.
2. Tenter une action d'administration sans TOTP : refus `403 mfa_required` ; avec TOTP,
   l'action passe et apparaît dans `admin_actions`.
3. Créer 6 missions en 10 minutes avec le même compte : la 6ᵉ est refusée.
4. Supprimer un compte ayant plus de 100 fichiers KYC : le bucket doit être vide ensuite.
5. Vérifier qu'un administrateur ne peut plus modifier son propre rôle depuis l'app.

### Points de vigilance

- **La double authentification n'est pas facultative** pour l'administration : sans
  facteur TOTP enrôlé, aucune action sensible n'est possible. C'est voulu, mais cela
  demande une action de la part des administrateurs dès la mise en service.
- `mailer_autoconfirm` reste à `true` et le SMTP n'est pas configuré : la réinitialisation
  de mot de passe par e-mail **ne fonctionne pas** tant que le §7 de `docs/SETUP.md` n'est
  pas appliqué.
- `pg_cron` est absent du projet : la purge des compteurs et le cron push
  (`NOTIFICATIONS.md`) doivent être planifiés depuis l'extérieur, ou l'extension activée.
- Les invitations à devenir administrateur passent par un administrateur existant : la
  liste blanche `admin_allowlist` ne suffit plus.

---

## Lot 4 — SasPay idempotent, montants serveur, fin des achats mobiles (26/11/2026)

### Corrigé

**1. Webhook sans idempotence.** Un événement SasPay rejoué (le prestataire réessaie
souvent) pouvait retraiter un paiement : aucune trace des événements reçus. Nouvelle table
`saspay_events` avec index unique `event_key = '<type>:<transaction>'` : un rejeu est
détecté, journalisé et ignoré. Chaque événement (appliqué, ignoré, en échec) est conservé
et les échecs créent une alerte dans `ops_alerts`.

**2. Vérification réelle du montant.** La RPC `apply_payment_success` acceptait tout
montant supérieur ou égal au montant demandé, et les fonctions Edge faisaient de même
(`seen >= payment.amount`). Désormais le montant doit être **strictement égal**, il est
relu chez SasPay (jamais dans la charge utile du webhook), et il est enregistré dans
`payments.provider_amount` pour l'audit.

**3. Double encaissement impossible.** `apply_payment_success` verrouille le paiement
(`for update`), refuse une mission déjà `paid`/`cash`, refuse une transaction SasPay déjà
rattachée à un autre paiement, et un déclencheur empêche un paiement `SUCCESS` de revenir
à un autre état.

**4. Idempotence à la création.** Deux clics simultanés avec la même `idempotencyKey`
provoquaient une erreur 409 sèche. La fonction renvoie maintenant le paiement déjà créé.

**5. Achats mobiles retirés.** Suppression des boutons « Activer Premium » et
« Activer la mise en avant », du code d'achat associé et de l'import `url_launcher` devenu
inutile. Les packs numériques sont vendus **uniquement** depuis l'espace web
professionnel. Côté serveur : `create-saspay-payment` refuse `subscription`/`boost`, un
déclencheur impose `source = 'web_portal'`, et les paiements de packs encore en attente
créés depuis le mobile ont été clos.

**6. Fonction dédiée au portail.** Nouvelle `create-portal-payment` : session requise,
origine en liste blanche exacte (`PORTAL_ORIGIN`, plus de test permissif sur
`*.vercel.app`), montant et durée lus dans `settings`, un seul pack en attente par type,
paiement créé avec `source = 'web_portal'` imposée par le serveur.

**7. Fuite de domaine corrigée.** `isAllowedWebPortal` acceptait toute origine
`https://go-depanne-espace….vercel.app` : un sous-domaine voisin pouvait initier des
paiements marqués « portail ». Remplacé par une liste blanche exacte.

### Validé en production

Migration `saspay_idempotent` appliquée : table `saspay_events` (RLS active, index unique),
4 colonnes d'audit sur `payments`, 2 déclencheurs (état + source numérique), RPC
`apply_payment_success` remplacée. Aucun paiement en base au moment de l'application
(`payments` = 0 ligne) : aucune donnée à reprendre, aucune régression possible.

### À valider avec le prestataire

1. Rejouer deux fois le même webhook de test : une seule écriture comptable attendue.
2. Payer un montant modifié dans la page SasPay : refus attendu (409) et alerte
   `ops_alerts`.
3. Depuis l'espace web pro : Premium puis mise en avant, avec `source = web_portal`.
4. Depuis l'application : aucune trace d'achat possible (bouton absent **et** appel
   serveur refusé).

### Points de vigilance

- `PORTAL_ORIGIN` doit contenir l'origine exacte du portail en production.
- L'espace web pro doit appeler `create-portal-payment` (et non plus
  `create-saspay-payment`) pour les packs : l'ancien chemin est désormais refusé.
- Le retrait des achats mobiles est une **suppression de fonctionnalité assumée** :
  elle est signalée ici et dans `PAIEMENT.md`.
- pgTap (`supabase/tests/03_saspay_idempotent_test.sql`) n'est pas exécutable dans
  l'environnement de développement : à lancer en préproduction avant la mise en service.

---

## Lot 3 — Notifications push réelles (26/11/2026)

### Corrigé

**1. Le push existait sur le papier seulement.** `dispatch-push` ne visait que
`platform = 'android'`, n'était appelé par aucun webhook versionné, et l'application ne
savait ni demander la permission, ni enregistrer son jeton, ni ouvrir une mission au tap.
Aucune notification ne pouvait arriver application fermée.

**2. Application.** Nouveau `lib/services/notification_service.dart` : Firebase initialisé
avant `runApp` (obligatoire pour un tap reçu application fermée), permission demandée
**après la connexion** et non au premier écran, jeton enregistré dans `device_tokens` avec
plateforme / modèle / version, rafraîchissement automatique, jeton supprimé à la
déconnexion **et avant la suppression de compte** (sinon une notification continuerait
d'arriver sur un compte détruit). Trois point d'entrée de tap traités : application fermée
(`getInitialMessage`), arrière-plan (`onMessageOpenedApp`), premier plan (`onMessage`).
L'identifiant de mission est validé comme UUID avant toute navigation.

**3. Dégradation propre.** Sans `google-services.json` / `GoogleService-Info.plist`,
Firebase échoue et le service se désactive : l'application démarre normalement, le push
est inactif. Aucune clé de substitution, jamais.

**4. Serveur.** `dispatch-push` réécrite : envoi Android **et** iOS (APNs), canal Android
`missions` en priorité haute, jeton refusé par FCM invalidé (`invalid_at`) au lieu d'être
supprimé, journal `push_attempts`, alerte `ops_alerts` au-delà de 50 % d'échecs,
`ALERT_WEBHOOK_URL` facultatif.

**5. File d'envoi (nouveau).** Migration `push_delivery` : `push_outbox` alimentée par
trigger à chaque `insert` dans `notifications`, `claim_push_batch()` avec
`FOR UPDATE SKIP LOCKED` (deux exécutions simultanées ne doublent pas un envoi),
`close_push_batch()` avec 5 tentatives espacées de 5 minutes. Plus besoin de configurer un
webhook à la main.

**6. Plateformes.** Android : plugin Google Services appliqué **conditionnellement**,
`minSdk` fixé à 23, variantes `production` / `staging` (`com.godepanne.app` et
`com.godepanne.app.staging`), canal `missions`, symboles de plantage au release.
iOS : `Runner.entitlements` (`aps-environment`), `UIBackgroundModes = remote-notification`
rétabli (il avait été retiré tant que le push n'existait pas), jeton APNs transmis à
Messaging dans `AppDelegate`. Suppression de la permission Android `READ_MEDIA_IMAGES`,
inutile avec le sélecteur système.

### Validé en production

Migration `push_delivery` appliquée et vérifiée : 3 tables (`push_outbox`,
`push_attempts`, `ops_alerts`), RLS active sur les trois, 4 fonctions, 2 triggers,
`device_tokens` enrichie, 41 notifications historiques reprises en file puis **marquées
comme déjà traitées** (aucune rafale de push rétroactifs). `dispatch-push` redéployée
(version 3).

### À valider sur téléphone réel

1. Android : accepter les notifications, vérifier `device_tokens`, fermer l'app, provoquer
   une mission, constater l'arrivée (≤ 1 min) et l'ouverture de la bonne mission au tap.
2. iOS : mêmes étapes sur **appareil physique** (le simulateur ne reçoit pas de push).
3. Réinstaller l'application : l'ancien jeton doit basculer en `invalid_at` après un envoi,
   sans bloquer les suivants.
4. Se déconnecter : `device_tokens` ne doit plus contenir le jeton de l'appareil.

### Correctifs de compilation (vérification avant build)

- **Gradle** : un bloc `if` avait été placé dans `plugins { }` de
  `android/app/build.gradle.kts`, ce qu'un script Gradle n'autorise pas — le build Android
  aurait échoué à la configuration. Le plugin Google Services est désormais appliqué
  conditionnellement hors du bloc (`apply(plugin = ...)`), avec un message explicite quand
  `google-services.json` est absent.
- **iOS** : `AppDelegate.swift` importait Firebase sans garde ; sans
  `GoogleService-Info.plist` (cas d'un contributeur ou d'un runner sans secrets) l'appel
  `FirebaseApp.configure()` levait une exception au démarrage. Les imports et appels sont
  maintenant protégés par `#if canImport(...)` et par la présence du fichier dans le
  bundle ; le jeton APNs n'est transmis que si Firebase a réellement démarré.

### Points de vigilance

- Le cron doit être posé une fois (`NOTIFICATIONS.md`) : **sans cron, la file ne se vide
  pas** et aucune notification ne part, même si tout le reste est correct.
- `FCM_SERVICE_ACCOUNT_JSON` absent → `dispatch-push` répond 412 et ne prétend pas avoir
  envoyé. C'est voulu.
- Le README de Firebase ne doit jamais être copié dans Git : la CI décode
  `GOOGLE_SERVICES_JSON_BASE64` / `GOOGLE_SERVICE_INFO_PLIST_BASE64`.
- La variante Android et `APP_ENV` doivent correspondre (package différent en staging).

---

## Lot 1 — Environnements et fin du fallback local (26/11/2026)

### Corrigé

**1. Trois environnements.** `lib/core/app_env.dart` définit `development`, `staging`,
`production`, sélectionnés par `--dart-define=APP_ENV=...`. Une valeur inconnue lève
`ConfigError` au démarrage au lieu de retomber sur un mode permissif.

**2. Plus de valeurs de production en dur.** `lib/core/supabase_config.dart` n'a plus de
`defaultValue` pour `SUPABASE_URL` et `SUPABASE_PUBLISHABLE_KEY`. `problems()` liste les
manques (URL absente, non https, valeur d'exemple, clé `sb_secret_*` ou `service_role`) et
`validate()` refuse le démarrage en production. Une clé secrète embarquée est explicitement
détectée.

**3. Fin du fallback silencieux.** Le mécanisme fautif était `bool get _local => !BackendGate.ready`
répété dans 5 services : une panne réseau suffisait à simuler paiements, missions et KYC.

- Nouveau `lib/core/local_backend_scope.dart` : le magasin local n'existe que s'il a été
  **installé au démarrage**, et `install()` lève `ConfigError` en production.
- `BackendGate` ne décide plus du stockage ; il ne porte que l'état de santé du serveur
  (`ready`, `failure`, `userMessage`) et n'expose jamais le détail technique à l'utilisateur.
- Les services consultent `LocalBackendScope.isInstalled`, plus l'échec de Supabase.

**4. Opérations sensibles interdites en local.** `SensitiveOperations.blocked` énumère ce qui
ne doit jamais être simulé : paiements (`createPayment`, `verifyPayment`, `confirmPaymentOtp`,
`declareCashPayment`), KYC (`submitKycDossier`, `saveKycDraftSide`, `clearKycSide`,
`reviewKycDossier`), authentification et session (`deleteMyAccount`), administration
(`setUserBlocked`, `claimAdmin`), plus les transitions de mission et l'acceptation des CGU.
`FunctionsClient` lève une erreur explicite hors ligne, et `PendingActionsQueue.enqueue`
refuse ces opérations.

**5. File d'attente limitée aux actions non sensibles.** `lib/core/pending_actions.dart`
persiste les messages de mission, la disponibilité, les réglages dépanneur, la position et
les accusés de lecture. Capacité 100 entrées, erreurs explicites.

**6. Écran « Serveur temporairement indisponible ».** `ServerGate` (dans `lib/app.dart`)
bloque toute l'application en production quand le serveur n'est pas joignable, avec bouton
**Réessayer** et la liste des actions en attente. Aucune donnée locale n'est affichée.

**7. Bug réel trouvé par les tests.** Hors ligne, `AuthService.currentUid` appelait
`Supabase.instance` non initialisé : le SDK levait une assertion et **l'application
plantait au démarrage** au lieu d'afficher l'écran d'indisponibilité. Les getters `_db` des
5 services et `currentUid` / `watchSession` sont désormais gardés.

**8. Documentation.** `docs/SETUP.md` (toutes les variables, secrets, procédures Firebase /
APNs / SasPay / SMTP / Maps) et `.env.example` créés.

### Tests

| Fichier | Ce qui est prouvé |
|---|---|
| `test/app_env_test.dart` (12 cas) | lecture des environnements, alias, refus d'une valeur inconnue, configuration Supabase incomplète / non https / clé secrète, `validate()` bloquant en production seulement, masquage de clé |
| `test/no_local_fallback_test.dart` (7 cas) | `install()` impossible en production ; `FunctionsClient` lève pour **toutes** les opérations sensibles ; aucun flux local ; disponibilité dépanneur refusée hors ligne ; file limitée aux actions non sensibles et bornée à 100 ; relance qui échoue proprement ; diagnostic sans fuite de secret |

`flutter analyze` : 0 erreur, 0 avertissement (15 `info` de dépréciation préexistantes sur
`package:flutter/material.dart`). `flutter test` : **23 tests verts**.

### À valider sur matériel réel

- [ ] Avion activé, app relancée en build `APP_ENV=production` : l'écran d'indisponibilité
      apparaît, aucun écran de données, le bouton Réessayer repart dès le réseau revenu.
- [ ] Même test en `development` : le magasin local est bien utilisé et la bannière de
      diagnostic est visible.
- [ ] Build volontairement sans `SUPABASE_URL` en `APP_ENV=production` : le démarrage doit
      s'arrêter avec un message clair (pas un écran blanc).
- [ ] Paiement lancé hors ligne : message d'erreur explicite, aucun « succès » simulé.

### Points de vigilance

- Les workflows `apk.yml`, `apk-test.yml` et `ios.yml` doivent désormais passer
  `--dart-define=APP_ENV=...` et `SUPABASE_*` : sans cela le build de production échoue au
  démarrage (comportement voulu). Mise à jour des workflows prévue au lot 6/7.
- `LocalStore` reste le magasin des tests et du développement : il n'a pas été supprimé.

### Reste à faire (lots suivants)

Lots 2 à 7 : confidentialité du stockage et géolocalisation, push réels, paiements
idempotents, authentification/admin/suppression de compte, builds, CI et tests d'intégration.

---

## Lot 2 — Confidentialité du stockage et de la géolocalisation (26/11/2026)

### Corrigé

**1. Photos de panne privées.** Le bucket `issues` est désormais `public = false` (la
migration d'audit précédente le faisait déjà mais les politiques laissaient lire la table
`missions` en entier, donc les chemins photo). La lecture de `storage.objects` est limitée
au **client propriétaire**, au **dépanneur affecté** et aux **admins**. L'app ne fabrique
plus d'URL publique : `StorageService.downloadUrl()` crée une **URL signée de 10 minutes
maximum** (paramètre plafonné, impossible à rallonger depuis le client).

**2. Nettoyage des métadonnées avant envoi.** `ExifStripper` retire les segments APP1/APP2/
APP13/COM d'un JPEG, les chunks `tEXt`/`iTXt`/`zTXt`/`eXIf` d'un PNG et les chunks
`EXIF`/`XMP` d'un WebP : aucune coordonnée GPS ni identifiant d'appareil ne part chez le
serveur. Vérifié par test sur des fichiers binaires construits à la main (segment APP1 bien
supprimé, pixels et marqueur EOI conservés).

**3. Contrôles de fichier.** Taille maximale **5 Mo**, MIME **réel** déduit de la signature
binaire (un HTML ou SVG renommé `.jpg` est refusé), refus explicite de SVG, HTML, JS, ZIP,
PDF et exécutables, quota de **3 photos par mission**. Le serveur applique les mêmes règles :
bucket limité à 5 Mo et à trois MIME, trigger `guard_issue_object` (quota + MIME) sur
`storage.objects` — l'UI n'est plus la seule barrière.

**4. KYC vérifié.** Politiques du bucket `kyc` revues et couvertes par un test SQL : le
dépanneur A ne lit aucune pièce du dépanneur B (comptage renvoyant 0), lit bien la sienne.

**5. Position approximative avant acceptation.** Nouvelles colonnes `public_lat`,
`public_lng` (arrondi ~500 m par `approx_coordinate`), remplies par trigger. La vue
`open_missions_view` (diffusion) n'expose que la position arrondie, la ville et la
description : ni adresse, ni téléphone, ni coordonnées exactes. La politique
`missions_select` n'autorise plus un dépanneur non affecté à lire la table : il passe par la
vue.

**6. Adresse exacte réservée, révoquée à la clôture.** `can_see_exact_address()` renvoie vrai
pour le client, l'admin, et le dépanneur **affecté pendant** `accepted`/`en_route`/
`in_progress` uniquement. Testé : vrai pendant la mission, faux après `completed`, et
`address_revoked_at` horodaté à l'annulation.

**7. Suivi de position arrêté en arrière-plan.** `LocationTrackingPolicy` +
`LocationLifecycleGuard` : suspension immédiate au passage en arrière-plan, sauf **mission
active ET consentement explicite** (`LocationProvider.saveConsent`, persisté et révocable
depuis l'écran de mission). `LocationProvider.refresh()` ne fait plus rien quand le suivi est
suspendu.

**8. Rétention et fichiers orphelins.** Colonne `retention_until` (180 jours, posée par
trigger), file `storage_cleanup_queue` alimentée par `queue_orphan_files()`, et nouvelle
fonction Edge `cleanup-orphan-files` qui dépile par lots de 100 jusqu'à épuisement avec
journalisation dans `storage_cleanup_log`.

### Migration appliquée

`privacy_storage_geo` exécutée sur le projet `ymrrjhxzuvjpgnjebnnm` et vérifiée :
`issues_public = false`, `kyc_public = false`, 3 triggers créés, 2 vues créées, 0 mission
existante à reprendre (base sans mission au moment de l'application).

### Tests

- `test/storage_privacy_test.dart` (13 cas) : suppression EXIF/JPEG/PNG, refus SVG/HTML/
  exécutables, limites 5 Mo / 3 photos / 600 s, visibilité adresse selon le statut,
  `withoutExactAddress`, politique de suivi en arrière-plan.
- `supabase/tests/02_privacy_storage_geo_test.sql` (14 assertions pgTAP) : buckets privés,
  isolation KYC et photos entre utilisateurs, absence de coordonnées exactes pour un
  dépanneur non affecté, révocation après clôture, quota et MIME côté serveur.

### À valider sur téléphone

- [ ] Photo de panne : elle s'affiche pour le client et le dépanneur affecté, et l'URL
      expire au bout de 10 minutes (réouverture de l'écran → nouvelle URL).
- [ ] Coller l'URL d'une photo dans un navigateur **sans session** → accès refusé.
- [ ] Un dépanneur non affecté ne voit que « Secteur approximatif · Ville » sur la carte de
      diffusion, jamais l'adresse ni le bouton d'appel.
- [ ] Après acceptation, l'adresse et l'appel apparaissent ; après clôture, ils
      disparaissent.
- [ ] Mettre l'app en arrière-plan sans consentement : la pastille de localisation du
      téléphone disparaît.

### Points de vigilance

- `missions.photo_url` contient désormais un **chemin** (`issues/<mission>/issue_1.jpg`) et
  non plus une URL publique : c'est voulu. Les anciennes lignes contenant une URL `https://`
  restent lisibles telles quelles (`downloadUrl` les laisse passer) : à nettoyer en une
  passe quand vous voudrez.
- `open_missions_view` est en `security_invoker = false` : elle lit les colonnes privées avec
  les droits de son propriétaire et n'expose que les colonnes listées. Toute nouvelle
  colonne doit être ajoutée explicitement.

---

## Correction transverse — workflows Android/iOS après le lot 1 (26/11/2026)

Le lot 1 rend `APP_ENV` obligatoire : les workflows existants produisaient donc un APK en
mode **développement** (magasin local) sans le dire.

- `apk.yml` : étape de garde-fou (échec si `SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY`
  manquent), puis `APP_ENV=production` + `SUPABASE_*` + `MAPS_API_KEY` passés aux trois
  builds (APK, split-per-abi, AAB).
- `apk-test.yml` : devient explicitement un APK de **démonstration** (`APP_ENV=development`),
  produit et déposé comme artefact `go-depanne-demo` — jamais publiable sur un store.
- `ios.yml` : la vérification compile avec `APP_ENV=staging` et des valeurs de substitution
  clairement nommées (aucun secret inventé), l'archive TestFlight exige `APP_ENV=production`
  et refuse de partir si `SUPABASE_*` manque (`: "${VAR:?}"`).

Secrets à ajouter côté GitHub : `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` (voir
`docs/SETUP.md` §4).
