plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    // Release lint checks this module only: on plugins it crashes under AGP 9.3.1 (see the root
    // build.gradle.kts).
    lint { checkDependencies = false }
    namespace = "dev.atlas.atlas"
    // flutter_local_notifications (reminders) needs 37.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications uses java.time on older Androids.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // The React Native app's id: the Play listing's. A pre-release uploads this app to its
        // internal track (release.yml), so testers' installs update from React Native to Flutter.
        // ATLAS_APP_ID overrides it for a fork, as apps/mobile/app.config.ts reads it.
        applicationId = System.getenv("ATLAS_APP_ID")?.takeIf { it.isNotEmpty() } ?: "dev.sejder.atlastodo"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // From pubspec.yaml's `version: X.Y.Z+CODE`, which version:bump keeps in step with app.json.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "Atlas Todo"
    }

    // The release's upload key when ANDROID_KEYSTORE names one (release.yml, as the React Native
    // app's), else the debug key so `flutter run --release` works locally.
    val keystore = System.getenv("ANDROID_KEYSTORE")?.takeIf { it.isNotEmpty() }
    signingConfigs {
        if (keystore != null) {
            create("upload") {
                storeFile = file(keystore)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    // Only the release signed with the upload key (release.yml) is the official app. Every other
    // build (debug, or a release signed with the debug key) is "Atlas Todo Dev" with its own id, so
    // it installs beside the official one.
    val official = keystore != null
    buildTypes {
        debug {
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appLabel"] = "Atlas Todo Dev"
        }
        release {
            signingConfig = signingConfigs.getByName(if (official) "upload" else "debug")
            if (!official) {
                applicationIdSuffix = ".dev"
                manifestPlaceholders["appLabel"] = "Atlas Todo Dev"
            }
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // SY-P: passkeys (MainActivity.kt).
    implementation("androidx.credentials:credentials:1.5.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.5.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
}
