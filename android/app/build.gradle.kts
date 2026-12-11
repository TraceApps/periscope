import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties (gitignored), pointing at
// the TraceApps keystore the whole family signs with
// (~/.android/traceapps-release.keystore). Without it, release builds fall back to the debug
// key so `flutter run --release` still works; such a build cannot update one
// signed with the release key.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val hasReleaseKey = keyProperties.getProperty("storeFile") != null

android {
    namespace = "app.periscope.periscope"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.periscope.remote"
        // Android 8.0. Remote audio plays through AAudio, which the NDK only
        // provides from API 26; the Rust library will not link below it.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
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
    // FileProvider, which the in-app updater uses to hand its APK to the
    // system installer.
    implementation("androidx.core:core:1.13.1")
    // The app lock's fingerprint prompt (local_auth) needs an AppCompat
    // theme, or it crashes on Android 8.
    implementation("androidx.appcompat:appcompat:1.7.1")
    // FingerMouseTest (./gradlew :app:testDebugUnitTest).
    testImplementation("junit:junit:4.13.2")
    // DrawBoardTest reads design/draw-cases.json; Android's own org.json is
    // a stub off the device.
    testImplementation("org.json:json:20240303")
}
