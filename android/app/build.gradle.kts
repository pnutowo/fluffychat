import java.io.File
import java.io.FileInputStream
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4") // For flutter_local_notifications // Workaround for: https://github.com/MaikuB/flutter_local_notifications/issues/2286
    implementation("androidx.core:core-ktx:1.17.0") // For Android Auto
}


// Workaround for https://pub.dev/packages/unifiedpush#the-build-fails-because-of-duplicate-classes
configurations.all {
    // Use the latest version published: https://central.sonatype.com/artifact/com.google.crypto.tink/tink-android
    val tink = "com.google.crypto.tink:tink-android:1.23.0"
    // You can also use the library declaration catalog
    // val tink = libs.google.tink
    resolutionStrategy {
        force(tink)
        dependencySubstitution {
            substitute(module("com.google.crypto.tink:tink")).using(module(tink))
        }
    }
}


android {
    namespace = "chat.fluffy.fluffychat.nutuwu"
    // Workaround for https://github.com/juliansteenbakker/flutter_secure_storage/issues/1224
    compileSdk = 37 //flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    signingConfigs {
       create("release") {
            keyAlias = "dummyAlias"
            keyPassword = "dummyPassword"
            storeFile = file("dummy.keystore")
            storePassword = "dummyStorePassword"
        }
    }

    val keystoreProperties = Properties()
    val keystorePropertiesFile = rootProject.file("key.properties")
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
        signingConfigs.getByName("release").apply {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String
        }
    }

    val arm64Only = project.findProperty("arm64Only")?.toString()?.toBoolean() == true
    val splitAllAbis = project.findProperty("splitAllAbis")?.toString()?.toBoolean() == true

    defaultConfig {
        applicationId = "chat.fluffy.fluffychat.nutuwu"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        // Keep a valid Dart SemVer while displaying the fork revision on Android (e.g. 2.11.5-r1.0).
        versionName = flutter.versionName.replace("-fork.", "-r")
        if (!splitAllAbis && !project.hasProperty("split-per-abi")) {
            ndk { // Workaround for https://github.com/flutter/flutter/issues/162153#issuecomment-2612443642
                abiFilters += if (arm64Only) {
                    listOf("arm64-v8a")
                } else {
                    listOf("armeabi-v7a", "arm64-v8a", "x86_64", "x86")
                }
            }
        }
    }

    if (arm64Only) {
        packaging {
            jniLibs {
                excludes += listOf("lib/armeabi-v7a/**", "lib/x86_64/**", "lib/x86/**")
            }
        }
    }

    if (splitAllAbis) {
        splits {
            abi {
                isEnable = true
                reset()
                include("arm64-v8a", "armeabi-v7a", "x86_64")
                isUniversalApk = true
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
    }
}


flutter {
    source = "../.."
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
if (localPropertiesFile.exists()) {
    FileInputStream(localPropertiesFile).use { localProperties.load(it) }
}
val skipGradleApkBackup = project.findProperty("skipApkBackup")?.toString()?.toBoolean() == true
val apkBackupDirPath = if (skipGradleApkBackup) "" else localProperties.getProperty("apk.backup.dir")?.trim().orEmpty()
if (apkBackupDirPath.isNotEmpty()) {
    val releaseVersionName = flutter.versionName.replace("-fork.", "-r")
    val releaseApkFile = layout.buildDirectory.file("outputs/apk/release/app-release.apk")
    tasks.matching { it.name == "assembleRelease" }.configureEach {
        doLast {
            val sourceApk = releaseApkFile.get().asFile
            val backupDir = File(apkBackupDirPath)
            if (!sourceApk.exists()) {
                logger.lifecycle("APK backup skipped: ${sourceApk.absolutePath} not found.")
                return@doLast
            }
            if (!backupDir.exists() && !backupDir.mkdirs()) {
                logger.warn("APK backup skipped: cannot access ${backupDir.absolutePath}.")
                return@doLast
            }
            val dateStamp = LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE)
            val targetApk = File(
                backupDir,
                "app-release-$releaseVersionName-$dateStamp.apk",
            )
            sourceApk.copyTo(targetApk, overwrite = true)
            logger.lifecycle("Backed up release APK to ${targetApk.absolutePath}")
        }
    }
}
