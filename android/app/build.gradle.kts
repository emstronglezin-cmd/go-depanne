import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firebase : le plugin Google Services est appliqué **seulement** si
// google-services.json est présent. Le fichier n'est jamais commité (secret CI) :
// un contributeur sans secrets doit pouvoir compiler.
//
// Note : un `if` n'est pas autorisé dans le bloc `plugins { }` (erreur de script
// Gradle), d'où l'application conditionnelle ci-dessous.
val googleServicesConfig = file("google-services.json")
if (googleServicesConfig.exists()) {
    apply(plugin = "com.google.gms.google-services")
} else {
    logger.lifecycle(
        "google-services.json absent : build sans Firebase (aucune notification push)."
    )
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    localProperties.load(FileInputStream(localPropertiesFile))
}

android {
    namespace = "com.godepanne.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    packaging {
        jniLibs {
            // Compresse les bibliothèques natives. Sans ça, plusieurs téléphones
            // (Tecno, Infinix, Itel) refusent l’APK : package invalide ou pas à jour.
            useLegacyPackaging = true
        }
    }

    defaultConfig {
        applicationId = "com.godepanne.app"
        // Fixé explicitement : firebase_messaging exige au moins 21, geolocator et
        // l'embedding Flutter actuel demandent 23. Ne pas revenir à flutter.minSdkVersion.
        minSdk = 23
        // Play Console, depuis le 31 août 2026, refuse un target inférieur à 36
        // pour une nouvelle application téléphone. Ne pas redescendre à 34.
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["MAPS_API_KEY"] = localProperties.getProperty("MAPS_API_KEY", "")
    }

    signingConfigs {
        getByName("debug") {
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
        create("release") {
            // v1 est requis par d’anciens installateurs de fichiers, même si v2 existe.
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
            enableV4Signing = false
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                // Jamais de clé jetable en CI : apk.yml refuse de construire sans keystore.
                signingConfigs.getByName("debug")
            }
            // Symboles de pile pour lire les rapports de plantage Play Console.
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
        debug {
            // Pas de suffixe de package : google-services.json ne déclare qu'un seul
            // identifiant, et un suffixe ferait échouer Firebase en debug.
            versionNameSuffix = "-debug"
        }
    }

    // Deux variantes (--flavor). `staging` a un identifiant distinct pour pouvoir
    // installer les deux applications côte à côte et ne jamais publier un build
    // de test par erreur. Le nom affiché vient de resValue.
    // AGP 9 désactive par défaut les valeurs de ressources par variante :
    // sans ceci, `resValue("string", "app_name", ...)` fait échouer la
    // configuration (« contains custom resource values, but the feature is
    // disabled »).
    buildFeatures {
        resValues = true
    }

    flavorDimensions += "env"
    productFlavors {
        create("production") {
            dimension = "env"
            applicationIdSuffix = ""
            resValue("string", "app_name", "Go Dépanne")
        }
        create("staging") {
            dimension = "env"
            applicationIdSuffix = ".staging"
            versionNameSuffix = "-staging"
            resValue("string", "app_name", "Go Dépanne test")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}


