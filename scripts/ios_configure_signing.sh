#!/usr/bin/env bash
# Renseigne l'identite de signature iOS et la cle Google Maps dans le projet.
#
#   ./scripts/ios_configure_signing.sh --check
#   ./scripts/ios_configure_signing.sh --team ABCDE12345
#   ./scripts/ios_configure_signing.sh --team ABCDE12345 --maps-key AIza...
#
# --team      ecrit DEVELOPMENT_TEAM dans ios/Runner.xcodeproj/project.pbxproj
# --maps-key  ecrit MAPS_API_KEY dans ios/Flutter/Maps.xcconfig (droits 600)
#
# Le script ne fabrique jamais de valeur de remplacement : sans argument il
# affiche seulement l'etat courant du projet.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PBX="$ROOT/ios/Runner.xcodeproj/project.pbxproj"
MAPS="$ROOT/ios/Flutter/Maps.xcconfig"
TEAM=""
MAPS_KEY=""
CHECK=0

die() { printf 'ERREUR : %s\n' "$1" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --team) TEAM="${2:-}"; shift 2 ;;
    --maps-key) MAPS_KEY="${2:-}"; shift 2 ;;
    --check) CHECK=1; shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) die "argument inconnu : $1" ;;
  esac
done

[ -f "$PBX" ] || die "project.pbxproj introuvable : $PBX"
[ -f "$MAPS" ] || die "Maps.xcconfig introuvable : $MAPS"

current_team=$(grep -m1 'DEVELOPMENT_TEAM' "$PBX" | cut -d= -f2 | tr -d ' ;"' || true)
current_key=$(sed -nE 's/^MAPS_API_KEY=(.*)$/\1/p' "$MAPS" | head -1)
bundle_id=$(grep -m1 'PRODUCT_BUNDLE_IDENTIFIER = ' "$PBX" | cut -d= -f2 | tr -d ' ;"' || true)

printf 'Bundle id          : %s\n' "${bundle_id:-inconnu}"
printf 'DEVELOPMENT_TEAM   : %s\n' "${current_team:-(absent)}"
printf 'MAPS_API_KEY (iOS) : %s\n' "${current_key:-(vide)}"

if [ "$CHECK" = "1" ]; then
  if [ -z "$current_team" ]; then
    printf '%s\n' "  -> absent : l archivage echouera tant que la team n est pas renseignee."
  fi
  if [ -z "$current_key" ]; then
    printf '%s\n' "  -> vide : la carte iOS reste remplacee par la liste des depanneurs."
  fi
  exit 0
fi

if [ -n "$TEAM" ]; then
  case "$TEAM" in
    [A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9]) ;;
    *) die "un Team ID Apple fait exactement 10 caracteres alphanumeriques majuscules." ;;
  esac
  if grep -q 'DEVELOPMENT_TEAM' "$PBX"; then
    perl -0pi -e "s/DEVELOPMENT_TEAM = [^;]*;/DEVELOPMENT_TEAM = $TEAM;/g" "$PBX"
  else
    perl -0pi -e "s/(PRODUCT_BUNDLE_IDENTIFIER = com\.godepanne\.app;)/\$1\n\t\t\t\tDEVELOPMENT_TEAM = $TEAM;/g" "$PBX"
  fi
  printf 'DEVELOPMENT_TEAM = %s ecrit dans %s configuration(s).\n' "$TEAM" "$(grep -c 'DEVELOPMENT_TEAM' "$PBX")"
fi

if [ -n "$MAPS_KEY" ]; then
  printf 'MAPS_API_KEY=%s\n' "$MAPS_KEY" > "$MAPS"
  chmod 600 "$MAPS"
  printf '%s\n' "MAPS_API_KEY ecrite dans ios/Flutter/Maps.xcconfig."
fi

if [ -z "${TEAM}${MAPS_KEY}" ]; then
  printf '%s\n' "Rien a faire : aucun argument fourni (voir --help)."
fi
