import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Signaturdaten kommen aus android/key.properties. Die Datei liegt nicht im
// Repository – lokal wird sie von Hand angelegt, in der CI aus Secrets
// geschrieben (siehe docs/RELEASING.md).
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        load(FileInputStream(keystorePropertiesFile))
    }
}
val hasReleaseSigning = keystorePropertiesFile.exists()

// Selbst-Update ueber GitHub (siehe docs/UPDATES.md).
//
// Nur die APK fuer GitHub darf sich selbst aktualisieren. Das AAB fuer
// Google Play baut ohne – Play verbietet Apps, die sich an Play vorbei
// installieren (REQUEST_INSTALL_PACKAGES). Die Berechtigungen stehen deshalb
// in einem eigenen Manifest, das nur mit NEUROHELP_SELF_UPDATE=true dazukommt
// (release.yml setzt das fuer die APK).
val selfUpdate = providers.environmentVariable("NEUROHELP_SELF_UPDATE").orNull == "true"

// "Aufgaben aus anderen Apps" (docs/APP-EINGANG.md) braucht den
// Benachrichtigungs-Zugriff. Play Protect sperrt jede App damit, die aus dem
// Browser installiert wird. Die Standard-APK fuer GitHub baut deshalb ohne
// (NEUROHELP_APP_INPUT=false, setzt release.yml). Debug, AAB und die APK
// "mit-app-eingang" behalten den Dienst.
val appInput = providers.environmentVariable("NEUROHELP_APP_INPUT").orNull != "false"

android {
    namespace = "will.neurohelp.help"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "will.neurohelp.help"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (hasReleaseSigning) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    sourceSets {
        if (selfUpdate) {
            getByName("release").manifest.srcFile("src/selfUpdate/AndroidManifest.xml")
        }
    }

    buildTypes {
        release {
            // Ohne hinterlegten Keystore mit dem Debug-Schlüssel signieren,
            // damit ein Release-Build auch ohne Secrets durchläuft. Zum
            // Veröffentlichen ist der echte Keystore Pflicht.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            // Eigene Regeln, ohne die der Release-Build beim Start abstuerzt
            // (siehe proguard-rules.pro).
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

// Hoechste Prioritaet beim Zusammenfuehren der Manifeste - nur so greift das
// `tools:node="remove"` gegen den Eintrag im Haupt-Manifest.
androidComponents {
    onVariants { variant ->
        if (!appInput) {
            variant.sources.manifests.addStaticManifestFile("src/withoutAppInput/AndroidManifest.xml")
        }
    }
}

// Mit --split-per-abi gibt Flutter jeder Teil-APK einen eigenen Versionscode.
// Android liesse dann den Wechsel zurueck zur APK fuer alle Geraete nicht zu
// (tool/ci/check_version_code.sh). Flutter setzt ihn ueber die alte
// Variant-API, die neue kommt dagegen nicht an. Deshalb hier derselbe Weg:
// Das Flutter-Plugin hat sich oben zuerst eingetragen, dieser Block laeuft
// danach. In afterEvaluate waere es zu spaet, dann ist der Wert schon fest.
@Suppress("DEPRECATION")
(extensions.getByName("android") as com.android.build.gradle.AbstractAppExtension)
    .applicationVariants.all {
        outputs.all {
            (this as com.android.build.gradle.api.ApkVariantOutput).versionCodeOverride =
                flutter.versionCode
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

dependencies {
    // Hintergrundarbeit, die auch bei geschlossener App und nach einem
    // Neustart weiterlaeuft: die taegliche Update-Pruefung.
    implementation("androidx.work:work-runtime-ktx:2.10.1")
    // Benachrichtigungen und MessagingStyle (Nachrichten aus WhatsApp & Co.
    // lesen). Kommt ohnehin ueber Flutter mit, hier ausdruecklich.
    implementation("androidx.core:core-ktx:1.20.0")

    // Nur die Update-Regeln (UpdateRulesTest). org.json ist im android.jar
    // fuer Unit-Tests bloss eine Attrappe, deshalb das echte.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
}
