# Audit préalable — Tableau de bord administrateur Go Dépanne

Date : 2026-11-27 · Périmètre : dépôt `emstronglezin-cmd/go-depanne` (`main` @ `89f0f16`) + projet Supabase `ymrrjhxzuvjpgnjebnnm`.
Méthode : lecture du code réel + interrogations `information_schema` / `pg_catalog` / `pg_policies` sur la base vivante.
**Aucun nom de table ou de colonne n'est supposé** : tout ce qui suit est sorti d'une requête ou d'un fichier lu.

---

## 1. Framework et architecture existants

| Couche | Réalité constatée |
| --- | --- |
| Mobile | Flutter (`go_depanne`, v1.4.0+20261113, SDK Dart `>=3.5.0 <4.0.0`), `supabase_flutter`, pas de backend intermédiaire |
| Backend | Supabase managé : Postgres + PostgREST + GoTrue + Storage + 7 Edge Functions Deno |
| Accès données | Deux chemins : requêtes PostgREST directes **et** RPC `SECURITY DEFINER` ; un mode « local » (`BackendGate.ready`, `lib/services/local_store.dart`, 1314 l.) pour la démo hors-ligne |
| Web existant | `web-portal/index.html` (647 l., vanilla JS, fetch REST, déjà déployé sur `go-depanne-espace.vercel.app`) — **aucun build, aucun framework** |
| CI | `apk.yml`, `apk-test.yml` (Flutter 3.47.9, Java 21, `flutter analyze`, `flutter test`) — vert sur `89f0f16` (APK 19,5 Mo produit) |

## 2. Configuration Supabase

- URL `https://ymrrjhxzuvjpgnjebnnm.supabase.co`, clé **publishable** `sb_publishable_z-oUKWzinJghdmdKPaYdiw_Ex9ckroi` (`lib/core/supabase_config.dart`, même valeur dans `web-portal/index.html`).
- Auth : e-mail/mot de passe uniquement (`external_phone_enabled=false`, `phone_auth_enabled=false` en base), `mailer_autoconfirm=true`, `jwt_exp=3600`, redirect `godepanne://login-callback`.
- Secrets d'Edge Functions présents : `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `SASPAY_API_KEY`, `SASPAY_WEBHOOK_SECRET` (+ clés de plateforme). **`SASPAY_BASE_URL` n'est pas défini** → toutes les fonctions retombent sur `https://api.saspay.me/api/v1` (production).
- Note du dépôt (`supabase/functions/_shared_note.md`) : le runtime Deno a refusé `esm.sh` au démarrage → les fonctions n'importent pas de paquet externe. À respecter pour toute nouvelle fonction.

## 3. Tables, vues, relations réelles (16 tables, **0 vue**)

`admin_allowlist · device_tokens · financial_ledger · kyc_reviews · messages · mission_disputes · missions · notifications · payments · profiles · settings · stats · technician_entitlements · technician_locations · technician_private · technicians`

Chaîne d'identité : `auth.users` →(trigger `handle_new_user`)→ `profiles` →1‑1 `technicians` →1‑1 `technician_private`.
Missions/payements : `missions.client_id` et `missions.technician_id` → `profiles(id)` ; `payments.uid` → `profiles(id)`, `payments.mission_id` → `missions(id)` ; `financial_ledger` référence profiles + missions + payments ; `technician_entitlements.payment_id` → `payments(id)`.

Colonnes utiles, vérifiées (et non devinées) :
- `profiles` : `id, name, role, email, phone, photo_url, city, blocked, push_token, lat, lng, created_at, last_seen, deleted_at, cgu_version_accepted, cgu_accepted_at`
- `technicians` : `verified, verification_status, rejection_note, available, premium_until, featured_until, kyc_reviewed_at, kyc_reviewed_by, rating, review_count, indicative_price, zone_radius_km, services[], lat, lng, location`
- `technician_private` : `total_earnings, commission_due, commission_rate, payout_phone, payout_network, id_document_path, id_document_front_path, id_document_back_path, kyc_submitted_at, kyc_document_type, kyc_front_mime, kyc_front_size, kyc_front_updated_at, kyc_back_mime, kyc_back_size, kyc_back_updated_at, kyc_last_modified_at`
- `missions` : `client_name, technician_name, service_type, description, address, city, lat, lng, location, photo_url, indicative_price, agreed_price, status, payment_status, payment_method, commission_amount, commission_paid, client_phone, technician_phone, rating, review, cancel_reason, payout_status, created_at, updated_at`
- `payments` : `uid, type, mission_id, amount, currency, commission_amount, technician_net, premium_rate, days, status, method, saspay_payment_id, saspay_session_id, checkout_url, instructions, reference, error, created_at, verified_at, idempotency_key, source, settled_mission_ids[]`
- `settings` (ligne unique `id='monetization'`) : `commission_rate, premium_commission_rate, premium_price, boost_price, boost_days, premium_days, debt_limit, allow_in_app_digital_saspay, allow_partial_commission_settlement, phone_auth_enabled, premium_enabled, boost_enabled, store_iap_enabled, premium_benefits, boost_benefits, cgu_version, cgu_updated_at, updated_at`
- `stats` (ligne `id='global'`) : `missions_count, users_count, revenue_xof, active_technicians` — **compteurs dénormalisés, non fiables** (voir §7).

