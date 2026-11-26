# Paiement SasPay — Go Dépanne

L’application mobile et le portail web dépanneur (`https://go-depanne-espace.vercel.app/`) appellent exclusivement les Edge Functions Supabase. Le montant est calculé côté serveur à partir de la mission ou des paramètres `public.settings`. Un retour d’URL ne constitue jamais une preuve de paiement.

## Règle de conformité stores
- **Missions physiques & règlement des commissions dues (`mission`, `commission_settlement`)** : payables via SasPay (Checkout hébergé ou Softpay Mobile Money) dans l’application mobile et sur le portail web.
- **Options numériques (`subscription` Premium, `boost` Mise en avant)** : lorsque `settings.allow_in_app_digital_saspay` vaut `false` (valeur par défaut conforme Google Play & App Store), les Edge Functions autorisent leur création uniquement depuis `https://go-depanne-espace.vercel.app/` (`source: 'web_portal'`).

## Secrets Supabase (`ymrrjhxzuvjpgnjebnnm`)
- `SASPAY_API_KEY` : clé secrète SasPay (`sk_live_...` en production), utilisée uniquement côté serveur.
- `SASPAY_WEBHOOK_SECRET` : secret HMAC vérifiant `X-Webhook-Signature` sur `horodatage.corps` (`X-Webhook-Timestamp`, tolérance 5 minutes).
- `SASPAY_BASE_URL` : optionnel (défaut `https://api.saspay.me/api/v1`).

## Webhook
- URL : `https://ymrrjhxzuvjpgnjebnnm.supabase.co/functions/v1/saspay-webhook`
- `verify_jwt` est désactivé pour recevoir les requêtes SasPay signées.
- Chaque événement `transaction.success` est revérifié auprès de `GET /payments/{id}/verify/` avant l’exécution transactionnelle de `apply_payment_success` (mise à jour mission / dette / avantage + écriture immuable dans `financial_ledger`).

## Vérification d’un paiement
1. L’app ou le portail appelle `create-saspay-payment` (avec `idempotencyKey` pour éviter les doubles facturations).
2. En mode Softpay avec OTP (ex. Orange Money BF), l’utilisateur saisit son code via `confirm-saspay-otp`, puis `verify-saspay-payment` vérifie le statut final `SUCCESS`.
3. En mode Checkout hébergé, la page SasPay redirige vers `return_url` et `verify-saspay-payment` persiste l’ID de paiement puis confirme la transaction avant toute activation.
