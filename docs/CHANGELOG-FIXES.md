# Journal des corrections

Une entrée par lot. Pour chaque lot : ce qui est corrigé, ce qui doit encore être validé
sur un téléphone réel, et les points de vigilance pour la mise en production.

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
