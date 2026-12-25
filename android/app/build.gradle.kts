import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Firebase, but only when the config file is present.
//
// The google-services plugin turns android/app/google-services.json into
// resources at build time; without the file it fails the build outright. The
// file is not in the repository yet (it comes from the Firebase console), so
// applying it unconditionally would break every build until it lands. This way
// a clone builds exactly as it does today - push off, in-app notifications
// working - and the moment the file is added the plugin runs and Firebase is
// configured, with no other change.
//
// `apply(false)` in android/settings.gradle.kts is what puts it on the classpath.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

android {
    namespace = "com.tawsellni.tawsellni"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications relies on java.time, which needs core library
        // desugaring on the Android versions this app supports.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.tawsellni.tawsellni"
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

        // Google Maps key is supplied at build time, never committed:
        //   flutter build apk --dart-define=GOOGLE_MAPS_API_KEY=... -PGOOGLE_MAPS_API_KEY=...
        manifestPlaceholders["googleMapsApiKey"] =
            (project.findProperty("GOOGLE_MAPS_API_KEY") as String?) ?: ""
    }

    // The release build signs with the project's own keystore, and says so loudly
    // when it cannot.
    //
    // Until 2026-12-25 this file signed release with `signingConfigs.getByName("debug")`,
    // which means every CI build got a brand-new debug key: the app's certificate
    // changed on every publish, so a build could not be updated in place, and the
    // Firebase API key could not be restricted to the app because there was no
    // stable SHA-1 to restrict it to.
    //
    // `android/key.properties` is git-ignored and is written by CI from repository
    // secrets (see .github/workflows/build-apk.yml). A machine without it still
    // builds — a contributor running `flutter run --release` must not need the
    // app's signing key — but the build prints that the APK is not shippable, and
    // CI refuses to publish one.
    val keystorePropertiesFile = rootProject.file("key.properties")
    val hasReleaseKeystore = keystorePropertiesFile.exists()
    val keystoreProperties = Properties()
    if (hasReleaseKeystore) {
        FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                println("WARNING: android/key.properties is missing, so this release build is signed with the throwaway debug key. It cannot be updated in place and must not be published.")
                signingConfigs.getByName("debug")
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
}
