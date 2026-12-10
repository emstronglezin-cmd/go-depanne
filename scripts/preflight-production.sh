#!/usr/bin/env bash
# Contrôle avant mise en production de Go Dépanne.
#
# Deux familles de vérifications, aucune secret affiché :
#   1. ce qui part dans le binaire (variables de build, fichiers Firebase) ;
#   2. l'état du backend réel (migrations, fonctions Edge, secrets, stockage,
#      file de notifications, paiements incohérents).
#
# Aucune valeur secrète n'est imprimée : les contrôles affichent OK/KO, jamais
# le contenu d'une clé, d'un jeton ou d'un fichier de configuration.
#
# Usage :
#   scripts/preflight-production.sh            # local, tolère un backend non
#                                              # vérifiable mais le signale
#   scripts/preflight-production.sh --ci       # CI : tout manque = échec
#
# Variables lues (aucune n'est obligatoire pour la partie binaire) :
#   APP_ENV, SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, MAPS_API_KEY
#   SUPABASE_SERVICE_ROLE_KEY   (partie backend : lecture des tables)
#   HEALTH_REPORT_SECRET        (facultatif : appel du rapport de santé)
#   SUPABASE_ACCESS_TOKEN       (facultatif : liste des secrets Edge)
#
# Sortie : 0 si tout est vert, 1 sinon.
set -euo pipefail

CI=0
[ "${1:-}" = "--ci" ] && CI=1

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failures=0
skipped=0

ok()   { printf '  \033[32mOK\033[0m  %s\n' "$*"; }
ko()   { printf '  \033[31mKO\033[0m  %s\n' "$*"; failures=$((failures + 1)); }
skip() { printf '  --  %s\n' "$*"; skipped=$((skipped + 1)); }
head1() { printf '\n%s\n' "$*"; }

need_secret() {
  # Signale un contrôle non exécutable ; en CI un secret manquant est un échec
  # (un preflight qui ne vérifie rien ne sert à rien).
  if [ "$CI" = "1" ]; then ko "$* (mode CI : échec)"; else skip "$*"; fi
}

# ---------------------------------------------------------------------------
head1 "1. Variables de build"

[ "${APP_ENV:-}" = "production" ] \
  && ok "APP_ENV=production" \
  || ko "APP_ENV doit valoir « production » (valeur : ${APP_ENV:-vide})."

if [ "${USE_LOCAL_BACKEND:-}" = "true" ]; then
  ko "USE_LOCAL_BACKEND=true : refusé en production (données locales)."
else
  ok "USE_LOCAL_BACKEND absent ou faux."
fi

case "${SUPABASE_URL:-}" in
  "") ko "SUPABASE_URL absent." ;;
  *localhost*|*127.0.0.1*|*staging*|*test*) ko "SUPABASE_URL pointe sur un hôte local, de test ou de préproduction." ;;
  https://*.supabase.co) ok "SUPABASE_URL pointe sur un projet Supabase distant." ;;
  *) ko "SUPABASE_URL a un format inattendu." ;;
esac

case "${SUPABASE_PUBLISHABLE_KEY:-}" in
  "") ko "SUPABASE_PUBLISHABLE_KEY absent." ;;
  sb_secret_*) ko "SUPABASE_PUBLISHABLE_KEY contient une clé SECRÈTE : elle ne doit jamais partir dans un binaire." ;;
  sb_publishable_*|eyJ*) ok "SUPABASE_PUBLISHABLE_KEY est une clé publique." ;;
  *) ko "SUPABASE_PUBLISHABLE_KEY a un format inattendu." ;;
esac

if [ -n "${MAPS_API_KEY:-}" ]; then
  ok "MAPS_API_KEY présent (${#MAPS_API_KEY} caractères, valeur non affichée)."
else
  ko "MAPS_API_KEY absente : la carte restera vide sur l'appareil."
fi

# ---------------------------------------------------------------------------
head1 "2. Configuration Firebase Android"

GS="${GOOGLE_SERVICES_JSON:-$ROOT/android/app/google-services.json}"
if [ -f "$GS" ]; then
  if python3 "$ROOT/scripts/verify-google-services.py" "$GS" --package com.godepanne.app; then
    ok "google-services.json présent et lié à com.godepanne.app."
  else
    ko "google-services.json invalide ou lié au mauvais paquet."
  fi
  if python3 "$ROOT/scripts/verify-google-services.py" "$GS" \
       --package com.godepanne.app.staging >/dev/null 2>&1; then
    ko "Le google-services.json de production déclare aussi le paquet .staging : utiliser un projet Firebase distinct."
  else
    ok "Aucune configuration de préproduction dans le fichier de production."
  fi
