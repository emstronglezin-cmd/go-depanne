# Exploitation et surveillance

Ce qui doit être regardé, à quelle fréquence, et ce qu'il faut faire.

## 1. Intégration continue

| Workflow | Déclencheur | Rôle |
|---|---|---|
| `ci.yml` | chaque *pull request* et chaque poussée sur `main` | `flutter pub get`, `flutter analyze --no-fatal-infos`, `flutter test`, contrôle des secrets versionnés et des adresses de production en dur. Aucun secret n'y est injecté : le code doit compiler sans Firebase, sans clé Maps et sans Supabase. |
| `apk.yml` | **manuel** | build Android signé de production (Firebase obligatoire, vérifié dans l'APK) + APK de préproduction, publication d'une release GitHub. |
| `apk-test.yml` | **manuel** ou poussée sur `apk-test` | **un seul APK de test** (`Go-Depanne-test.apk`, 32 et 64 bits, même clé de signature), publié en release `test-<n>` et comme artefact du run. C'est celui à installer sur un téléphone. |

Les workflows `ios.yml` (archive TestFlight) et `backend-smoke.yml` (tests sur une
préproduction Supabase) ont été retirés le 14/12/2026 faute de secrets pour les faire
tourner : aucun secret de signature iOS, aucun projet Supabase de préproduction. Ils
restent récupérables dans l'historique Git (`git show <commit>:<fichier>`), et les scripts
`scripts/verify-apns-entitlement*.sh` sont conservés pour le jour où un Mac de build muni
d'un compte Apple Developer sera disponible.

**Protection de `main` à activer dans GitHub** (réglage du dépôt, pas de fichier) :
*Require a pull request before merging*, *Require status checks to pass* → cocher le job
`ci.yml / Analyse, format et tests`, et *Do not allow bypassing the above settings*.

Les publications (`apk.yml`, `ios.yml`) restent manuelles : c'est l'approbation humaine.
Pour exiger un second regard, créer un *Environment* GitHub nommé `production`, y placer
des *required reviewers*, et ajouter `environment: production` au job concerné.

## 2. Tests

| Type | Commande | Où |
|---|---|---|
| Unitaires et widgets | `flutter test` | local et CI, à chaque poussée |
| Intégration Supabase | `flutter test test/integration --tags integration --dart-define=...` | **manuel, préproduction uniquement** |
| Base de données (pgTap) | `psql "$DATABASE_URL" -f supabase/tests/01…03` | préproduction, après migration |

Les tests d'intégration refusent de s'exécuter contre la production
(`test/integration/smoke_test.dart` compare l'URL au projet `ymrrjhxzuvjpgnjebnnm`).
Ils vérifient : connexion et profil, URL signées du stockage privé, montants lus côté
serveur, refus d'un achat de pack numérique depuis l'application, et refus d'auto-promotion
du rôle.

## 3. Journalisation

| Où | Quoi |
|---|---|
| Edge Functions → *Logs* | chaque fonction écrit ses refus et ses erreurs (`console.error`), sans jeton ni donnée personnelle. |
| `push_attempts` | un enregistrement par appareil et par envoi : `sent`, `drop`, `retry`, `failed` (le jeton n'apparaît que par ses 6 derniers caractères). |
| `saspay_events` | chaque webhook reçu, avec son statut (`applied`, `ignored`, `failed`) et l'erreur. |
| `admin_actions` | journal append-only des actions d'administration (KYC, rôles, blocages, réglages). |
| `ops_alerts` | alertes : échecs push, montants inattendus, incidents SasPay, rapport de santé. |

Aucune donnée sensible n'est journalisée : jamais de numéro de téléphone, d'adresse
exacte, de clé, de jeton complet ni de pièce d'identité.

## 4. Alertes

`health-report` rassemble les signaux et n'alerte que s'il y a une anomalie :

| Contrôle | Seuil | Gravité |
|---|---|---|
| `push_attempts_failed_1h` | ≥ 10 échecs sur une heure | warning |
| `push_outbox_bloquee` | une notification abandonnée après 5 essais | critical |
| `saspay_events_failed_24h` | ≥ 1 événement non appliqué | warning / critical |
| `paiements_sans_montant_verifie` | ≥ 1 | critical |
| `kyc_en_attente_3j` | ≥ 20 dossiers | warning |
| `ops_alerts_non_acquittees` | ≥ 1 | warning |

Appel (secret obligatoire, `HEALTH_REPORT_SECRET`) :

```bash
curl -sS -X POST \
  -H "x-health-secret: $HEALTH_REPORT_SECRET" \
  https://ymrrjhxzuvjpgnjebnnm.supabase.co/functions/v1/health-report
```

Réponse : `{"status":"ok|warning|critical","checks":[…]}`. En cas d'anomalie, une ligne est
écrite dans `ops_alerts` et, si `ALERT_WEBHOOK_URL` est configuré, un message part vers
Slack/Discord.

**À faire sans attendre** : poser `HEALTH_REPORT_SECRET` et `ALERT_WEBHOOK_URL`
(Supabase → Edge Functions → Secrets). Sans le premier, la fonction refuse toute réponse ;
sans le second, les alertes restent dans la base.

## 5. Corrections d'exploitation courantes

```sql
-- File push bloquée : relancer un envoi manuel
select public.claim_push_batch(50);           -- voir NOTIFICATIONS.md
update push_outbox set attempt_count = 0, next_attempt_at = now()
where processed_at is null and attempt_count >= 5;

-- Événement SasPay en échec : après vérification chez SasPay
select id, status, error from saspay_events
where status = 'failed' order by received_at desc limit 20;

-- Acquitter les alertes traitées
update ops_alerts set acknowledged_at = now() where acknowledged_at is null;
```

Un paiement confirmé **ne peut pas** être remis en attente (déclencheur) : toute correction
passe par un remboursement côté SasPay et une écriture au journal, pas par une mise à jour
silencieuse de la base.

## 6. Sauvegardes

Supabase réalise des sauvegardes quotidiennes (plan gratuit : restauration limitée).
Vérifier une fois par mois : *Database → Backups*, date de la dernière sauvegarde, et faire
un `pg_dump` mensuel conservé hors du fournisseur.
