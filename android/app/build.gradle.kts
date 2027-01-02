import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// V3.1: releases are signed with the team's own key. The key and its passwords
// are never in this project: they are in the folder elysium-signing of the user
// who builds the releases (or in the folder that ELYSIUM_SIGNING names). Whoever
// loses them can't update the installed apps any more, so keep a backup.
val signingFolder = file(
    providers.environmentVariable("ELYSIUM_SIGNING").orNull
        ?: "${System.getProperty("user.home")}/elysium-signing"
)
val signingFile = signingFolder.resolve("key.properties")
val signing = Properties().apply {
    if (signingFile.exists()) signingFile.inputStream().use { load(it) }
}

android {
    namespace = "com.elysium1937.scouting"
    // flutter_local_notifications needs 37 (only for building; targetSdk stays).
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Needed by flutter_local_notifications.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // Never change this: phones would see another app.
        applicationId = "com.elysium1937.scouting"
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
        manifestPlaceholders["appLabel"] = "Elysium 1937 Scouting App"
        manifestPlaceholders["loginScheme"] = "elysium1937"

        // A test build with an id and a name of its own: Android installs it
        // next to the released app instead of over it.
        //   ELYSIUM_TEST_APP="V2.3" flutter build apk --release
        // (The name is in capitals because Flutter on Windows makes it so.)
        providers.environmentVariable("ELYSIUM_TEST_APP").orNull?.let { name ->
            applicationIdSuffix = ".test"
            manifestPlaceholders["appLabel"] = "Elysium $name TEST"
            // The Google sign-in of the released app stays its own.
            manifestPlaceholders["loginScheme"] = "elysium1937test"
        }
    }

    // Android lint's release check crashes on a plugin's Java code with the
    // JDK 17 this project builds with (it calls a Java 21 method), which
    // stops the APK build. The check only looks for lint errors; the app is
    // built and tested the same without it.
    lint {
        checkReleaseBuilds = false
    }

    signingConfigs {
        if (signingFile.exists()) {
            create("release") {
                storeFile = signingFolder.resolve(signing.getProperty("storeFile"))
                storePassword = signing.getProperty("storePassword")
                keyAlias = signing.getProperty("keyAlias")
                keyPassword = signing.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

// Without the key a release would come out unsigned and fail on the phone.
tasks.matching { it.name == "packageRelease" }.configureEach {
    doFirst {
        if (!signingFile.exists()) {
            throw GradleException("The signing key was not found: $signingFile")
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
