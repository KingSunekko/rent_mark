import java.net.URI
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releasePropertiesFile = rootProject.file("key.properties")
val releaseProperties = Properties().apply {
    if (releasePropertiesFile.isFile) {
        releasePropertiesFile.inputStream().use { load(it) }
    }
}

// Keep secrets in ignored android/key.properties. Relative keystore paths are
// resolved from android/, as shown in key.properties.example.
val releaseStoreFile = releaseProperties.getProperty("storeFile")
    ?.takeIf { it.isNotBlank() }
    ?.let { rootProject.file(it) }

val validateReleaseConfiguration by tasks.registering {
    group = "verification"
    description = "Checks release signing and the HTTPS API endpoint before packaging."
    doLast {
        val requiredKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
        val missingKeys = requiredKeys.filter { releaseProperties.getProperty(it).isNullOrBlank() }
        check(missingKeys.isEmpty() && releaseStoreFile?.isFile == true) {
            "Release signing is not configured. Copy android/key.properties.example to " +
                "android/key.properties and set your release keystore and credentials. " +
                "Release builds never use the debug key."
        }

        val defines = (project.findProperty("dart-defines") as? String).orEmpty()
            .split(',').filter { it.isNotBlank() }
            .map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }
        val endpoint = defines.lastOrNull { it.startsWith("API_BASE_URL=") }
            ?.substringAfter('=')?.trim().orEmpty()
        val uri = runCatching { URI(endpoint) }.getOrNull()
        val host = uri?.host.orEmpty().lowercase()
        check(
            uri?.scheme == "https" && host.isNotBlank() &&
                uri.userInfo == null && uri.rawQuery == null && uri.rawFragment == null &&
                host != "localhost" && host != "127.0.0.1" && host != "[::1]" &&
                !host.contains("your_") && !host.endsWith(".example") &&
                !host.endsWith(".invalid")
        ) {
            "Set a real HTTPS backend with --dart-define=API_BASE_URL=https://your-api-host. " +
                "A release APK needs a reachable backend; local HTTP is for debug builds."
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(validateReleaseConfiguration)
}

android {
    namespace = "dev.rentmark.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.rentmark.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(23, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            storeFile = releaseStoreFile
            storePassword = releaseProperties.getProperty("storePassword")
            keyAlias = releaseProperties.getProperty("keyAlias")
            keyPassword = releaseProperties.getProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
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
