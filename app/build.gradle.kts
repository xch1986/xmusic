plugins {
    id("com.android.application")
}

android {
    namespace = "com.xch1986.lunatv_shell"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.xch1986.lunatv_shell"
        minSdk = 21
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
