// 参考配置（Flutter 3.35+ / AGP 9 / KGP 2.2 写法）。
//
// ⚠️ 更推荐的做法：flutter create 生成骨架后，不要整文件覆盖本文件，而是执行
//     python3 .github/scripts/patch_app_gradle.py .
//   让脚本在【模板原版】上只改 namespace / applicationId / 签名 / core-ktx。
//   因为 AGP 9 + KGP 2.2 把 kotlinOptions、jvmTarget:String、旧的
//   BaseAppModuleExtension 重载标记为 deprecated，Gradle Kotlin DSL 脚本编译
//   会直接判为 error（这正是 CI 里 assembleRelease 报 3 errors 的原因）。
plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    // 必须与 MainActivity.kt 的 package、FileProvider authority 前缀一致
    namespace = "com.xinfan.store"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.xinfan.store"
        // flutter_inappwebview 6.x 要求 >= 21；模板默认值通常更高，直接沿用
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // 便于直装；正式发布请换成自己的 release signingConfig
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// KGP 2.2+：kotlinOptions / jvmTarget:String 已弃用，改用 compilerOptions DSL
kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // AndroidManifest.xml 中的 androidx.core.content.FileProvider 需要
    implementation("androidx.core:core-ktx:1.13.1")
}
