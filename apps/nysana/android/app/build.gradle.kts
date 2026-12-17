import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The app's own development key (key.properties, never committed): its
// SHA-1 is registered for Google sign-in, so a locally built APK can sign in
// with Google. Without the file (CI, another machine) the build falls back
// to the machine's debug key, and Google sign-in on Android is unavailable.
val devSigning = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "kz.nysana.live"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications (club reminders) needs java.time on
        // older Android versions.
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "kz.nysana.live"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        val storeFile = devSigning.getProperty("devStoreFile")
        if (storeFile != null) {
            create("nysanaDev") {
                this.storeFile = file(storeFile)
                storePassword = devSigning.getProperty("devStorePassword")
                keyAlias = devSigning.getProperty("devKeyAlias")
                keyPassword = devSigning.getProperty("devKeyPassword")
            }
        }
    }

    buildTypes {
        debug {
            signingConfigs.findByName("nysanaDev")?.let { signingConfig = it }
        }
        release {
            // Until the Google Play upload key: the development key, so
            // `flutter build apk --release` can sign in with Google too.
            signingConfig = signingConfigs.findByName("nysanaDev")
                ?: signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
