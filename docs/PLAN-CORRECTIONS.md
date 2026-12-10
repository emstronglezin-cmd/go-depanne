# Plan de correction — 7 lots

État de départ mesuré le 26/11/2026, branche `main` :

- `flutter pub get` OK (Flutter stable 3.50.2 / Dart 3.14.2).
- `flutter analyze` → **0 erreur**, 14 `info` de dépréciation (`package:flutter/material.dart`), préexistantes.
- `flutter test` → **5 tests verts** (money, kyc_and_ledger, formatters, local_store).
- 4 152 lignes de SQL sur 11 migrations, 7 fonctions Edge, 9 900 lignes de Dart sur 40 fichiers.

Chaque lot se termine par : `flutter analyze` sans erreur, `flutter test` vert, commit
conventionnel, mise à jour de `docs/CHANGELOG-FIXES.md`.

---

## LOT 1 — Environnements et fin du fallback local

**Constat du code existant.** `SupabaseConfig` porte en dur l'URL et la clé du projet de
production. Les 5 services (`auth`, `mission`, `technician`, `admin` + `functions_client`)
basculent sur `LocalStore` dès que `BackendGate.ready` est faux — donc sur une simple panne
réseau, un paiement ou une mission peut être « simulé » localement sans que l'utilisateur le
sache. `BackendGate` est un compteur statique global, pas une décision d'environnement.

**Choix d'architecture.** La disponibilité locale devient une **injection décidée au
démarrage** (`LocalBackendScope.install()`), et non plus la conséquence d'un échec Supabase.

| Fichiers | Nature |
|---|---|
| `lib/core/app_env.dart` (nouveau) | `AppEnv { development, staging, production }`, lecture `APP_ENV`, validation, exception `ConfigError` |
| `lib/core/supabase_config.dart` | suppression des valeurs de production par défaut ; exige URL + clé ; `validate()` |
| `lib/core/local_backend_scope.dart` (nouveau) | point d'injection unique du `LocalStore` |
| `lib/core/backend_gate.dart` | devient un état de santé (`ready`, `failure`, `retry()`), plus une bascule de stockage |
| `lib/services/{auth,mission,technician,admin}_service.dart`, `functions_client.dart`, `storage_service.dart`, `notification_service.dart` | `_local` = présence d'un backend local injecté ; plus aucune détection d'échec |
| `lib/services/pending_actions_queue.dart` (nouveau) | file des actions **non sensibles** hors ligne (persistée) |
| `lib/features/settings/backend_unavailable_page.dart` (nouveau) | écran « Serveur temporairement indisponible » + Réessayer |
| `lib/main.dart`, `lib/app.dart` | validation au démarrage, injection, écran d'indisponibilité |
| `test/app_env_test.dart`, `test/no_local_fallback_test.dart` (nouveaux) | environnement + absence de repli silencieux |
| `docs/SETUP.md`, `docs/CHANGELOG-FIXES.md`, `.env.example` (nouveaux) | documentation |

**Migrations :** aucune.

**Risques de régression.** (a) Un `--dart-define` oublié casse désormais le démarrage en
production — c'est l'objectif, mais il faut mettre à jour `apk.yml`, `apk-test.yml`,
`ios.yml` **et** documenter les commandes de build. (b) Les tests existants utilisent
`LocalStore.instance` : ils doivent installer explicitement le backend local, sinon ils
testent le mode production. (c) `storage_service` renvoyait un chemin de fichier local quand
le backend était absent : en production il doit lever.

---

## LOT 2 — Confidentialité stockage et géolocalisation

**Constat.** Le bucket `issues` est repassé `public = false` par la migration d'audit, mais
les photos de panne sont écrites dans `missions.photo_url` en clair et lisibles par les
dépanneurs en broadcast. Les coordonnées exactes (`missions.lat/lng`) sont exposées à tout
dépanneur qui voit la mission `pending`. Aucune purge des fichiers orphelins.

