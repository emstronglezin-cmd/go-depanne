# Étude de conformité stores, paiements SasPay, commissions & KYC — Go Dépanne

Date de mise à jour : 26 novembre 2026  
Projet Supabase : `ymrrjhxzuvjpgnjebnnm`  
Portail Web Dépanneur : `https://go-depanne-espace.vercel.app/`  
Politique de confidentialité publique : `https://go-depanne-privacy.vercel.app/`

---

## 1. Analyse de conformité Google Play & Apple App Store (2026)

### 1.1 Services physiques vs biens numériques
* **Interventions physiques (Client -> Dépanneur via SasPay ou espèces)** :  
  Une réparation électrique, plomberie, mécanique ou climatisation réalisée hors ligne au Burkina Faso est un **service du monde réel**.  
  Google Play Payments Policy et Apple App Store Review Guideline **3.1.3(e)** exemptent explicitement la facturation de biens ou services physiques consommés en dehors de l’application du paiement in-app store (Google Play Billing / Apple IAP).  
  -> **Décision appliquée** : SasPay Mobile Money et le paiement en espèces restent intégralement utilisables dans l’application mobile pour régler les missions physiques et pour que le dépanneur règle sa commission due (`commission_settlement`).
* **Options numériques dans l’application (Pack Premium & Mise en avant / Boost)** :  
  Un badge Premium, une réduction de commission et la mise en tête de liste sont des **avantages numériques consommés dans l’application**.  
  - Sur **Google Play** et **App Store (Guideline 3.1.1)**, encaisser un bien numérique directement via une passerelle tierce (SasPay) dans l’APK/IPA expose au rejet immédiat, et les paiements marchands Google Play ne prennent pas encore en charge le Burkina Faso comme pays marchand natif.  
  - De plus, Apple Guideline **3.1.1** interdit d’afficher dans l’application iOS un bouton d’achat externe ou une incitation vers un paiement web tiers.
  -> **Décision appliquée** :
  1. Le drapeau serveur `settings.allow_in_app_digital_saspay` est fixé à **`false`**.
  2. L’Edge Function `create-saspay-payment` **rejette (`403`)** toute création de paiement `subscription` ou `boost` qui ne provient pas du portail web officiel (`source: 'web_portal'` avec `Origin` vérifié sur `https://go-depanne-espace*.vercel.app`).
  3. Dans l’application mobile (`VisibilityPage`), aucun bouton d’achat SasPay pour Premium/Boost n’est exposé lorsque `allow_in_app_digital_saspay == false` : l’écran affiche uniquement le statut actif, la date d’expiration, les avantages dynamiques et l’historique des droits (`technician_entitlements`).
  4. Le dépanneur active ou prolonge ces options en toute conformité sur l’espace web dédié **`https://go-depanne-espace.vercel.app/`**, qui écrit dans les mêmes tables Supabase (`payments`, `technician_entitlements`, `financial_ledger`, `technicians`) et synchronise l’application mobile en temps réel.

---

## 2. Architecture commerciale & calcul des commissions

| Paramètre (`public.settings`) | Valeur active | Rôle |
|---|---|---|
| `commission_rate` | `0.05` (**5 %**) | Commission standard prélevée sur chaque mission terminée |
| `premium_commission_rate` | `0.03` (**3 %**) | Taux réduit appliqué automatiquement si `premium_until > now()` |
| `premium_price` | `5 000 F CFA` | Durée : `30` jours (`premium_days`) |
| `boost_price` | `2 000 F CFA` | Durée : `7` jours (`boost_days`) |
| `debt_limit` | `15 000 F CFA` | Plafond maximal de `commission_due` avant suspension auto |
| `allow_partial_commission_settlement` | `true` | Autorise le règlement partiel ou total dès `100 F CFA` |
| `allow_in_app_digital_saspay` | `false` | Verrouille l’achat digital in-app conforme stores |
| `cgu_version` | `'2026-11-26'` | Version légale imposant le consentement à l’inscription & au login |

