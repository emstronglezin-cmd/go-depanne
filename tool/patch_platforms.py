#!/usr/bin/env python3
"""Ajuste le projet Flutter généré pour Go Dépanne."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = "com.godepanne.app"


def replace(path: Path, old: str, new: str) -> None:
    text = path.read_text()
    if old not in text:
        print(f"skip {path}: motif absent")
        return
    path.write_text(text.replace(old, new, 1))
    print(f"patched {path}")


def main() -> None:
    gradle = ROOT / "android/app/build.gradle.kts"
    if not gradle.exists():
        gradle = ROOT / "android/app/build.gradle"
    text = gradle.read_text()
    text = text.replace("com.example.go_depanne", APP)
    if "minSdk =" in text:
        text = text.replace("minSdk = flutter.minSdkVersion", "minSdk = 23")
    if "MAPS_API_KEY" not in text and "defaultConfig" in text:
        text = text.replace(
            "versionName = flutter.versionName",
            "versionName = flutter.versionName\n        manifestPlaceholders[\"MAPS_API_KEY\"] = "
            "(project.findProperty(\"MAPS_API_KEY\") ?: \"\") as String",
        )
    gradle.write_text(text)
    print(f"gradle {gradle.name}")

    manifest = ROOT / "android/app/src/main/AndroidManifest.xml"
    man = manifest.read_text()
    perms = [
        '<uses-permission android:name="android.permission.INTERNET"/>',
        '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>',
        '<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>',
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>',
        '<uses-permission android:name="android.permission.CAMERA"/>',
    ]
    for perm in perms:
        if perm not in man:
            man = man.replace("<manifest ", "<manifest ", 1)
            man = man.replace("<application", f"    {perm}\n    <application", 1)
    if "com.google.android.geo.API_KEY" not in man:
        man = man.replace(
            "<application",
            "<application",
        )
        man = man.replace(
            "</application>",
            '        <meta-data android:name="com.google.android.geo.API_KEY" android:value="${MAPS_API_KEY}"/>\n'
            '        <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="missions"/>\n'
            "    </application>",
        )
    if "flutterEmbedding" not in man:
        man = man.replace(
            "</application>",
            '        <meta-data android:name="flutterEmbedding" android:value="2"/>\n    </application>',
        )
    manifest.write_text(man)
    print("manifest")

    plist = ROOT / "ios/Runner/Info.plist"
    if plist.exists():
        info = plist.read_text()
        extras = {
            "NSLocationWhenInUseUsageDescription": "Go Dépanne utilise votre position pour afficher les dépanneurs proches.",
            "NSCameraUsageDescription": "La caméra sert à photographier une panne ou une pièce d’identité.",
            "NSPhotoLibraryUsageDescription": "La galerie sert à joindre une photo de la panne ou du justificatif.",
            "NSUserNotificationsUsageDescription": "Les notifications signalent une demande, une acceptation ou un message.",
        }
        for key, value in extras.items():
            if key not in info:
                info = info.replace(
                    "</dict>\n</plist>",
                    f"\t<key>{key}</key>\n\t<string>{value}</string>\n</dict>\n</plist>",
                )
        if "ITSAppUsesNonExemptEncryption" not in info:
            info = info.replace(
                "</dict>\n</plist>",
                "\t<key>ITSAppUsesNonExemptEncryption</key>\n\t<false/>\n</dict>\n</plist>",
            )
        if "godepanne" not in info:
            info = info.replace(
                "</dict>\n</plist>",
                "\t<key>CFBundleURLTypes</key>\n\t<array>\n\t\t<dict>\n\t\t\t<key>CFBundleURLSchemes</key>\n\t\t\t<array>\n\t\t\t\t<string>godepanne</string>\n\t\t\t</array>\n\t\t</dict>\n\t</array>\n</dict>\n</plist>",
            )
        plist.write_text(info)
        print("plist")


if __name__ == "__main__":
    main()