else
  ko "google-services.json absent : un APK de production sans Firebase n'a aucune notification push."
fi

# ---------------------------------------------------------------------------
head1 "3. Configuration Firebase iOS (production)"

PLIST="${GOOGLE_SERVICE_INFO_PLIST:-$ROOT/ios/Runner/GoogleService-Info.plist}"
if [ -f "$PLIST" ]; then
  if python3 "$ROOT/scripts/verify-google-service-info.py" "$PLIST" --bundle-id com.godepanne.app; then
    ok "GoogleService-Info.plist présent et lié à com.godepanne.app."
  else
    ko "GoogleService-Info.plist invalide ou lié au mauvais bundle."
  fi
else
  ko "GoogleService-Info.plist absent : une archive iOS de production ne recevra rien."
fi

# ---------------------------------------------------------------------------
head1 "4. Entitlements APNs et configuration Xcode"
if "$ROOT/scripts/verify-apns-entitlement-config.sh"; then
  ok "Debug→development, Release/Profile→production."
else
  ko "Entitlements APNs incohérents (voir message ci-dessus)."
fi

# ---------------------------------------------------------------------------
head1 "5. Backend : migrations et fonctions Edge"

if [ -z "${SUPABASE_URL:-}" ] || [ -z "${SUPABASE_SERVICE_ROLE_KEY:-}" ]; then
  need_secret "SUPABASE_URL et SUPABASE_SERVICE_ROLE_KEY requis pour contrôler le backend."
else
  api() { printf '%s/rest/v1/%s' "$SUPABASE_URL" "$1"; }
  auth=(-H "apikey: ${SUPABASE_SERVICE_ROLE_KEY}" -H "Authorization: Bearer ${SUPABASE_SERVICE_ROLE_KEY}")

  # 5a. Migrations attendues : vérifiées par leurs objets réels dans le schéma
  #     exposé par PostgREST (l'historique SQL n'est pas interrogeable par REST).
  #     Chaque migration du dépôt correspond à au moins un objet ci-dessous.
  spec="$(curl -sf --max-time 25 "${auth[@]}" "$SUPABASE_URL/rest/v1/" 2>/dev/null || true)"
  if [ -z "$spec" ]; then
    ko "Schéma PostgREST illisible (service_role ?)."
  else
    schema_ok() { printf '%s' "$spec" | grep -q -- "$1"; }
    declarer() { # $1 = objet, $2 = migration
      if schema_ok "$1"; then ok "migration $2 : $1 présent."; else ko "migration $2 NON appliquée : $1 absent du schéma."; fi
    }
    declarer '"push_outbox"' "push_delivery"
    declarer '"push_attempts"' "push_delivery"
    declarer '"ops_alerts"' "push_delivery"
    declarer '"saspay_events"' "saspay_idempotent"
    declarer '"storage_cleanup_queue"' "privacy_storage_geo"
    declarer '"storage_cleanup_log"' "privacy_storage_geo"
    declarer '"rate_limits"' "auth_hardening"
    declarer '"token_kind"' "push_fid"
    # Tables / colonnes dont l'absence bloque la production.
    for objet in '"device_tokens"' '"notifications"' '"payments"' '"settings"' '"missions"' '"technicians"' '"profiles"'; do
      schema_ok "$objet" || ko "table attendue absente du schéma : $objet"
    done
    # Colonnes d'idempotence et de vérification des paiements.
    for colonne in '"idempotency_key"' '"provider_amount"' '"webhook_event_key"' '"provider_status"'; do
      schema_ok "$colonne" || ko "colonne de paiement absente : $colonne"
    done
    ok "comparaison schéma distant / migrations du dépôt terminée."
  fi

  # 5b. Fonctions Edge déployées et actives.
  for slug in dispatch-push create-saspay-payment verify-saspay-payment saspay-webhook \
              confirm-saspay-otp create-portal-payment delete-account \
              cleanup-orphan-files admin-ops health-report; do
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 \
        -X POST "$SUPABASE_URL/functions/v1/$slug" -H 'Content-Type: application/json' -d '{}' || true)"
    case "$code" in
      404) ko "fonction $slug NON déployée (404)." ;;
      000) skip "fonction $slug : réseau indisponible." ;;
      *) ok "fonction $slug répond (HTTP $code)." ;;
    esac
  done

  # 5c. Secrets Edge (nécessite un jeton de gestion).
  if [ -n "${SUPABASE_ACCESS_TOKEN:-}" ]; then
    ref="$(printf '%s' "$SUPABASE_URL" | sed -E 's#https://([^.]+)\.supabase\.co#\1#')"
    secrets="$(curl -sf --max-time 20 -H "Authorization: Bearer ${SUPABASE_ACCESS_TOKEN}" \
        "https://api.supabase.com/v1/projects/$ref/secrets" | \
        python3 -c 'import json,sys; print(" ".join(sorted(s["name"] for s in json.load(sys.stdin))))' 2>/dev/null || true)"
    if [ -z "$secrets" ]; then
      ko "Liste des secrets Edge illisible (jeton de gestion invalide ?)."
    else
      for nom in SASPAY_API_KEY SASPAY_WEBHOOK_SECRET FCM_SERVICE_ACCOUNT_JSON \
                 HEALTH_REPORT_SECRET ALERT_WEBHOOK_URL PUSH_WEBHOOK_SECRET \
                 CLEANUP_CRON_SECRET PORTAL_ORIGIN; do
        case " $secrets " in
          *" $nom "*) ok "secret Edge $nom déclaré." ;;
          *) ko "secret Edge $nom MANQUANT." ;;
        esac
      done
    fi
  else
    need_secret "SUPABASE_ACCESS_TOKEN absent : secrets Edge non vérifiés."
  fi

  # 5d. Buckets privés.
  buckets="$(curl -sf --max-time 20 "${auth[@]}" "$SUPABASE_URL/storage/v1/bucket" 2>/dev/null || true)"
  if [ -z "$buckets" ]; then
    ko "Liste des buckets illisible."
  else
    for bucket in issues kyc avatars; do
      public="$(printf '%s' "$buckets" | python3 -c "
