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

    val stableInstall = System.getenv("ANTIPRO_STABLE") == "true"
    check(!stableInstall || !parallelInstall)
    if (stableInstall) {
        signingConfigs.create("privateRelease") {
            storeFile = file(requireNotNull(System.getenv("PLAN_SIGN_STORE")))
            storePassword = requireNotNull(System.getenv("PLAN_SIGN_PASSWORD"))
            keyAlias = "planrelease"
            keyPassword = storePassword
            storeType = "PKCS12"
        }
    }
    defaultConfig {
        applicationId = "com.wenxue.antiprocrastinationapp2"
        if (parallelInstall) applicationIdSuffix = ".preview"
        if (stableInstall) applicationIdSuffix = ".stable"
        manifestPlaceholders["appLabel"] = if(stableInstall) "计划与专注·长期版" else if (parallelInstall) "计划与专注·体验" else "计划与专注"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Optional local trial APK, never implicitly sign a production release.
    if (stableInstall) {
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("privateRelease")
    } else if (System.getenv("ANTIPRO_PREVIEW") == "true") {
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