| Éléments | Détail |
|---|---|
| Migration `..._privacy_storage_geo.sql` | bucket `issues` privé ; `missions.public_lat/public_lng` arrondis (~500 m) ; vue/RPC `missions_nearby()` sans coordonnées exactes ; RLS sur `missions` distinguant « dépanneur non affecté » et « affecté » ; accès adresse exacte révoqué à la clôture ; `storage.objects` : lecture limitée au client, au dépanneur affecté et aux admins |
| Migration `..._retention_cleanup.sql` | colonne `expires_at`, fonction `cleanup_orphan_files()` + `pg_cron` |
| `lib/services/storage_service.dart` | suppression EXIF, contrôle MIME réel + taille 5 Mo + dimensions + quota par mission, refus SVG/HTML/exécutables, URL signées 10 min |
| `lib/services/location_service.dart`, `lib/providers/location_provider.dart` | arrêt du suivi en arrière-plan sauf mission active consentie |
| `test/sql/07_storage_rls_test.sql` | A ne lit pas les fichiers de B ; mission tierce illisible |

**Risques.** Changer `photo_url` en chemin privé impose de migrer les URL existantes et de
passer par `downloadUrl()` partout (client + admin). L'arrondi de position doit rester
compatible avec le calcul de distance côté serveur (`distance_km` sur les colonnes
publiques, pas exactes).

---

## LOT 3 — Notifications push réelles

**Constat.** `notification_service.dart` est un bouchon (3 méthodes vides). `device_tokens`
existe déjà avec RLS. `dispatch-push` filtre les appareils Android.

| Éléments | Détail |
|---|---|
| `pubspec.yaml` | + `firebase_core`, `firebase_messaging` ; retrait des dépendances de notification non utilisées |
| `lib/services/notification_service.dart` | permission après connexion, token FCM, upsert `device_tokens`, `onTokenRefresh`, purge à la déconnexion/suppression |
| `lib/main.dart` | `Firebase.initializeApp` avant `runApp`, handler background top-level |
| `android/app/build.gradle.kts`, `AndroidManifest.xml`, `res/values` | plugin Google Services conditionnel, `POST_NOTIFICATIONS`, canal, icône, son |
| `ios/Runner/{AppDelegate.swift,Info.plist,Runner.entitlements}` | Push + Background Modes, délégation APNs |
| `supabase/functions/dispatch-push/index.ts` | Android **et** iOS, purge des tokens invalides, logs |
| `lib/app.dart` | tap → `MissionDetailPage` depuis les 3 états (fermé / arrière-plan / premier plan) |
| Migration `..._device_tokens_push.sql` | colonnes `platform`, `device_model`, `last_seen`, `invalid_at` |

**Risques.** `google-services.json` et `GoogleService-Info.plist` sont interdits en Git :
le plugin Gradle doit tolérer leur absence (build sans push) et la CI les injecte par secret.
Un tap sur notification ne doit pas ouvrir un écran si l'utilisateur n'est pas le client ou
le dépanneur de la mission (contrôle de rôle).

---

## LOT 4 — Paiements SasPay fiables et idempotents

**Constat.** `create-saspay-payment` accepte un montant du client, aucune clé
d'idempotence, pas de verrou sur la ligne de paiement ; `saspay-webhook` ne déduplique pas ;
`apply_payment_success` n'est pas prouvé idempotent ; `source=web_portal` est cru sur
parole.

| Éléments | Détail |
|---|---|
| `create-saspay-payment/index.ts` | montant calculé serveur uniquement, rôle + relation mission vérifiés, plafond, clé d'idempotence, refus de 2ᵉ transaction active |
| `saspay-webhook/index.ts` | signature, table `saspay_events` (unique `event_id`), comparaison montant/devise/type/référence, 2xx rapide, file `saspay_retry_queue` |
| `verify-saspay-payment/index.ts` | ne croit jamais le retour mobile, `SELECT … FOR UPDATE`, appel de vérification SasPay |
| Migration `..._payments_idempotency.sql` | `payments.idempotency_key`, `payments.provider_tx_id` unique, `saspay_events`, `saspay_retry_queue`, `apply_payment_success` verrouillant + idempotente |
| Nouvelle fonction `create-portal-payment` | portail web séparé, origine vérifiée côté serveur |
| `test/sql/…`, `supabase/functions/_tests/` | succès, échec, double webhook, montant falsifié, accès non autorisé, double appel concurrent |

