import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        load(keystorePropertiesFile.inputStream())
    }
}

// Release signing is never inferred and never falls back to debug credentials.
// Both packaging formats (APK and App Bundle) must fail loudly when the
// credential set is missing or incomplete.
val requiredSigningKeys = listOf(
    "storeFile",
    "storePassword",
    "keyAlias",
    "keyPassword",
)

fun missingSigningKeys(): List<String> = requiredSigningKeys.filter {
    keystoreProperties.getProperty(it).isNullOrBlank()
}

// True only when the file exists and every required property is populated.
// Configuration must stay usable for debug builds when the credential set is
// absent or partial; the release tasks themselves enforce the hard failure.
val releaseSigningConfigured: Boolean =
    keystorePropertiesFile.exists() && missingSigningKeys().isEmpty()

android {
    namespace = "com.voidconnect.void_connect"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        if (releaseSigningConfigured) {
            create("release") {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    defaultConfig {
        applicationId = "com.voidconnect.void_connect"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // No silent fallback to debug signing credentials. When the
            // credential set is incomplete this stays unset, and the release
            // tasks below abort with an explicit message.
            if (releaseSigningConfigured) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }
}

fun requireReleaseSigning(taskName: String) {
    if (!keystorePropertiesFile.exists()) {
        throw GradleException(
            "Release signing configuration is missing: android/key.properties. " +
                "Task '$taskName' cannot produce a release artifact. " +
                "Gate 1 intentionally ships no release credentials."
        )
    }
    val missing = missingSigningKeys()
    if (missing.isNotEmpty()) {
        throw GradleException(
            "android/key.properties is incomplete for task '$taskName'. " +
                "Missing required properties: ${missing.joinToString(", ")}. " +
                "No debug or fallback signing key is used."
        )
    }
    val storePath = keystoreProperties.getProperty("storeFile")
    val store = rootProject.file(storePath)
    if (!store.exists()) {
        throw GradleException(
            "android/key.properties points at a keystore that does not exist: " +
                "$storePath (resolved to ${store.absolutePath})."
        )
    }
}

// Both release packaging formats are guarded. `assembleRelease` produces the
// APK; `bundleRelease` produces the App Bundle. Guarding only the APK would let
// an unsigned AAB ship silently.
//
// The check runs when the task graph is ready, i.e. after configuration but
// before any task executes. A `doFirst` on the packaging task would be too late
// to fail fast: Gradle would compile everything first and only then abort.
gradle.taskGraph.whenReady {
    val releaseTasks = allTasks.map { it.name }.filter {
        it == "assembleRelease" || it == "bundleRelease"
    }
    if (releaseTasks.isNotEmpty()) {
        requireReleaseSigning(releaseTasks.sorted().joinToString(", "))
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
