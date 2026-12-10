# Paiements Go Dépanne (SasPay)

## Vue d'ensemble

Trois flux, tous vérifiés **côté serveur** :

| Flux | Fonction Edge | Qui l'appelle | Montant décidé par |
|---|---|---|---|
| Intervention (client paie le dépanneur) | `create-saspay-payment` (`type=mission_full`) | application mobile | la mission (`agreed_price`) |
| Commission du dépanneur | `create-saspay-payment` (`type=commission`) | application mobile | `technician_private.commission_due` ou `missions.commission_amount` |
| Pack Premium / mise en avant | `create-portal-payment` | **espace web professionnel uniquement** | `settings` en base |

Le montant envoyé par l'application ou le navigateur n'est **jamais** utilisé : chaque
fonction le recalcule à partir de la base.

## Application mobile : ce qui est en place

- **Aucun pack numérique n'est vendu dans l'application** (ni prix, ni bouton, ni lien
  vers un paiement). Les boutiques exigent l'achat intégré pour un avantage numérique ;
  l'application affiche seulement l'état des avantages et renvoie vers le support.
  Tant que Google Play Billing et StoreKit ne sont pas intégrés, **aucun achat
  numérique n'existe dans le mobile** : pas de SasPay, pas de lien externe, rien.
- Le portail web professionnel (`go-depanne-espace.vercel.app`) est un **produit
  distinct** : il vend les packs via `create-portal-payment`, avec sa propre origine
  déclarée dans `PORTAL_ORIGIN`.
- `source = 'web_portal'` **n'est pas une preuve de provenance** : c'est une valeur
  écrite par le serveur, pas un certificat. La preuve reste la vérification du paiement
  chez SasPay (`/payments/{id}/verify/`) et le journal `saspay_events`.
- Côté serveur, `create-saspay-payment` **refuse** `subscription` et `boost`, et un
  déclencheur (`payments_digital_source_guard`) rejette toute insertion de pack numérique
  dont la source n'est pas `web_portal`. Une tentative contournée ne peut pas aboutir.
- Le paiement de l'intervention et le règlement de commission restent dans l'application :
  ce sont des services réels rendus à un tiers (règle 3.1.3(e)), pas des biens numériques.

## Idempotence

1. **Clé d'idempotence applicative** — l'application envoie `idempotencyKey`
   (`[A-Za-z0-9_-]{8,80}`). Index unique `payments (uid, idempotency_key)` : deux clics
   ou deux requêtes simultanées donnent **un** paiement. Si la création échoue sur
   l'index (409), la fonction renvoie le paiement déjà créé au lieu d'une erreur.
2. **Verrou par paiement** — `apply_payment_success` fait `select … for update` sur la
   ligne de paiement. Deux webhooks simultanés passent l'un après l'autre ; le second
   voit `status = SUCCESS` et répond `already: true` sans rien réécrire.
3. **Journal d'événements** — `saspay_events` porte un index unique
   `event_key = '<type>:<transaction_saspay>'`. Un événement rejoué (SasPay réessaie
   souvent plusieurs fois) est détecté et ignoré, avec une trace.
4. **Transaction SasPay unique** — une transaction ne peut confirmer qu'un seul paiement
   (vérification explicite dans la RPC + index unique `payments.saspay_payment_id`).
5. **Pas de double encaissement d'une mission** — `apply_payment_success` refuse une
   mission déjà `paid` ou `cash`.
6. **État irréversible** — un paiement `SUCCESS` ne peut plus redevenir `FAILED`
   (déclencheur `payments_status_guard`).

## Vérification

- La signature HMAC du webhook est vérifiée **avant** toute lecture, fenêtre de 5 minutes,
  comparaison à temps constant.
- Le montant est **relu chez SasPay** (`/payments/{id}/verify/`), jamais pris dans la
  charge utile du webhook.
- Le montant confirmé doit être **strictement égal** au montant demandé. Un encaissement
  partiel, une autre devise ou un montant supérieur ne valident rien et créent une alerte
  dans `ops_alerts`.
- `payments.provider_amount` conserve le montant réellement encaissé, pour l'audit.

## Secrets (Supabase → Edge Functions → Secrets)

| Nom | Usage |
|---|---|
| `SASPAY_API_KEY` | clé API SasPay (obligatoire) |
| `SASPAY_WEBHOOK_SECRET` | secret HMAC partagé avec SasPay (obligatoire) |
| `SASPAY_BASE_URL` | facultatif, `https://api.saspay.me/api/v1` par défaut |
| `PORTAL_ORIGIN` | origines autorisées du portail web, séparées par des virgules. Défaut : `https://go-depanne-espace.vercel.app` |
| `FCM_SERVICE_ACCOUNT_JSON` | compte de service Firebase, pour `dispatch-push` |
| `PUSH_WEBHOOK_SECRET` | secret partagé du dépileur `dispatch-push` (cron) |
| `ALERT_WEBHOOK_URL` | alertes d'exploitation (paiements, push) |
| `CLEANUP_CRON_SECRET` | purge des fichiers (`cleanup-orphan-files`) |
| `HEALTH_REPORT_SECRET` | rapport de santé (`health-report`) |

`PORTAL_ORIGIN` doit être posé en production avec l'origine **exacte** du portail :
la liste blanche ne repose pas sur un joker, pour qu'un domaine voisin ne puisse pas se
faire passer pour l'espace pro.

## Vérification avant publication

`scripts/preflight-production.sh` contrôle, sans afficher aucun secret :

- que `APP_ENV=production`, qu'aucun `USE_LOCAL_BACKEND=true` ne traîne, que l'URL
  n'est pas celle d'un projet local ou de test, et que la clé est bien une clé
  **publique** (`sb_secret_*` refusée) ;
- que `google-services.json` (Android) et `GoogleService-Info.plist` (iOS) existent,
  sont liés à `com.godepanne.app` et ne contiennent aucune configuration de staging ;
- les entitlements APNs de chaque configuration Xcode ;
- côté serveur : migrations appliquées, fonctions Edge déployées, secrets attendus,
  buckets `issues`/`kyc` privés, file `push_outbox` non bloquée, aucun paiement
  `SUCCESS` sans montant vérifié.

En local, un backend non vérifiable est signalé sans faire échouer le script ; en CI
(`--ci`), tout manque est un échec.

## Webhook SasPay

URL : `https://ymrrjhxzuvjpgnjebnnm.supabase.co/functions/v1/saspay-webhook`
(`verify_jwt` désactivé, comme avant : la signature HMAC fait foi).

Événements traités : `transaction.success`, `transaction.failed`, `transaction.cancelled`.
Les autres sont ignorés et acquittés.

## Contrôles d'exploitation

```sql
-- Paiements confirmés sans montant vérifié (ne doit jamais arriver)
select id, type, amount, provider_amount, created_at
from payments where status = 'SUCCESS' and provider_amount is null;

-- Événements en échec sur 24 h
select event_type, status, error, received_at
from saspay_events where status in ('failed', 'ignored')
  and received_at > now() - interval '24 hours' order by received_at desc;

-- Paiements en attente depuis plus de 2 h (à clore si SasPay les a abandonnés)
select id, uid, type, amount, created_at from payments
where status = 'PENDING' and created_at < now() - interval '2 hours';
```

## Tests

`supabase/tests/03_saspay_idempotent_test.sql` (pgTap) couvre : montant partiel refusé,
montant supérieur refusé, confirmation correcte, rejeu sans effet, transaction réutilisée
refusée, retour en arrière interdit, doublon d'événement refusé, et l'interdiction d'achat
d'un pack numérique depuis l'application.
