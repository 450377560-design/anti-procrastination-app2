plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.wenxue.antiprocrastinationapp2"
    ndkVersion = "28.2.13676358"
    compileSdk {
        version = release(36) { minorApiLevel = 1 }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Opt-in parallel installation for testers with a differently signed APK.
    val parallelInstall = System.getenv("ANTIPRO_PARALLEL") == "true"

    defaultConfig {
        applicationId = "com.wenxue.antiprocrastinationapp2"
        if (parallelInstall) applicationIdSuffix = ".preview"
        manifestPlaceholders["appLabel"] = if (parallelInstall) "计划与专注·体验" else "计划与专注"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Optional local trial APK, never implicitly sign a production release.
    if (System.getenv("ANTIPRO_PREVIEW") == "true") {
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("debug")
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.16.0")
}

flutter {
    source = "../.."
}