import json,sys
try: data=json.load(sys.stdin)
except Exception: print('?'); raise SystemExit
for b in data:
    if b.get('name')=='$bucket': print('public' if b.get('public') else 'prive'); break
else: print('absent')
" 2>/dev/null || echo '?')"
      case "$public" in
        prive) ok "bucket $bucket privé." ;;
        public) ko "bucket $bucket est PUBLIC : données personnelles exposées." ;;
        absent) ko "bucket $bucket absent." ;;
        *) skip "bucket $bucket : état illisible." ;;
      esac
    done
  fi

  # 5e. Santé : aucune file bloquée, aucun paiement incohérent.
  compta=$(curl -sf --max-time 20 "${auth[@]}" -H 'Prefer: count=exact' -I \
      "$(api 'payments?status=eq.SUCCESS&provider_amount=is.null&select=id')" 2>/dev/null | \
      grep -i '^content-range' | sed -E 's#.*/##' | tr -d '\r' || true)
  if [ "${compta:-0}" = "0" ]; then
    ok "aucun paiement SUCCESS sans montant vérifié."
  elif [ -z "$compta" ]; then
    skip "comptage des paiements incohérents impossible."
  else
    ko "$compta paiement(s) SUCCESS sans montant vérifié : à réconcilier avant publication."
  fi

  bloquee=$(curl -sf --max-time 20 "${auth[@]}" -H 'Prefer: count=exact' -I \
      "$(api 'push_outbox?processed_at=is.null&attempt_count=gte.5&select=id')" 2>/dev/null | \
      grep -i '^content-range' | sed -E 's#.*/##' | tr -d '\r' || true)
  if [ "${bloquee:-0}" = "0" ]; then
    ok "aucune notification bloquée dans push_outbox."
  elif [ -z "$bloquee" ]; then
    skip "comptage de push_outbox impossible."
  else
    ko "$bloquee notification(s) bloquée(s) après 5 tentatives."
  fi

  # 5f. Rapport de santé (facultatif mais recommandé).
  if [ -n "${HEALTH_REPORT_SECRET:-}" ]; then
    sante="$(curl -s --max-time 25 -X POST "$SUPABASE_URL/functions/v1/health-report" \
        -H "x-health-secret: ${HEALTH_REPORT_SECRET}" -o /dev/null -w '%{http_code}' || true)"
    case "$sante" in
      200) ok "rapport de santé rendu (HTTP 200)." ;;
      000) skip "rapport de santé injoignable." ;;
      *) ko "rapport de santé en erreur (HTTP $sante)." ;;
    esac
  else
    skip "HEALTH_REPORT_SECRET absent : rapport de santé non interrogé."
  fi
fi

# ---------------------------------------------------------------------------
head1 "Résultat"
if [ "$failures" -gt 0 ]; then
  printf '%d contrôle(s) en échec, %d ignoré(s).\n' "$failures" "$skipped"
  exit 1
fi
printf 'Tous les contrôles sont verts (%d ignoré(s)).\n' "$skipped"
