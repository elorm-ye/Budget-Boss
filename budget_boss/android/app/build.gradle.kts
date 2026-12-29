plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.budgetboss.budget_boss"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.budgetboss.budget_boss"
        minSdk = 26
        targetSdk = 34
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    val releaseStore = System.getenv("BUDGET_BOSS_KEYSTORE")
    signingConfigs {
        if (!releaseStore.isNullOrBlank()) {
            create("stableRelease") {
                storeFile = file(releaseStore)
                storePassword = requireNotNull(System.getenv("BUDGET_BOSS_STORE_PASSWORD"))
                keyAlias = requireNotNull(System.getenv("BUDGET_BOSS_KEY_ALIAS"))
                keyPassword = requireNotNull(System.getenv("BUDGET_BOSS_KEY_PASSWORD"))
            }
        }
    }

    buildTypes {
        release {
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Debug-signed builds may be tested, but may never be published.
            signingConfig = when {
                !releaseStore.isNullOrBlank() -> signingConfigs.getByName("stableRelease")
                System.getenv("BUDGET_BOSS_TEST_APK") == "1" -> signingConfigs.getByName("debug")
                else -> null
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
