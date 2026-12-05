// app/build.gradle.kts — the Android app module's build script.
//
// Signing rule (why the key.properties block below exists): every
// release build MUST be signed with the SAME key, or Android refuses
// to install a new version over the old one — which would break the
// in-app Updates feature. CI creates key.properties + the keystore at
// build time (never committed — see the project .gitignore). When
// key.properties is absent (a developer's local build), the release
// build falls back to the debug key so it still runs.

import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release signing secrets, loaded only when CI (or a developer)
// has placed key.properties next to the android/ folder. The file
// holds four values: storeFile, storePassword, keyAlias, keyPassword.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.sal.editor"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Core library desugaring (PlayCut download fix #2):
        // NewPipeExtractor is a Java 17 library and calls Java
        // APIs newer than this app's minSdk (24) guarantees, so
        // the desugar library backports them into the APK —
        // without it the extractor could crash on older phones
        // with a missing-method error the first time PlayCut
        // fetches a video.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.sal.editor"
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

    signingConfigs {
        // The one fixed release key: every shipped build signs with
        // this, so updates install cleanly over older versions. The
        // values come from key.properties (loaded above); when that
        // file is missing they stay null and this config is unused.
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            // Fixed release key when key.properties exists (CI builds);
            // debug key as the local-build fallback, so `flutter run
            // --release` still works with no key.properties present.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            // R8 rule files for the release build: AGP's optimized
            // defaults first, then this app's own proguard-rules.pro —
            // the file that silences Rhino's desktop-only java.beans
            // references (pulled in by NewPipeExtractor) so R8 does
            // not abort the release build. Without this wiring R8
            // never reads that file.
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    lint {
        // Release lint is switched off because Lint itself crashes
        // analysing the camera plugin (a NoSuchMethodError inside
        // Lint's own JavaDoc parser — a Lint bug, not app code):
        // with release checks on, :camera_android_camerax:
        // lintVitalAnalyzeRelease kills the whole release build
        // before the APK is packaged. Debug lint still runs.
        checkReleaseBuilds = false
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
    // PlayCut's extraction engine (download fix #2 — see
    // ClipperExtractor.kt): NewPipeExtractor v0.27.0, the
    // exact version proven on 2026-12-02 to pull a full
    // 1080p stream of the video the old engine died on.
    // JitPack serves it (and its nanojson) from the team's
    // GitHub; its other needs (jsoup, protobuf-javalite,
    // Rhino, jsr305) ride along as its own dependencies.
    implementation("com.github.teamnewpipe:NewPipeExtractor:v0.27.0")
    // The extractor's HTTP hands: the OkHttp client
    // ClipperExtractor's Downloader runs on (its okio and
    // kotlin-stdlib needs ride along as its dependencies).
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    // Person Cutout's eyes (wave 73 — see
    // PersonSegmenter.kt): ML Kit's selfie segmentation,
    // the standalone artifact, whose model is BUNDLED in
    // the app — the reading happens entirely on the phone,
    // with no download, account or key. 16.0.0-beta6 is
    // the latest published version (verified against
    // Google's Maven repo, 2026-12-02).
    implementation("com.google.mlkit:segmentation-selfie:16.0.0-beta6")
    // Direct Clips' eyes (wave 80 — see FaceFinder.kt):
    // ML Kit's face detection, the standalone artifact,
    // whose model is BUNDLED in the app — the reading
    // happens entirely on the phone, with no download,
    // account or key. 16.1.7 is the latest published
    // version of the bundled-model artifact.
    implementation("com.google.mlkit:face-detection:16.1.7")
    // The desugar backport the compileOptions block above
    // switches on (see its note).
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