Contraintes `CHECK` qui bornent les valeurs autorisées (à respecter côté interface, ne rien inventer) :
`profiles.role ∈ {client, technician, admin}` ·
`missions.status ∈ {pending, accepted, en_route, in_progress, completed, cancelled, refused}` ·
`missions.payment_status ∈ {unpaid, pending, paid, cash, failed}` ·
`missions.service_type ∈ {electricite, plomberie, mecanique, climatisation, informatique, autres}` ·
`technicians.verification_status ∈ {not_submitted, incomplete, pending, under_review, approved, rejected, resubmission_required}` ·
`payments.type ∈ {mission_full, commission, subscription, boost}` (statut **non** contraint) ·
`kyc_reviews.action ∈ {under_review, approved, rejected, resubmission_required}` ·
`technician_entitlements.kind ∈ {subscription, boost}`, `source ∈ {saspay_web, saspay_direct, play_iap, apple_iap, admin_grant}`, `status ∈ {active, expired, revoked}` ·
`financial_ledger.event_type ∈ {mission_saspay_paid, cash_declared, commission_accrued, commission_settled, premium_purchased, boost_purchased, correction_credit, correction_debit, dispute_opened, dispute_resolved}` ·
`mission_disputes.status ∈ {open, under_review, resolved_upheld, resolved_adjusted, rejected}` ·
`technician_private.kyc_document_type ∈ {cnib, passport, carte_professionnelle, permis}` ·
`settings` : `0 ≤ commission_rate ≤ 0.30`, `0 ≤ premium_commission_rate ≤ commission_rate`, `premium_price ≥ 100`, `boost_price ≥ 100`, `premium_days ≥ 1`, `boost_days ≥ 1`, `debt_limit ≥ 0`.

## 4. Fonctions RPC (40 dans `public`) et privilèges

Déjà disponibles pour l'administration (toutes `SECURITY DEFINER`, propriétaire `postgres`) :

| RPC | Verrouillage constaté |
| --- | --- |
| `is_admin()` | `profiles.role='admin' AND blocked=false` sur `auth.uid()` |
| `can_claim_admin()` / `claim_admin()` | exige `auth.uid()` non nul **et** l'e-mail du JWT dans `admin_allowlist` |
| `review_kyc_dossier(uid, decision, note)` | `is_admin()` + refuse l'auto-validation + recto/verso obligatoires pour `approved` + motif ≥ 5 caractères pour un refus + journalise dans `kyc_reviews` + notifie |
| `start_kyc_review(uid)` | `is_admin()`, passe `pending` → `under_review`, trace dans `kyc_reviews` |
| `validate_technician(uid, approved, note)` | simple façade vers `review_kyc_dossier` |
| `set_user_blocked(uid, blocked)` | `is_admin()`, interdit l'auto-suspension |
| `update_mission_status(id, status, reason)` | rôles/membres vérifiés, l'admin peut annuler, recalcul de commission à la complétion |
| `open_commission_dispute` / `resolve_commission_dispute` | lit/écrit `mission_disputes` + écritures correctrices dans le journal |
| `apply_payment_success(...)` | **réservé serveur** : exige `auth.role()='service_role'` ou `current_user ∈ {postgres, supabase_admin, service_role}` |
| `admin_*` manquants | aucun RPC de stats agrégées, aucun journal d'actions admin, aucun RPC de gestion des administrateurs |

## 5. RLS : l'existant couvre déjà une grande partie du besoin

`relrowsecurity = true` sur **les 16 tables** (aucune table non protégée), 30 politiques. Les politiques `SELECT` incluent `is_admin()` sur `profiles`, `technicians`, `technician_private`, `missions`, `payments`, `financial_ledger`, `kyc_reviews`, `mission_disputes`, `technician_entitlements`, `notifications`, `device_tokens`, `messages`, et `stats` est **admin-only**. `settings` : `SELECT` public-authentifié, `UPDATE` sous `is_admin()`.

