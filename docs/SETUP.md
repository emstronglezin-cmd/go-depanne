# Variables d'environnement et secrets — Go Dépanne

Ce fichier est le seul endroit où se trouve la liste complète de ce que l'app, les
fonctions Edge et la CI attendent. **Aucune valeur réelle ne doit être commitée** : les
fichiers `.env`, `google-services.json`, `GoogleService-Info.plist`, `.p8`, `.p12` et
keystores sont dans `.gitignore`.

Deux familles distinctes :

1. **Valeurs de build** (`--dart-define`) : publiques, embarquées dans l'APK/IPA, protégées
   par les politiques RLS. Un build de production **échoue** si elles manquent.
2. **Secrets serveur/CI** : jamais dans l'application, uniquement dans Supabase
   (*Edge Functions → Secrets*) ou dans GitHub (*Settings → Secrets and variables → Actions*).

---

## 1. Build de l'application (`--dart-define`)

> Les variantes Android `production` / `staging` existent aussi côté Gradle
> (`--flavor`), avec des identifiants distincts `com.godepanne.app` et
> `com.godepanne.app.staging`. Le `--dart-define=APP_ENV` doit correspondre à la variante,
> sinon l'application interroge le mauvais serveur pour son package.

| Variable | Obligatoire | Exemple | Rôle |
|---|---|---|---|
| `APP_ENV` | **oui** | `production` | `development`, `staging` ou `production`. Une valeur inconnue arrête le build. |
| `SUPABASE_URL` | **oui** (sauf dev local) | `https://xxxxx.supabase.co` | Projet Supabase. |
| `SUPABASE_PUBLISHABLE_KEY` | **oui** (sauf dev local) | `sb_publishable_...` | Clé publique. Une clé `sb_secret_...` est **refusée** par le build. |
| `MAPS_API_KEY` | recommandé | `AIza...` | Carte Google Maps. Sans clé, l'app affiche la liste des dépanneurs. |
| `USE_LOCAL_BACKEND` | non | `true` | Force le magasin local de démonstration. **Refusé en production.** |

Commandes de référence :

```bash
# Développement (magasin local si SUPABASE_* absent)
flutter run --dart-define=APP_ENV=development

# Préproduction : vrai serveur, données de test
flutter build apk --debug \
  --dart-define=APP_ENV=staging \
  --dart-define=SUPABASE_URL=https://<projet-staging>.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_...

# Production
flutter build appbundle --release \
  --dart-define=APP_ENV=production \
  --dart-define=SUPABASE_URL=https://ymrrjhxzuvjpgnjebnnm.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_z-... \
  --dart-define=MAPS_API_KEY=$MAPS_API_KEY
```

> Un build `APP_ENV=production` sans `SUPABASE_*` échoue au démarrage avec
> `ConfigurationError`. C'est volontaire : aucune opération réelle ne doit pouvoir
> fonctionner sur des données locales.

## 2. Secrets des fonctions Edge (Supabase → Edge Functions → Secrets)

| Secret | Utilisé par | Où le trouver |
|---|---|---|
| `SASPAY_API_KEY` | `create-saspay-payment`, `verify-saspay-payment` | tableau de bord SasPay |
| `SASPAY_SECRET_KEY` | `create-saspay-payment` | SasPay |
| `SASPAY_WEBHOOK_SECRET` | `saspay-webhook` | SasPay → configuration du webhook |
| `SASPAY_BASE_URL` | les trois fonctions | `https://api.saspay.me/api/v1` (prod), sandbox en test |
| `SASPAY_ENV` | les trois fonctions | `sandbox` ou `live` |
| `PORTAL_ALLOWED_ORIGINS` | `create-portal-payment` | domaines du portail web, séparés par des virgules |
| `FCM_SERVICE_ACCOUNT` | `dispatch-push` | Firebase → Paramètres du projet → Comptes de service → **Générer une clé privée** (JSON complet, sur une ligne) |
| `PUSH_WEBHOOK_SECRET` | `dispatch-push` | valeur choisie, reportée dans le webhook de base |
| `ALERT_WEBHOOK_URL` | fonctions de paiement | URL Slack/Discord/HTTP pour les alertes d'échec |

