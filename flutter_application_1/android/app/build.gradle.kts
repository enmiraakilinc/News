import java.util.Properties
import java.util.Base64
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    // Firebase
    id("com.google.gms.google-services")
}

// Kalici imza anahtari. android/key.properties dosyasindan okunur.
// Bu anahtar DEGISMEDIGI surece guncellemeler mevcut uygulamanin uzerine
// kurulur ve kullanicinin verileri (resimler, notlar, PIN) silinmez.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.melek.stargaleri"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = "1.8"
    }

    buildFeatures { buildConfig = true }
    defaultConfig {
        // Oracle tek doğru kaynaktır: yalnızca açıkça NEURAL_POSTGRES_PRIMARY=false verilirse Firebase'e dönülür.
        val postgresPrimary = (project.findProperty("dart-defines") as String?)?.split(',')?.none {
            runCatching { String(Base64.getDecoder().decode(it)) == "NEURAL_POSTGRES_PRIMARY=false" }.getOrDefault(false)
        } ?: true
        buildConfigField("boolean", "POSTGRES_PRIMARY", postgresPrimary.toString())
        val publicUrl = (project.findProperty("dart-defines") as String?)?.split(',')?.firstNotNullOfOrNull { item ->
            val decoded = runCatching { String(Base64.getDecoder().decode(item)) }.getOrNull()
            decoded?.takeIf { it.startsWith("NEURAL_PUBLIC_URL=") }?.substring("NEURAL_PUBLIC_URL=".length)
        } ?: System.getenv("NEURAL_PUBLIC_URL") ?: "https://158.180.38.94"
        buildConfigField("String", "PUBLIC_URL", "\"${publicUrl.replace("\"", "")}\"")
        applicationId = "com.melek.stargaleri"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        // pubspec.yaml'daki "version:" alanindan okunur. Sabit deger yazilirsa
        // her derleme ayni surum numarasini alir ve yuklu uygulama guncellenemez.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        // Match third-party JNI libraries to Flutter's requested targets too.
        // Otherwise an ARM64-only build may still contain other WebRTC ABIs.
        val requestedTargets = (project.findProperty("target-platform") as String?)
            ?: "android-arm,android-arm64,android-x64"
        val requestedAbis = requestedTargets.split(',').mapNotNull {
            when (it.trim()) {
                "android-arm" -> "armeabi-v7a"
                "android-arm64" -> "arm64-v8a"
                "android-x64" -> "x86_64"
                else -> null
            }
        }
        ndk {
            abiFilters.clear()
            abiFilters.addAll(requestedAbis)
        }
    }

    // Yerel kütüphaneler sıkıştırılarak paketlenir. Sıkıştırılmazsa WhatsApp
    // APK'yı boş belge sayıp göndermiyor; kurulum da yarım kalıyor.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?

            // Tum imza semalari acik: bazi cihazlarin kurulum ekrani
            // eksik semali APK'yi "paket gecersiz" diye reddediyor.
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation(platform("com.google.firebase:firebase-bom:34.15.0"))
    implementation("com.google.firebase:firebase-auth")
    implementation("com.google.firebase:firebase-messaging")
    implementation("com.google.firebase:firebase-firestore")
    implementation("androidx.media3:media3-transformer:1.8.0")
    implementation("com.google.mlkit:segmentation-selfie:16.0.0-beta6")
    // flutter_webrtc declares WebRTC as implementation; expose its public
    // frame-buffer types to the app's optional outgoing-frame processor.
    implementation("io.github.webrtc-sdk:android:137.7151.04")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("androidx.multidex:multidex:2.0.1")
}
