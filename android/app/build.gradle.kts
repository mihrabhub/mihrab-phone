import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "org.mihrab.mihrab_native"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The id Mihrab is published under on Google Play (the Capacitor app's), so this build updates it.
        // The Kotlin/Java namespace stays org.mihrab.mihrab_native.
        applicationId = "com.mihrab.mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The Play upload key, read from keystore.properties (storeFile, storePassword, keyAlias, keyPassword; the store
    // path relative to that file). Looked for here first, then in the Capacitor project that signed 1.0.0–1.0.4.
    // Without it the release build falls back to the debug key, which Play and the installed app will refuse.
    val releaseKeys = listOf(rootProject.file("keystore.properties"), rootProject.file("../../mihrab-legacy/mihrab-phone/android/keystore.properties"))
        .firstOrNull { it.exists() }
    signingConfigs {
        if (releaseKeys != null) {
            create("release") {
                val keys = Properties().apply { releaseKeys.inputStream().use { load(it) } }
                storeFile = File(releaseKeys.parentFile, keys.getProperty("storeFile"))
                storePassword = keys.getProperty("storePassword")
                keyAlias = keys.getProperty("keyAlias")
                keyPassword = keys.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
    // PDF text layer (quotes from text PDFs).
    implementation("com.tom-roush:pdfbox-android:2.0.27.0")
    // On-device OCR for scanned PDF pages (Arabic model downloaded on first use).
    implementation("com.github.adaptech-cz.Tesseract4Android:tesseract4android:4.8.0")
    // Lessons player with an on-disk audio cache (500 MB, least recently used first).
    implementation("androidx.media3:media3-exoplayer:1.4.1")
    implementation("androidx.media3:media3-datasource:1.4.1")
    implementation("androidx.media3:media3-database:1.4.1")
}
