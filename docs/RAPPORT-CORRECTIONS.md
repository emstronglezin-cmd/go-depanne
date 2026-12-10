# Rapport final — 7 lots de corrections

État au 26 novembre 2026, branche `main`, aucun *push* effectué.

| Lot | Commit | Vérifié ici | Appliqué en production |
|---|---|---|---|
| 1 — Environnements | `6869d60` | oui | — (code seul) |
| 2 — Confidentialité stockage et géo | `9933984` | oui | migration `privacy_storage_geo` |
| — CI alignée sur `APP_ENV` | `6045e94`, `93244a8` | oui | — |
| 3 — Push réels | `ac71d2a` | oui | migration `push_delivery`, `dispatch-push` v3 |
| 4 — SasPay idempotent | `77e19d6` | oui | migration `saspay_idempotent` |
| 5 — Authentification, admin, audit | `c7212f6` | oui | migrations `auth_hardening`, `auth_hardening_guards`, `admin-ops` v1 |
| 6 — Builds, variantes, Maps | `17b5acc` | partiel (pas de SDK) | — |
| 7 — CI, release, tests, alertes | `7eec7f0` | oui | `health-report` v1 |

`flutter analyze` : 0 erreur, 0 avertissement (16 `info` de dépréciation `material.dart`).
`flutter test` : 41 verts, 5 ignorés (tests d'intégration, hors CI par conception).

## Critère par critère

### Lot 1 — Environnements
- ✅ Trois environnements (`development`, `staging`, `production`) via `--dart-define=APP_ENV`.
- ✅ Plus aucune valeur Supabase de production par défaut : le build échoue si la config manque.
- ✅ Aucun repli `LocalStore` en production : `LocalBackendScope.install()` lève `ConfigError`.

### Lot 2 — Stockage et données personnelles
- ✅ Buckets `issues` et `kyc` privés, URL signées limitées à 10 minutes.
- ✅ EXIF retiré avant envoi, MIME réel vérifié, taille plafonnée à 5 Mo, quotas.
- ✅ RLS `kyc` : le dépanneur ne lit que ses propres pièces ; l'admin seul voit tout.
- ✅ Position approximative (~500 m) avant acceptation, adresse exacte révélée seulement
  au dépanneur affecté en `accepted`/`en_route`/`in_progress`.
- ✅ Suivi en arrière-plan uniquement avec consentement explicite.
- ✅ Rétention 180 jours et file d'orphelins (`cleanup-orphan-files`).
- ⚠️ pgTap non exécutable ici : à lancer en préproduction.

### Lot 3 — Notifications push
- ✅ Firebase réel côté application (Android + iOS), initialisé avant `runApp`.
- ✅ Permission demandée après connexion, jamais au premier écran.
- ✅ Jeton enregistré dans `device_tokens`, rafraîchi, supprimé à la déconnexion **et**
  avant la suppression de compte.
- ✅ Deep link `missionId` traité dans les trois états (fermé, arrière-plan, premier plan),
  identifiant validé comme UUID.
- ✅ `dispatch-push` envoie vers Android **et** iOS (APNs), invalide les jetons refusés,
  journalise dans `push_attempts`, alerte au-delà de 50 % d'échecs.
- ✅ File `push_outbox` alimentée par trigger, `claim_push_batch` avec
  `FOR UPDATE SKIP LOCKED` : pas de double envoi.
- ✅ Documentation du déclenchement (`NOTIFICATIONS.md`).
- ⚠️ Sans cron planifié, la file ne se vide pas : réglage hors dépôt.
- ⚠️ Sans `google-services.json` / `GoogleService-Info.plist`, le push reste inactif
  (dégradation propre, aucune clé inventée).

### Lot 4 — SasPay
- ✅ `saspay_events` avec index unique : événement rejoué = ignoré, jamais retraité.
- ✅ `FOR UPDATE` sur le paiement, transaction SasPay non réutilisable.
- ✅ `apply_payment_success` idempotente, montant **strictement égal**, refus d'une mission
  déjà réglée, refus de retour en arrière depuis `SUCCESS`.
- ✅ Montants calculés côté serveur (jamais depuis l'application ni le navigateur).
- ✅ `create-portal-payment` séparée pour l'espace web, origine en liste blanche exacte.
- ✅ Tests : `supabase/tests/03_saspay_idempotent_test.sql` (pgTap) + `test/payment_guard_test.dart`.
- ✅ `in_app_purchase` retiré, boutons d'achat mobiles supprimés — **suppression de
  fonctionnalité documentée** (`PAIEMENT.md`, CHANGELOG lot 4).

### Lot 5 — Authentification et administration
- ✅ SMTP et redirections : `Site URL` corrigée, procédure complète documentée (§7 de
  `docs/SETUP.md`). ⚠️ L'envoi d'e-mails n'est **pas** activé (pas de SMTP configuré) :
  pas de réinitialisation par e-mail tant que ce n'est pas fait.
- ✅ Limitation de débit réelle en base (mission 5/10 min, notation 3/h, paiement 20/h) et
  anti-robot sur ces écritures.
- ✅ Compte bloqué réellement bloqué : `banned_until` + suppression des sessions.
- ✅ Admin en `app_metadata` + double authentification obligatoire (`aal2`).
- ✅ Audit immuable : `admin_actions` en lecture seule pour les utilisateurs, écriture
  réservée au serveur, blocages et rôles journalisés.
- ✅ `delete-account` paginé sur tous les buckets, échec explicite en cas de fichier non
  supprimé.

### Lot 6 — Builds
- ✅ Variantes Android `production` / `staging` (packages distincts, noms distincts).
- ✅ `versionCode` toujours croissant en CI.
- ✅ Clé Maps restreinte : procédure complète (§7 sexies).
- ✅ `docs/RELEASE.md` : secrets requis, étapes Android et iOS, limites connues.
- ⚠️ Builds signés non exécutés ici : aucun Android SDK ni Xcode dans cet environnement.
  Vous exécutez les archives finales.
- ⚠️ Variante iOS de préproduction non créée côté Xcode (documenté).

### Lot 7 — CI et exploitation
- ✅ CI sur chaque *pull request* et sur `main` : analyse, tests, contrôle des secrets
  versionnés et des adresses de production.
- ✅ Publication manuelle uniquement (approbation humaine) ; procédure d'approbation
  documentée (protection de branche + *Environment*).
- ✅ Tests d'intégration contre un vrai backend, interdits sur la production.
- ✅ Journalisation (`push_attempts`, `saspay_events`, `admin_actions`, `ops_alerts`) et
  alertes (`health-report`, `ALERT_WEBHOOK_URL`).
- ⚠️ `HEALTH_REPORT_SECRET` et `ALERT_WEBHOOK_URL` à poser, cron à planifier.

## Ce qui reste à votre main

1. **Secrets GitHub** : signature Android, signature iOS, App Store Connect,
   `GOOGLE_SERVICES_JSON_BASE64`, `GOOGLE_SERVICE_INFO_PLIST_BASE64`, `MAPS_API_KEY`,
   `STAGING_SUPABASE_*`.
2. **Secrets Supabase** : `FCM_SERVICE_ACCOUNT_JSON`, `HEALTH_REPORT_SECRET`,
   `ALERT_WEBHOOK_URL`, `PUSH_WEBHOOK_SECRET` (facultatif).
3. **Crons** : `dispatch-push` (chaque minute) et `health-report` (chaque heure) —
   `pg_cron` est absent du projet.
4. **Clé APNs** dans Firebase, capability *Push Notifications* sur l'App ID.
5. **SMTP** pour activer les e-mails, puis `mailer_autoconfirm = false`.
6. **Google Cloud** : restriction de la clé Maps (package + empreinte SHA-1).
7. **GitHub** : protection de `main`, *Environment* `production` avec approbateurs.
8. **Builds et archives finaux**, puis validation sur téléphone réel (points listés dans
   chaque entrée de `docs/CHANGELOG-FIXES.md`).

## Limites assumées

- Aucun test pgTap n'a pu être exécuté (pas de Docker/PostgreSQL local) : les fichiers sont
  fournis pour la préproduction.
- Aucun build Android/iOS n'a été réalisé : Gradle, workflows et Xcode ont été relus et
  vérifiés syntaxiquement (`yaml.safe_load`), pas compilés.
- Aucune clé, aucun secret de substitution n'a été créé. Les valeurs posées en production
  viennent de vous ou étaient déjà présentes.
- Les décisions de retrait de fonctionnalité (achats mobiles) et de blocage de sécurité
  (MFA obligatoire pour l'administration, autoconfirmation e-mail maintenue) sont
  documentées et signalées ici.
