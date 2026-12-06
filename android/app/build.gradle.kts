plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val storeSigning = listOf(
    "QRSCANNER_ANDROID_KEYSTORE_PATH",
    "QRSCANNER_ANDROID_STORE_PASSWORD",
    "QRSCANNER_ANDROID_KEY_PASSWORD",
    "QRSCANNER_ANDROID_KEY_ALIAS",
).associateWith { providers.environmentVariable(it).orNull }

android {
    namespace = "dev.scanner.qrscanner"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.scanner.qrscanner"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    testOptions {
        unitTests {
            // Inbox tests do not use resources or the billing manifest.
            isIncludeAndroidResources = false
            all {
                // Robolectric downloads its SDK outside Gradle's repository resolver.
                if (providers.environmentVariable("CI").orNull == "true") {
                    it.systemProperty("robolectric.dependency.repo.url", "https://maven-central.storage-download.googleapis.com/maven2/")
                    it.systemProperty("robolectric.dependency.repo.id", "GoogleMavenCentralMirror")
                }
                it.jvmArgs(
                    "--add-opens=java.base/java.lang=ALL-UNNAMED",
                    "--add-opens=java.base/java.util=ALL-UNNAMED",
                    "--add-opens=java.base/java.io=ALL-UNNAMED",
                    "--add-opens=java.base/java.net=ALL-UNNAMED",
                    "--add-opens=java.base/java.security=ALL-UNNAMED",
                    "--add-opens=java.base/java.text=ALL-UNNAMED",
                    "--add-opens=java.base/jdk.internal.access=ALL-UNNAMED",
                    "--add-opens=java.desktop/java.awt.font=ALL-UNNAMED",
                    "--add-opens=jdk.compiler/com.sun.tools.javac.api=ALL-UNNAMED",
                )
                it.testLogging {
                    events("passed", "skipped", "failed", "standardError")
                    exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
                    showCauses = true
                    showStackTraces = true
                }
            }
        }
    }

    signingConfigs {
        if (storeSigning.values.any { !it.isNullOrBlank() }) {
            require(storeSigning.values.all { !it.isNullOrBlank() }) {
                "Android release signing inputs are incomplete."
            }
            create("storeRelease") {
                storeFile = file(storeSigning.getValue("QRSCANNER_ANDROID_KEYSTORE_PATH")!!)
                storePassword = storeSigning.getValue("QRSCANNER_ANDROID_STORE_PASSWORD")
                keyPassword = storeSigning.getValue("QRSCANNER_ANDROID_KEY_PASSWORD")
                keyAlias = storeSigning.getValue("QRSCANNER_ANDROID_KEY_ALIAS")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.findByName("storeRelease")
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
    testImplementation("junit:junit:4.13.2")
    testImplementation("androidx.test:core:1.7.0")
    testImplementation("org.robolectric:robolectric:4.17")
}