**Conséquence d'architecture** : le tableau de bord n'a pas besoin d'une clé `service_role`. Il se connecte avec la clé publishable + la session d'un administrateur, et **la base elle-même** décide qui voit quoi. Les actions d'écriture passent par les RPC existants.

Storage : 3 buckets — `avatars` (public, 5 Mo, jpeg/png/webp), `issues` (privé, 8 Mo), `kyc` (privé, 8 Mo, objets = `<uid>/…`). Politique `kyc_read` : `foldername(name)[1] = auth.uid() OR is_admin()` → **un admin peut créer une URL signée temporaire sans jamais rendre le bucket public** ; aucun accès `anon` au KYC.

## 6. Flux métier (vérifiés dans le code, pas supposés)

1. **Mission** : `missions.insert` (client, `status=pending`, `payment_status=unpaid`) → `on_mission_created` notifie → `respond_to_mission(accept, agreed_price)` → `update_mission_status` enchaîne `accepted → en_route → in_progress → completed` ; annulation ouverte au client (ou à l'admin) tant que `pending/accepted`. Trigger `guard_mission` interdit à quiconque (hors `postgres`/`service_role`) de toucher `status`, `payment_status`, `payment_method`, `commission_amount`, `commission_paid`, `agreed_price`, `technician_id`, `rating`, `payout_status`, `review` via REST.
2. **Paiement SasPay** (`create-saspay-payment`, 374 l.) : crée la ligne `payments` en `PENDING`, appelle SasPay, gère la reprise d'un paiement ouvert, l'idempotence (`idempotency_key`, regex `^[A-Za-z0-9_-]{8,80}$`), le format `+226XXXXXXXX`, et le garde-fou anti-double paiement numérique (`payments_no_double`).
3. **Confirmation** : uniquement `saspay-webhook` (signature `X-Webhook-Signature` + `X-Webhook-Timestamp`, re-vérification `GET /payments/{id}/verify/`, montant `seen ≥ amount`) et `verify-saspay-payment` (autorisé au propriétaire **ou** à un admin). Les deux appellent `apply_payment_success`, qui est idempotent (`already=true` si déjà `SUCCESS`) et fait basculer `missions.payment_status`, `technician_private.total_earnings`, `financial_ledger`, `stats.revenue_xof`. **Aucun chemin client ne peut marquer un paiement réussi.**
4. **Commissions** : 5 % / 3 % Premium dans `settings` ; `commission_of(montant, taux)` ; snapshot du taux dans `payments.premium_rate` et `financial_ledger.commission_rate` à l'émission → un changement de taux **ne peut pas** réécrire le passé ; `guard_technician` bloque la disponibilité si `commission_due > debt_limit`.
5. **Abonnements / mise en avant** : `technician_entitlements` + `premium_until` / `featured_until`, alimentés par `apply_payment_success` ; `store_iap_enabled=false` et `allow_in_app_digital_saspay=false` → l'achat de fonctionnalité numérique passe par le portail web (`web-portal`), conformément aux règles Google Play / App Store.
6. **KYC** : téléversement recto/verso dans `kyc` privé (`storage_service.uploadKycSide`) puis `save_kyc_side` / `submit_kyc_side` / `submit_kyc_dossier` ; `guard_private` interdit à un technicien de modifier ses propres champs KYC, `guard_technician` interdit `verified=true` et `verification_status` hors `not_submitted` en écriture directe.

## 7. Problèmes de sécurité et d'exactitude détectés

| # | Constat (vérifié) | Risque | Correctif retenu |
| --- | --- | --- | --- |
| S1 | `authenticated` possède **`TRUNCATE`** sur `financial_ledger`, `kyc_reviews`, `mission_disputes`, `technician_entitlements`, `device_tokens`. Or `TRUNCATE` **n'est pas soumis au RLS** et le trigger `financial_ledger_immutable` est `BEFORE UPDATE OR DELETE` (ne couvre donc pas `TRUNCATE`). | Un compte client ou technicien peut **effacer le journal financier, l'historique KYC, les litiges et les droits achetés**. Faille la plus grave de l'audit. | `REVOKE` ciblés dans la migration (voir M5), test à l'appui. |
| S2 | `authenticated` a `INSERT`/`DELETE` sur `financial_ledger`, `kyc_reviews`, `mission_disputes`, `technician_entitlements` alors qu'aucune politique d'écriture n'existe (donc le RLS bloque, mais le privilège est superflu), et `DELETE` sur `payments`, `profiles`, `stats`, `messages`, `technician_private`, `technicians` sans politique `DELETE`. | Surface d'attaque élargie ; un futur `FORCE ROW LEVEL SECURITY` mal placé ou une erreur de politique ouvrirait une écriture directe. | Retrait des privilèges non utilisés, en conservant **exactement** ce que l'app Flutter écrit (missions insert/update photo, messages insert, device_tokens insert/update/delete, profiles update, technicians update, technician_private update, settings update). |
| S3 | `claim_admin()` est exécutable par `anon` (défaut Supabase) même si le corps exige un JWT valide. | Aucune escalade réelle (refus sans e-mail allowlisté), mais privilège de exécution trop large. | `REVOKE EXECUTE … FROM anon` + `GRANT … TO authenticated`, sans toucher au comportement. |
| S4 | Le RLS d'`admin_allowlist` est **activé sans aucune politique** : seul le propriétaire ou `service_role` peut la lire/écrire. | Le tableau de bord ne peut pas gérer les administrateurs en direct ; toute gestion passe forcément par un RPC. | RPC `admin_list_admins` / `admin_grant_admin` / `admin_revoke_admin` (`SECURITY DEFINER`, garde anti-auto-promotion et anti-dernier-admin). |
| S5 | `is_admin()` se base sur `profiles.role`, **pas** sur `admin_allowlist`. Révoquer un e-mail de la liste ne retire donc pas le rôle. | Confusion des deux mécanismes, administrateur « invisible » encore privilégié. | Les RPC de gestion alignent `admin_allowlist` **et** `profiles.role`, et refusent l'auto-modification. |
| S6 | `profiles.role` est modifiable via REST par un admin… mais `guard_profile` lève `Modification non autorisée` dès que `role` change pour **tout** utilisateur non-`postgres`, admin compris. | Impossible de nommer/révoquer un admin depuis l'API ; aucun historique. | RPC dédié `admin_set_role` (définer, journalisé, interdit sur soi-même). |
| S7 | `on_profile_created` incrémente `stats.users_count` sans jamais décrémenter à la suppression. Constat chiffré : `stats.users_count = 5` pour **3** lignes dans `profiles`. | Statistiques fausses si le tableau de bord lit `stats`. | Le tableau de bord **recalcule** depuis les tables sources ; `admin_refresh_stats()` réaligne le compteur et journalise l'écart. |
| S8 | Aucun historique des changements de statut de mission, alors que `updated_at` est écrasé à chaque modification. | « Historique des changements » (exigence D) impossible à afficher honnêtement. | Nouvelle table additif `mission_events` + trigger `SECURITY DEFINER`. |
| S9 | Aucun journal des actions administratives (`kyc_reviews` ne couvre que le KYC ; `settings` n'a qu'un `updated_at`). | Exigence H (traçabilité) non couverte. | Nouvelle table `admin_actions` + journalisation automatique (triggers `kyc_reviews`, `settings`) et explicite (RPC). |
| S10 | Suspension = `profiles.blocked=true` uniquement : les sessions JWT en cours restent valides 1 h et un technicien suspendu garde `available=true`. | Compte suspendu encore visible/pushable. | `admin_suspend_user` met aussi `technicians.available=false`, notifie l'utilisateur et journalise le motif. (Le ban GoTrue `ban_duration` resterait un changement de comportement pour l'app mobile → non fait, documenté.) |
| S11 | `messages_select` et `issues_read` donnent à un admin l'accès au contenu des conversations et des photos de pannes. | Vie privée : à assumer et tracer. | Accès conservé (déjà existant pour l'app), **mais** chaque ouverture de conversation est journalisée côté tableau de bord ; documenté dans le runbook. |
| S12 | `dispatch-push` n'a pas de secret `FCM_SERVICE_ACCOUNT_JSON`. | Notifications push inopérantes (sans rapport avec le tableau de bord). | Rappelé dans le rapport final, non modifié. |

