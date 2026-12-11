import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
} else {
    println("key.properties not found. Will use debug signing.")
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_11)
    }
}

android {
    namespace = "com.anerycoft.coursehelper"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    // 👇 直接在这里关掉所有 Lint 检查，防止插件的 Java 代码解析崩溃
    lint {
        checkReleaseBuilds = false
        abortOnError = false
        checkDependencies = false
    }

    // 兼容百度地图定位
    packaging {
        jniLibs {
            keepDebugSymbols += "*/arm64-v8a/liblocSDK8b.so"
            keepDebugSymbols += "*/armeabi-v7a/liblocSDK8b.so"
            pickFirsts += "**/liblocSDK8b.so"
        }
    }

    defaultConfig {
        applicationId = "com.anerycoft.coursehelper"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // 如果有 key.properties 文件，就用它；没有就不创建
    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // 直接使用默认的 debug 签名（自用够了）
            signingConfig = signingConfigs.getByName("debug")
            
            // 关闭混淆和资源压缩，防止 App 闪退
            isMinifyEnabled = false
            isShrinkResources = false
            
            // 删掉了这里的 lint 配置，因为它已经移到上面全局生效了
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("com.baidu.lbsyun:BaiduMapSDK_Map:8.2.0")
    implementation("com.baidu.lbsyun:BaiduMapSDK_Util:7.6.7")
}