group = "com.herald.herald_flutter"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

// The app's android/build.gradle.kts needs the JitPack repository too (see README).
repositories {
    google()
    mavenCentral()
    maven { url = uri("https://jitpack.io") }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "com.herald.herald_flutter"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
        getByName("test") {
            java.srcDirs("src/test/kotlin")
        }
    }

    defaultConfig {
        minSdk = 26
    }

    // AnchorProxies.params builds a LayoutParams in a plain JVM test.
    testOptions { unitTests.isReturnDefaultValues = true }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

val heraldAndroid = "0.8.2"

// api: the app's own Kotlin can call the native SDK (configure in Application.onCreate, features not wrapped).
dependencies {
    api("com.github.Runherald.herald-android:herald-core:$heraldAndroid")
    api("com.github.Runherald.herald-android:herald-ui:$heraldAndroid")
    api("com.github.Runherald.herald-android:herald-fcm:$heraldAndroid")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
    testImplementation("junit:junit:4.13.2")
}