**Décision à valider (point 8).** Option retenue : **retirer `in_app_purchase` et tout bouton
d'achat numérique de l'app mobile**. Justification : implémenter Play Billing + StoreKit
correctement demande deux produits validés dans chaque console, une validation serveur des
reçus et une revue Apple/Google ; ce chantier n'est pas nécessaire pour que l'app soit
conforme (l'offre est déjà masquée sur iOS et reste vendable sur le web). Le retrait du
bouton côté Android est une **suppression de fonctionnalité** : elle est signalée ici et
documentée dans le changelog, avec la procédure de retour arrière (réintroduire le flag
`allowInAppDigitalSaspay` + un provider IAP).

**Risques.** Toute modification de `apply_payment_success` touche l'argent réel : chaque
changement doit être couvert par un test SQL sur base jetable. Ne pas rejouer la migration
sur la production sans sauvegarde.

---

## LOT 5 — Auth, admin, suppression de compte

| Éléments | Détail |
|---|---|
| `docs/SETUP.md` | SMTP, modèles d'e-mails FR, redirections `godepanne://login-callback` (Supabase / Android intent-filter / iOS CFBundleURLTypes) |
| Migration `..._rate_limits_and_bot.sql` | `rate_limits` (email, téléphone, appareil), RPC `check_rate_limit`, protection anti-bot à l'inscription |
| Migration `..._blocked_enforcement.sql` | `is_blocked()` vérifié dans toutes les RPC + RLS ; test direct API |
| Migration `..._admin_metadata_mfa.sql` | rôle en `app_metadata`, MFA obligatoire, désactivation de `claim_admin`, retrait des actions sensibles de l'app publique |
| Migration `..._immutable_audit.sql` | `admin_audit_log` append-only (trigger anti-update/delete) |
| `supabase/functions/delete-account/index.ts` | pagination complète des fichiers, sous-dossiers, contrôle des réponses, purge `device_tokens`, révocation des sessions, anonymisation des écritures financières |
| `test/sql/…` | compte bloqué, compte > 100 fichiers |

**Risques.** Le passage du rôle en `app_metadata` casse les comptes admin existants : la
migration doit migrer les rôles actuels avant de retirer `claim_admin`. La MFA peut
verrouiller l'admin hors de sa propre console : prévoir une procédure de secours documentée.

---

## LOT 6 — Builds Android et iOS

| Éléments | Détail |
|---|---|
| `android/app/build.gradle.kts` | `minSdk = 23` explicite, `bundle` signé, `flavor staging`, `READ_MEDIA_IMAGES` retirée si le sélecteur système suffit, `debugSymbolLevel` |
| `android/app/src/*` | manifestes par variante, restriction Maps au package + SHA-256 (documentée) |
| `ios/Runner` | entitlements push, descriptions FR, test du callback d'auth et du retour SasPay |
| `docs/RELEASE.md` | procédure complète de build et publication |

**Risques.** Les flavors Android déplacent les chemins de sortie : `apk.yml` et les commandes
documentées doivent suivre.

---

## LOT 7 — Tests et CI

| Éléments | Détail |
|---|---|
| `.github/workflows/ci.yml` | PR + `main` : pub get, analyze, test + couverture, validation SQL, tests fonctions, détection de secrets, format |
| `.github/workflows/release.yml` | manuel + approbation humaine : APK test, AAB signé, build iOS, artefacts, notes |
| `integration_test/` | parcours complets (inscription, KYC, mission, acceptation concurrente, chat, paiements, avis, blocage, suppression) |
| `lib/core/logger.dart` + alertes | journalisation et remontée des échecs paiement/webhook |

**Risques.** Les tests d'intégration exigent un backend réel : ils tournent en option
(secret `SUPABASE_TEST_*` présent) et sont ignorés sinon, pour ne pas bloquer la CI.

---

## Ordre d'exécution retenu

1 → 2 → 3 → 4 → 5 → 6 → 7. Les lots 1 et 2 touchent les fondations (environnement,
stockage, RLS) et conditionnent les lots suivants ; le lot 4 est le plus risqué et vient
après la sécurisation des accès.
