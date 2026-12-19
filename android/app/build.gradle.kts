// 历史分架构包曾自动带 ABI 后缀版本号（x86_64=4001 / arm64=2001 / armeabi-v7a=3001）。
// 统一单包必须始终高于这些版本，否则用户在雷电或真机上会被系统判定为降级安装
// （INSTALL_FAILED_VERSION_DOWNGRADE）。pubspec 当前已升至 10001，这里再加一道下限保险。
val MIN_UNIVERSAL_VERSION_CODE = 10000

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 百度地图 Flutter 插件 4.0.3 声明了 android.arch.lifecycle:extensions:1.1.1，
// 其 ProcessLifecycleOwnerInitializer 会在 Application 启动阶段查找
// android.support.v4.app.FragmentManager$FragmentLifecycleCallbacks。
// 经字节码扫描确认百度 SDK 自身完全不引用 lifecycle/support，精确排除该无用依赖；
// 不能只靠全局排除 com.android.support，否则启动即 NoClassDefFoundError 闪退。
configurations.all {
    exclude(group = "android.arch.lifecycle", module = "extensions")
    exclude(group = "com.android.support")
}

android {
    namespace = "net.loopway.loopway_app"
    // flutter_baidu_mapapi_map 4.0.3 的生命周期依赖要求 compileSdk >= 36。
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "net.loopway.loopway_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        // targetSdk 36 对红米 K20 Pro 等 Android 9~11 老机型兼容性差，
        // 降到 34 覆盖绝大多数在役设备；新机型特性不依赖 35/36。
        targetSdk = 34
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = maxOf(flutter.versionCode, MIN_UNIVERSAL_VERSION_CODE)
        versionName = flutter.versionName

        // 统一单包：只保留真机主流架构 + x86_64 模拟器，避免多包分发。
        ndk {
            abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64")
        }

        // 百度地图 AK 注入 AndroidManifest 的 com.baidu.lbsapi.API_KEY。
        manifestPlaceholders["loopwayBaiduAk"] =
            providers.gradleProperty("loopwayBaiduAk").getOrElse("")

        // 个推 SDK 3.1.2.0+ 只要求 GETUI_APPID 占位符；AppKey/AppSecret 不再写入 Manifest。
        manifestPlaceholders["GETUI_APPID"] =
            providers.gradleProperty("getuiAppId").getOrElse("")
    }

    signingConfigs {
        create("release") {
            storeFile = file(providers.gradleProperty("loopwayStoreFile").getOrElse("app/loopway-release.jks"))
            storePassword = providers.gradleProperty("loopwayStorePassword").getOrElse("")
            keyAlias = providers.gradleProperty("loopwayKeyAlias").getOrElse("loopway")
            keyPassword = providers.gradleProperty("loopwayKeyPassword").getOrElse("")
            // 同时产出 v1(JAR)+v2+v3 签名。老机型（如红米 K20 Pro / MIUI）
            // 的 PackageInstaller 仍依赖 META-INF 的 v1 签名识别与校验，
            // 只有 v2 签名的包会被判为「未签名」而拒绝安装（表现为无安装图标）。
            isV1SigningEnabled = true
            isV2SigningEnabled = true
        }
    }

    buildTypes {
        debug {
            // 分发给真机的 debug 包也用正式签名 + v1/v2，避免只 v2 签名导致老机型装不上。
            signingConfig = signingConfigs.getByName("release")
        }
        release {
            signingConfig = signingConfigs.getByName("release")
            // 百度 SDK 的 JNI 类按字符串反射加载，必须走 R8 keep 规则，
            // 否则 ParcelItem 等类被裁掉，启动即闪退。
            isMinifyEnabled = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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

dependencies {
    // 个推消息推送 SDK（版本与控制台显示一致：Android V3.3.17.0）。
    implementation("com.getui:gtsdk:3.3.17.0")
    implementation("com.getui:gtc:3.3.5.0")
}
