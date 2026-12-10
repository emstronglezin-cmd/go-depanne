#!/usr/bin/env bash
# Vérifie, sans Xcode, que chaque configuration du projet iOS porte bien
# l'entitlements APNs attendu :
#
#   * Debug   → ios/Runner/RunnerDebug.entitlements, aps-environment = development
#   * Release → ios/Runner/Runner.entitlements,      aps-environment = production
#   * Profile → ios/Runner/Runner.entitlements,      aps-environment = production
#
# Un réglage unique « production » partout était le défaut d'origine : un build
# Debug n'obtient alors qu'un jeton de production que Firebase tente de joindre
# en sandbox, et aucune notification n'arrive.
#
# Usage : verify-apns-entitlement-config.sh [chemin/du/projet.xcodeproj]
# Sortie : 0 si cohérent, 1 sinon.
set -euo pipefail

PROJECT="${1:-ios/Runner.xcodeproj}"
PBX="$PROJECT/project.pbxproj"

fail() { echo "::error::$*" >&2; exit 1; }

[ -f "$PBX" ] || fail "project.pbxproj introuvable : $PBX"
command -v python3 >/dev/null || fail "python3 requis."

python3 - "$PBX" <<'PY'
import re
import sys
import xml.etree.ElementTree as ET

pbx_path = sys.argv[1]
source = open(pbx_path, encoding="utf-8").read()

# Découpage des XCBuildConfiguration pour associer chemin d'entitlements et nom.
blocks = re.findall(
    r"([0-9A-F]{24}) /\* (\w+) \*/ = \{\s*isa = XCBuildConfiguration;(.*?)\n\t\t\};",
    source,
    re.S,
)
if not blocks:
    print("::error::Aucune XCBuildConfiguration lisible dans project.pbxproj.")
    sys.exit(1)

# Le target Runner porte PRODUCT_BUNDLE_IDENTIFIER = com.godepanne.app ; les
# blocs RunnerTests portent BUNDLE_LOADER / TEST_HOST et sont ignorés.
app_blocks = {}
for _ident, name, body in blocks:
    if "PRODUCT_BUNDLE_IDENTIFIER = com.godepanne.app;" not in body:
        continue
    match = re.search(r"CODE_SIGN_ENTITLEMENTS = ([^;]+);", body)
    app_blocks[name] = match.group(1).strip() if match else None

expected = {
    "Debug": ("Runner/RunnerDebug.entitlements", "development"),
    "Release": ("Runner/Runner.entitlements", "production"),
    "Profile": ("Runner/Runner.entitlements", "production"),
}

errors = []
for config, (wanted_path, wanted_env) in expected.items():
    if config not in app_blocks:
        errors.append(f"configuration {config} absente du target Runner.")
        continue
    actual_path = app_blocks[config]
    if actual_path != wanted_path:
        errors.append(
            f"{config} : CODE_SIGN_ENTITLEMENTS = {actual_path}, attendu {wanted_path}."
        )
        continue
    file_path = f"ios/{wanted_path}" if not wanted_path.startswith("ios/") else wanted_path
    try:
        tree = ET.parse(file_path)
    except FileNotFoundError:
        errors.append(f"{config} : fichier {file_path} introuvable.")
        continue
    except ET.ParseError as error:
        errors.append(f"{config} : {file_path} illisible ({error}).")
        continue
    values = [node.text for node in tree.getroot().iter("string")]
    if wanted_env not in values:
        errors.append(
            f"{config} : {file_path} ne contient pas aps-environment = {wanted_env} "
            f"(valeurs trouvées : {values})."
        )

# UIBackgroundModes doit conserver remote-notification.
try:
    info = ET.parse("ios/Runner/Info.plist")
    texts = [node.text for node in info.getroot().iter("string")]
    if "remote-notification" not in texts:
        errors.append("Info.plist : UIBackgroundModes ne contient pas remote-notification.")
except Exception as error:  # noqa: BLE001 - message explicite suffit
    errors.append(f"Info.plist illisible : {error}")

if errors:
    for message in errors:
        print(f"::error::{message}")
    sys.exit(1)

print(
    "Entitlements APNs cohérents : Debug→development (RunnerDebug.entitlements), "
    "Release/Profile→production (Runner.entitlements), remote-notification déclaré."
)
PY
