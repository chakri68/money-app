plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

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
        create("core") {
            dimension = "distribution"
            applicationIdSuffix = ".core"
        }
        create("capture") {
            dimension = "distribution"
        }
    }

    buildFeatures {
        // shortcut_package (below), and BuildConfig.APPLICATION_ID for the test that checks it.
        resValues = true
        buildConfig = true
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// The launcher shortcuts (capture, res/xml/shortcuts.xml) name this build's
// own package: generated per variant, so a suffix on a flavor or build type
// can never point them at another app (QuickLinksTest checks it).
androidComponents {
    onVariants { variant ->
        variant.resValues.put(
            variant.makeResValueKey("string", "shortcut_package"),
            variant.applicationId.map { com.android.build.api.variant.ResValue(it, null) },
        )
    }
}

// Unit tests read the generated resources of their variant.
tasks.withType<Test>().configureEach {
    systemProperty("money.buildDir", layout.buildDirectory.get().asFile.path)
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
    // JVM unit tests for the pure capture code (SmsFilter).
    "testCaptureImplementation"("junit:junit:4.13.2")
}
