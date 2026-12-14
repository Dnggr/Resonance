plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.resonance.resonance"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Core library desugaring for newer Java APIs on old Android versions
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        // FIX 2: Must match compileOptions above — both must be 17
        // Mismatch between Java (1.8) and Kotlin (17) caused the build failure
        jvmTarget = "17"
    }

    defaultConfig {
        applicationId = "com.resonance.resonance"
        // FIX 3: minSdk 21 required for desugaring + audio_service
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Desugar library for the setting above
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