`SUPABASE_URL` et `SUPABASE_SERVICE_ROLE_KEY` sont fournis automatiquement par Supabase aux
fonctions Edge : ne pas les redéclarer.

## 3. Base de données (Postgres)

| Variable | Rôle |
|---|---|
| `app.settings.push_webhook_secret` | même valeur que `PUSH_WEBHOOK_SECRET`, posée par migration |
| `app.settings.alert_webhook_url` | même valeur que `ALERT_WEBHOOK_URL` |
| `app.settings.saspay_webhook_secret` | secret partagé utilisé pour vérifier la signature |

Ces valeurs sont posées par `alter database postgres set app.settings.<clé> = '...'`, jamais
dans une migration versionnée : voir §7.

## 4. GitHub Actions

| Secret | Workflow | Contenu |
|---|---|---|
| `SUPABASE_URL` | `ci.yml`, `release.yml` | URL du projet de test/production |
| `SUPABASE_PUBLISHABLE_KEY` | `ci.yml`, `release.yml` | clé publishable |
| `MAPS_API_KEY` | `release.yml`, `apk.yml` | clé Google Maps Android/iOS |
| `ANDROID_KEYSTORE_BASE64` | `apk.yml`, `release.yml` | keystore `.jks` en base64 |
| `ANDROID_KEYSTORE_PASSWORD` | idem | mot de passe du keystore |
| `ANDROID_KEY_PASSWORD` | idem | mot de passe de la clé |
| `GOOGLE_SERVICES_JSON_BASE64` | `release.yml` | `google-services.json` encodé (voir §5) |
| `GOOGLE_SERVICE_INFO_PLIST_BASE64` | `release.yml` | `GoogleService-Info.plist` encodé |
| `IOS_TEAM_ID` | `ios.yml` | Team ID Apple |
| `IOS_DISTRIBUTION_CERT_P12_BASE64` | `ios.yml` | certificat Apple Distribution |
| `IOS_DISTRIBUTION_CERT_PASSWORD` | `ios.yml` | mot de passe du `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | `ios.yml` | profil App Store |
| `IOS_KEYCHAIN_PASSWORD` | `ios.yml` | mot de passe du trousseau temporaire |
| `APPSTORE_CONNECT_KEY_ID` / `_ISSUER_ID` / `_KEY_P8` | `ios.yml` | clé API App Store Connect |
| `SUPABASE_TEST_EMAIL` / `SUPABASE_TEST_PASSWORD` | `ci.yml` | compte de test pour les tests d'intégration (facultatif) |

## 5. Firebase (notifications)

### Android

1. Console Firebase → créer le projet `go-depanne` (ou réutiliser l'existant).
2. Ajouter une application Android, package **`com.godepanne.app`**.
3. Télécharger `google-services.json` → **ne pas le commiter**. Deux usages :
   - en local : le poser dans `android/app/google-services.json` (déjà ignoré par Git) ;
   - en CI : `base64 -w0 google-services.json > gs.b64`, puis coller dans le secret
     `GOOGLE_SERVICES_JSON_BASE64`. Le workflow le décode au build.
4. Cloud Messaging → l'API doit être activée (elle l'est par défaut).

Sans ce fichier, le build Android reste possible : le plugin Google Services est appliqué
conditionnellement et `Firebase.initializeApp` échoue proprement (l'app fonctionne, sans
push). C'est ce qui permet à un contributeur de compiler sans les secrets.

### iOS

1. Console Firebase → ajouter une application iOS, bundle **`com.godepanne.app`**.
2. Télécharger `GoogleService-Info.plist` → `ios/Runner/GoogleService-Info.plist` (ignoré
   par Git ; en CI via `GOOGLE_SERVICE_INFO_PLIST_BASE64`).
3. Clé APNs : compte Apple Developer → *Keys* → créer une clé **APNs** (`.p8`, Key ID
   visible une seule fois) → la téléverser dans Firebase → *Paramètres du projet → Cloud
   Messaging → Configuration de l'application iOS* avec le **Team ID**, le **Key ID** et le
   `.p8`.
4. Xcode : target Runner → *Signing & Capabilities* → **Push Notifications** et
   **Background Modes → Remote notifications** (l'entitlement `aps-environment` est fourni
   par `ios/Runner/Runner.entitlements`).
5. Test sur un **appareil physique** (le simulateur ne reçoit pas de push).

### Envoi effectif (côté serveur)

La migration `push_delivery` crée la file `push_outbox`, alimentée automatiquement par un
trigger sur `notifications`. Il ne reste qu'à faire tourner le dépileur : voir
`NOTIFICATIONS.md` § « Déclenchement de la file (cron) » (`pg_cron` + `pg_net`, ou
ordonnanceur externe avec `x-push-secret`). `dispatch-push` envoie vers **Android et iOS**,
invalide les jetons refusés par FCM et journalise dans `push_attempts` / `ops_alerts`.

### Procédure de test manuel

1. Se connecter sur l'appareil, accepter les notifications.
2. Vérifier dans Supabase : `select platform, device_model from device_tokens;`
3. Fermer complètement l'app, créer une mission depuis un autre compte.
4. La notification doit arriver app fermée (au plus une minute) ; le tap ouvre la mission.

## 6. SasPay

> Détail des flux, de l'idempotence et des contrôles : **`PAIEMENT.md`**.
> Secrets à poser : `SASPAY_API_KEY`, `SASPAY_WEBHOOK_SECRET`, `PORTAL_ORIGIN` (origine
> exacte de l'espace web professionnel). Les packs numériques ne sont vendus que par
> l'espace web (`create-portal-payment`) : l'application mobile ne les propose plus.


1. Compte marchand SasPay → clé `sk_test_...` (sandbox) puis `sk_live_...`.
2. Webhook : URL `https://<projet>.supabase.co/functions/v1/saspay-webhook`, événements
   `payment.success`, `payment.failed`, `payment.cancelled`, `payment.expired`.
