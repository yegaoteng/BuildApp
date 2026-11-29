plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    // 必须与 MainActivity.kt 的 package 和 FileProvider authority 前缀一致
    namespace = "com.xinfan.store"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // applicationId 决定 packageName，FileProvider authority 在其后加 .fileprovider
        applicationId = "com.xinfan.store"
        // flutter_inappwebview 6.x 要求 minSdk >= 21；若插件报更高要求改为 23
        minSdk = 21
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // 首次运行先用 debug 签名，正式发布请配置自己的 release signingConfig
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // AndroidManifest.xml 中的 androidx.core.content.FileProvider 需要
    implementation("androidx.core:core-ktx:1.13.1")
}