## 8. Intégration SasPay (avant toute modification)

Noms **réels** des fonctions déployées (toutes `ACTIVE`) : `create-saspay-payment`, `verify-saspay-payment`, `confirm-saspay-otp`, `list-payment-networks`, `saspay-webhook` (+ `delete-account`, `dispatch-push`). Base SasPay : `SASPAY_BASE_URL` sinon `https://api.saspay.me/api/v1` ; webhook protégé par `SASPAY_WEBHOOK_SECRET` (comparaison en temps constant, tolérance d'horodatage), événements acceptés `transaction.success|failed|cancelled`, re-vérification système avant toute application.

**Environnement de test officiel : oui** (documentation SasPay, page « Mode Sandbox », consultée le 2026-11-27) : hôte séparé `sandbox-api.saspay.me`, checkout `sandbox-checkout.saspay.me`, compte sandbox distinct (aucun KYC), résultats déterministes selon le **dernier chiffre** du numéro (+229…`0` succès, `1` échec, `2` solde insuffisant, `9` reste `PENDING`). Le préfixe `sk_test_`/`sk_live_` **ne** bascule **pas** l'environnement : seul l'URL de base le fait. Conséquence pour la phase 6 : je ne peux pas tester sans une clé sandbox fournie, et il est interdit d'appeler `api.saspay.me` pour « tester ».

## 9. État réel des données (comptages du 2026-11-27)

`auth.users` 3 · `profiles` 3 (1 `admin`, 2 `technician`, **0 `client`**) · `missions` **0** · `payments` **0** · `financial_ledger` 0 · `kyc_reviews` 0 · `mission_disputes` 0 · `technician_entitlements` 0 · `technicians` 2 (`not_submitted`, `incomplete`, aucun vérifié, aucun disponible) · objets Storage 2 · `admin_allowlist` = `lezinemmanuel12@gmail.com` · `settings` = 5 % / 3 % / premium 5000 / boost 2000×7 j / debt_limit 15000 / `cgu_version='2026-11-26'`.

**Implication assumée** : le tableau de bord affichera des compteurs à zéro réels. Les tests de rendu « avec données » utilisent des comptes et lignes de test **créés puis supprimés** par mes soins, et le rapport final dit précisément ce qui a été vu, ce qui ne l'a pas été.

## 10. Décisions d'architecture pour le tableau de bord (Phase 2-3)

1. **Application web statique sans build**, dans `admin-dashboard/`, même style que `web-portal/` (fetch REST direct, zéro dépendance CDN, zéro `service_role`) ; déploiement Vercel.
2. **Authentification réelle GoTrue** (`/auth/v1/token?grant_type=password`), session en `sessionStorage`, rafraîchissement avant expiration à 1 h, déconnexion automatique après inactivité.
3. **Autorisation = RLS**. Toute lecture passe par PostgREST avec le JWT de l'administrateur : si le RLS refuse, l'écran est vide — le frontend n'a aucun pouvoir de décision.
4. **Écritures = RPC `SECURITY DEFINER` existantes** (`review_kyc_dossier`, `start_kyc_review`, `set_user_blocked`, `update_mission_status`, `resolve_commission_dispute`) **+ 8 RPC administratifs additifs** (§11), chaque action étant journalisée.
5. **KYC privé** : URL signées de 5 minutes via `POST /storage/v1/object/sign/kyc/…`, jamais de `createPublicURL`, jamais de chemin client pour valider sa propre vérification (déjà garanti par `review_kyc_dossier`).
6. **Paiements** : lecture seule du statut **en base** + bouton « Vérifier auprès de SasPay » qui appelle `verify-saspay-payment` (le seul chemin qui peut faire passer un paiement à `SUCCESS`, en plus du webhook).
7. **Commission** : taux lus dans `settings`, modifiés par `admin_update_monetization` (bornes identiques aux `CHECK`, aucune écriture rétroactive, avant/après journalisé).
8. **Rien n'est reconstruit** : aucune table existante modifiée, aucun RLS désactivé, aucune donnée supprimée, migrations additif uniquement.

## 11. Ce que la migration additive apporte (M1…M5)

- **M1** `admin_actions` (journal) + `_admin_journal` (exécutable uniquement par le propriétaire) + triggers sur `kyc_reviews` (décisions KYC, y compris celles prises depuis l'app mobile) et `settings` (toute modification de réglages, avant/après).
- **M2** `mission_events` (historique des changements de statut/paiement/commission/assignation) + trigger `SECURITY DEFINER`, lecture admin + participants.
- **M3** `admin_dashboard_stats()` (agrégats réels en `SECURITY INVOKER`, donc **sous RLS**) et `admin_refresh_stats()`.
- **M4** RPC d'actions : `admin_update_monetization`, `admin_set_cgu_version`, `admin_suspend_user`, `admin_set_role`, `admin_list_admins`, `admin_grant_admin`, `admin_revoke_admin`, `log_admin_action`.
- **M5** Durcissement des privilèges (retraits §7) + `REVOKE EXECUTE` des RPC administratifs à `anon`, avec `GRANT EXECUTE` aux seuls `authenticated` (le verrou interne reste `is_admin()`).