3. `SASPAY_WEBHOOK_SECRET` = secret du webhook SasPay, recopié dans les secrets Supabase.
4. Vérifier après configuration : `select * from saspay_events order by created_at desc limit 5;`

## 7. SMTP / e-mails et redirections

**Rien n'est configuré côté serveur pour l'instant** : `smtp_host`, `smtp_user`,
`smtp_pass`, `smtp_admin_email` sont vides, et `mailer_autoconfirm = true`. Conséquence
assumée : aucune vérification d'adresse e-mail à l'inscription (comportement inchangé pour
les utilisateurs actuels), et aucune réinitialisation de mot de passe par e-mail.

Pour activer les e-mails (Supabase → Authentication → Emails) :

1. Renseigner `SMTP host`, `port`, `user`, `password`, `sender name`, `admin email`
   (Brevo, Mailjet, Resend ou le SMTP OVH du domaine `godepanne.bf`). Utiliser un mot de
   passe d'application, jamais le mot de passe de la boîte.
2. Poser `mailer_autoconfirm = false` **après** avoir vérifié qu'un e-mail de confirmation
   arrive réellement : sinon les nouvelles inscriptions sont bloquées sans recours.
3. `Site URL` = `https://go-depanne-espace.vercel.app` (espace web professionnel).
   `Redirect URLs` autorisées :
   `godepanne://login-callback`, `https://go-depanne-espace.vercel.app`,
   `https://ymrrjhxzuvjpgnjebnnm.supabase.co` (valeurs déjà en place).
4. Vérifier le domaine d'envoi (SPF/DKIM) chez le fournisseur : sans cela, les messages
   partent en indésirables.

Les gabarits d'e-mail sont restés en anglais par défaut : à traduire avant d'activer
l'envoi, sinon un utilisateur burkinabè recevra « Reset your password ».

## 7 ter. Double authentification de l'administration

Le rôle administrateur vit dans `app_metadata.role` (écrit uniquement par le serveur) et
les actions sensibles passent par la fonction `admin-ops`, qui exige une session de
niveau **aal2** (facteur TOTP vérifié).

1. L'administrateur ouvre l'application, tente une action d'administration : l'écran de
   double authentification s'affiche.
2. Il ajoute la clé affichée dans Google Authenticator / Authy, saisit un code : la
   session passe en `aal2`.
3. Sans ce facteur, le serveur refuse (`403 mfa_required`), même si l'application était
   contournée.

