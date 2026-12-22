pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    // 9.3.2 is the first AGP in this line whose lint does not crash during
    // lintVitalAnalyzeRelease on JDK 17 (issuetracker.google.com/issues/522845800).
    id("com.android.application") version "9.3.2" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
    // Firebase (FCM) config. Declared here so the plugin is on the build
    // classpath, and applied in app/build.gradle.kts only when the config file
    // is actually there, so a clone without it still builds.
    //
    // 4.6.0 is the newest release on Google's Maven (metadata last updated
    // 2026-11-11) and therefore the one most likely to know about AGP 9.3.2 and
    // Gradle 9.5 (android/gradle/wrapper). If the first build disagrees, the
    // failure is at plugin-apply time: "An exception occurred applying plugin
    // request [id: 'com.google.gms.google-services', version: '4.6.0']" followed
    // by a stack trace whose last lines name an AGP class
    // (NoSuchMethodError / NoClassDefFoundError: com/android/build/api/...).
    // That means this version is older than the AGP: bump the number here, one
    // line, and build again.
    id("com.google.gms.google-services") version "4.6.0" apply false
}

include(":app")
