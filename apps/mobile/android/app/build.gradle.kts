import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: android/key.properties (git-ignored) or, in CI, the
// MONEY_KEYSTORE_PATH / MONEY_KEYSTORE_PASSWORD / MONEY_KEY_ALIAS /
// MONEY_KEY_PASSWORD environment variables. Without either, release builds
// fall back to the debug key so `flutter run --release` still works locally.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun signingValue(prop: String, env: String): String? =
    keyProps.getProperty(prop) ?: System.getenv(env)?.takeIf { it.isNotEmpty() }
val releaseStoreFile = signingValue("storeFile", "MONEY_KEYSTORE_PATH")

android {
    namespace = "app.money.money_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "app.money.money_app"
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

    // core: no restricted permissions, installs anywhere.
    // capture: adds SMS (and later notification-listener) capture. See spec §2.
    flavorDimensions += "distribution"
    productFlavors {
        // Each flavor lists its CPUs (gradle.properties turns off Flutter's
        // own list, which Android merged with a flavor's and so kept 32-bit).
        create("core") {
            dimension = "distribution"
            applicationIdSuffix = ".core"
            // Flutter's own list, as before.
            ndk { abiFilters += listOf("armeabi-v7a", "arm64-v8a", "x86_64") }
        }
        create("capture") {
            dimension = "distribution"
            // 64-bit only: LiteRT-LM (the on-device model) has no 32-bit
            // build. Without this the APK and Play bundle carried other
            // libraries' 32-bit ARM copies, and Play would offer the app to
            // 32-bit phones it can't run on. x86_64: emulators.
            ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
        }
    }

    packaging {
        jniLibs {
            // ML Kit's text recognition (F2) ships a 32-bit ARM library too;
            // the capture app needs 64-bit (LiteRT-LM has no 32-bit build).
            excludes += "lib/armeabi-v7a/libmlkit_google_ocr_pipeline.so"
        }
    }

    buildFeatures {
        // BuildConfig.APPLICATION_ID: QuickLinksTest checks shortcuts.xml's
        // literal targetPackage against each variant's id.
        buildConfig = true
    }

    signingConfigs {
        if (releaseStoreFile != null) {
            create("release") {
                storeFile = file(releaseStoreFile)
                storePassword = signingValue("storePassword", "MONEY_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "MONEY_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "MONEY_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(
                if (releaseStoreFile != null) "release" else "debug"
            )
            // No R8: much of the app is reached only by reflection or from
            // native code (WorkManager's Room database, LiteRT-LM's JNI, ML
            // Kit, sqlite3mc), which shrinking breaks at runtime (v1.0.0
            // crashed at start: WorkDatabase_Impl's constructor was removed).
            // The code is open source, so obfuscation buys nothing.
            isMinifyEnabled = false
            isShrinkResources = false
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
    // capture flavor: background processing of the SMS queue.
    "captureImplementation"("androidx.work:work-runtime:2.10.1")
    "captureImplementation"("androidx.core:core:1.15.0")
    // On-device LLM for format proposals (ADR-001).
    "captureImplementation"("com.google.ai.edge.litertlm:litertlm-android:0.20.0")
    // Receipts' text when the model cannot see images (F2): ML Kit text
    // recognition v2, the bundled Latin model (in the APK: no Play services
    // download, works offline). Its network permissions and start-up
    // provider are removed in the capture manifest.
    "captureImplementation"("com.google.mlkit:text-recognition:16.0.1")
    // Google Play in-app updates (the capture app is the one on Play): an
    // IPC client of the Play Store app, no permissions of its own (checked
    // in the merged release manifest, android_manifest_test.dart).
    "captureImplementation"("com.google.android.play:app-update:2.1.0")
    // JVM unit tests for the pure capture code (SmsFilter).
    "testCaptureImplementation"("junit:junit:4.13.2")
    // The real org.json for JVM tests (android.jar's is a stub): the privacy
    // tile's settings are read with it, checked against Dart's contract.
    "testCaptureImplementation"("org.json:json:20240303")
}