Un nouvel administrateur ne peut plus se promouvoir lui-même : la promotion passe par
`promote_admin` (service_role) ou par un administrateur existant via `admin-ops`
(`grant_admin`), donc avec double authentification.

## 7 quater. Limitation de débit et anti-robot

| Action | Limite |
|---|---|
| Création de mission | 5 par 10 minutes et par client |
| Notation | 3 par heure et par utilisateur |
| Création de paiement | 20 par heure et par compte |
| Connexions / jetons | géré par Supabase Auth (`rate_limit_*`) |

Les compteurs sont dans `public.rate_limits`, purgés automatiquement
(`purge_rate_limits`, à planifier si `pg_cron` est activé — extension **absente** du
projet actuellement, voir §7 quinquies). Une rafale refusée produit le message « Trop de
demandes en peu de temps ».

Un compte bloqué est désormais bloqué **côté serveur** : `banned_until` est posé dans
`auth.users` (plus aucune connexion, plus aucun rafraîchissement de jeton) et les sessions
en cours sont supprimées.

## 7 quinquies. Purge des fichiers (rétention)

Deux mécanismes complémentaires :

1. **File SQL** : `public.queue_orphan_files()` remplit `storage_cleanup_queue`
   (photos d'une mission supprimée, photos dont la rétention de 180 jours est dépassée,
   pièces KYC d'un profil supprimé).
2. **Suppression réelle** : la fonction Edge `cleanup-orphan-files` dépile la file par lots
   de 100 jusqu'à épuisement, vérifie chaque réponse et journalise dans
   `storage_cleanup_log`.

Planification recommandée (quotidienne, 03:00 UTC) : *Supabase → Edge Functions →
Schedules* ou `pg_cron` + `pg_net` :

```sql
select cron.schedule(
  'godepanne-cleanup-files',
  '0 3 * * *',
  $$
    select net.http_post(
      url := 'https://<projet>.supabase.co/functions/v1/cleanup-orphan-files',
      headers := jsonb_build_object('Content-Type','application/json',
                                    'x-cron-secret', current_setting('app.settings.cleanup_secret', true)),
      body := '{}'::jsonb
    );
  $$
);
```

Secret `CLEANUP_CRON_SECRET` à définir dans les secrets Edge **et** dans
`app.settings.cleanup_secret`.

Vérification manuelle : `select * from storage_cleanup_log order by run_at desc limit 5;`

## 7 sexies. Clé Google Maps restreinte

La clé Maps est visible dans l'APK : elle doit être **restreinte**, sinon elle est
utilisable par n'importe qui et la facture suit.

1. Google Cloud → APIs & Services → Credentials → la clé utilisée par l'application →
   *Application restrictions* → **Android apps** :
   - `com.godepanne.app` avec l'empreinte SHA-1 de la **clé de signature de release**
     (`keytool -list -v -keystore upload-keystore.jks -alias upload`) ;
   - `com.godepanne.app.staging` avec la même empreinte (variante de préproduction).
2. Toujours dans la même clé : *API restrictions* → uniquement **Maps SDK for Android**.
3. Pour iOS : créer une clé **séparée**, restreinte à *Maps SDK for iOS* et limitée au
   bundle `com.godepanne.app` (pas de restriction par empreinte possible sur iOS, la
   restriction par bundle est appliquée par Google).
4. Renseigner la clé Android dans le secret GitHub `MAPS_API_KEY` (le workflow l'écrit
   dans `android/local.properties`), et la clé iOS dans `ios/Flutter/Maps.xcconfig`.
5. Vérifier : une requête Maps depuis un autre package avec la même clé doit être refusée
   (`REQUEST_DENIED`).

Une clé non restreinte ne doit jamais être publiée. En cas de fuite : régénérer la clé,
mettre à jour le secret, reconstruire.

## 8. Valeurs posées en base (jamais dans une migration)

```sql
-- à exécuter une fois par environnement, avec les vraies valeurs
alter database postgres set app.settings.push_webhook_secret = '<secret>';
alter database postgres set app.settings.saspay_webhook_secret = '<secret>';
alter database postgres set app.settings.alert_webhook_url = '<url>';
alter database postgres set app.settings.cleanup_secret = '<secret>';
```

`.env.example` à la racine liste les mêmes clés vides, pour mémoire.
