plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}
repositories { google(); mavenCentral() }
android {
    namespace = "org.lightningdevkit.ldknode"
    compileSdk = 36
    defaultConfig { minSdk = 26 }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    implementation("net.java.dev.jna:jna:5.17.0@aar")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.6.4")
    implementation("androidx.appcompat:appcompat:1.4.0")
    api("org.slf4j:slf4j-api:1.7.30")
}
