import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// FCM 푸시(F5)의 Firebase 설정. 저장소에 올리지 않으므로(.gitignore) 있을 때만 쓴다.
// 없으면 앱은 푸시 없이 뜬다 (배포용 빌드는 시작하지 않는다, lib/main.dart).
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// 어느 코드로 만든 APK인지 설정 화면에서 알 수 있게, 버전 뒤에 커밋을 붙인다 (예: 0.1.0-3c39801).
// 커밋하지 않은 수정이 있으면 -dirty가 더 붙고, git을 쓸 수 없으면 버전만 남는다.
val commit = runCatching {
    providers.exec {
        commandLine("git", "describe", "--always", "--dirty", "--exclude=*", "--abbrev=7")
        isIgnoreExitValue = true
    }.standardOutput.asText.get().trim()
}.getOrDefault("")

// 배포용 서명. 저장소에 올리지 않으므로(.gitignore) 있을 때만 쓴다 (README "배포용 서명").
val signing = rootProject.file("key.properties").takeIf { it.exists() }?.let { file ->
    // 경로에 한글이 있어도 읽히게 UTF-8로 읽는다
    Properties().apply { file.reader(Charsets.UTF_8).use { load(it) } }
}

fun signingValue(name: String): String =
    signing?.getProperty(name)?.takeIf { it.isNotBlank() }
        ?: error("android/key.properties에 $name 값이 없습니다.")

android {
    namespace = "kr.anbulight.anbu_guardian"
    // flutter_local_notifications 23이 37 이상을 요구한다 (Flutter 기본값이 더 높으면 그것)
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications가 요구한다
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "kr.anbulight.anbu_guardian"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = listOf(flutter.versionName, commit).filter { it.isNotEmpty() }.joinToString("-")
    }

    signingConfigs {
        if (signing != null) {
            create("release") {
                storeFile = file(signingValue("storeFile"))
                storePassword = signingValue("storePassword")
                keyAlias = signingValue("keyAlias")
                keyPassword = signingValue("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // 배포용 키가 없으면 디버그 키로 서명한다. 그 APK는 스토어에 올릴 수 없다.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