### 2.1 Flux financiers & Grand livre immuable (`financial_ledger`)
* **Paiement SasPay sur mission physique** :
  - `verify-saspay-payment` ou `saspay-webhook` (HMAC-SHA256) vérifie le montant côté API SasPay puis appelle le RPC transactionnel `apply_payment_success`.
  - La mission passe `payment_status = 'paid'`, `commission_paid = true`, `payout_status = 'credited'`.
  - Le revenu net (`montant - commission`) est crédité dans `technician_private.total_earnings`, sans augmenter `commission_due`.
* **Paiement en espèces** :
  - `declare_cash_payment` vérifie la mission terminée, enregistre `payment_status = 'cash'`, calcule la commission (`5 %` ou `3 %`), crédite `total_earnings`, ajoute la commission à `technician_private.commission_due`, et suspend `technicians.available = false` si `commission_due > debt_limit`.
* **Règlement de commission (`commission_settlement`)** :
  - Possible en totalité ou par tranche (>= 100 F CFA) sur mobile **et** sur `go-depanne-espace.vercel.app`.
  - `apply_payment_success` déduit le montant payé de `commission_due`, marque les missions espèces les plus anciennes (`FIFO`) comme `commission_paid = true` lorsque le solde couvert le permet, et écrit une ligne `commission_settled` dans `financial_ledger`.
* **Immutabilité comptable** :
  - Un trigger Postgres (`prevent_ledger_mutation`) interdit tout `UPDATE` ou `DELETE` sur `public.financial_ledger`.

---

## 3. Processus KYC Recto / Verso & Audit

### 3.1 États possibles (`verification_status`)
1. `not_submitted` : nouveau compte dépanneur, aucune pièce déposée.
2. `incomplete` : brouillon avec un seul côté ou modification en cours avant soumission.
3. `pending` : recto **et** verso enregistrés et soumis (`submit_kyc_dossier`), prêt pour l’admin.
4. `under_review` : pris en charge par un administrateur (`start_kyc_review`), dossier verrouillé.
5. `approved` : validé (`verified = true`), les pièces ne peuvent plus être altérées par le technicien.
6. `resubmission_required` : renvoyé avec motif obligatoire pour corriger une image floue/expirée.
7. `rejected` : refusé avec motif obligatoire et `verified = false`, `available = false`.

### 3.2 Sécurité stockage (`kyc` bucket) & DB
* Le bucket `kyc` reste **privé** (`public = false`) ; les aperçus sont servis uniquement par **URL signées temporaires (10 min)**.
* Seul le technicien propriétaire (`storage.foldername(name)[1] = auth.uid()`) et les administrateurs (`public.is_admin()`) ont accès en lecture/écriture, et l’utilisateur peut supprimer ses propres brouillons via la policy `kyc_delete` avant validation.
* Lors d’une suppression de compte (`delete-account`), tous les objets sous `${uid}/` dans les buckets `kyc` et `avatars` sont supprimés côté serveur via le client Service Role avant la suppression Auth.
* Toute transition admin est journalisée dans `public.kyc_reviews`.

---

## 4. Opérations & Vérifications post-déploiement

1. **Secrets Supabase à vérifier dans le Dashboard (`ymrrjhxzuvjpgnjebnnm`)** :
   - `SASPAY_API_KEY` : présent (`sk_live_...` pour la production).
   - `SASPAY_WEBHOOK_SECRET` : présent (signature `X-Webhook-Signature` sur `${timestamp}.${rawBody}`).
   - `FCM_SERVICE_ACCOUNT_JSON` : à ajouter si vous activez les notifications push FCM v1 via `dispatch-push`.
2. **Webhook SasPay à configurer chez SasPay** :
   - URL : `https://ymrrjhxzuvjpgnjebnnm.supabase.co/functions/v1/saspay-webhook`
   - Événements : `transaction.success`, `transaction.failed`, `transaction.cancelled`.
3. **Accès Administrateur** :
   - `lezinemmanuel12@gmail.com` est enregistré dans `public.admin_allowlist` et promu `role = 'admin'`.
   - Aucun compte non listé ne peut obtenir le rôle admin côté client (`guard_private` / `claim_admin`).
