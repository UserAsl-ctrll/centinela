plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.centinela.centinela"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Identidad de la app en Android. Cambió en la 0.20.1 (antes com.centinela.centinela)
        // para instalarse al lado de las versiones viejas, firmadas con claves que ya no
        // existen. El código sigue en el espacio de nombres com.centinela.centinela.
        applicationId = "com.centinela.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // La IA local (LiteRT-LM) necesita Android 11 o más.
        minSdk = maxOf(flutter.minSdkVersion, 30)
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Clave de firma fija: con ella cada versión se instala encima de la anterior
    // sin perder datos. La CI la escribe desde el secreto CENTINELA_KEYSTORE
    // (android/app/centinela.p12, nunca se sube al repositorio). Sin ella (en un
    // ordenador sin la clave) se firma con la de pruebas, como antes.
    val fixedKey = file("centinela.p12")
    signingConfigs {
        if (fixedKey.exists()) {
            create("fixed") {
                storeFile = fixedKey
                storeType = "PKCS12"
                storePassword = System.getenv("CENTINELA_KEY_PASSWORD") ?: "centinela-firma"
                keyAlias = "centinela"
                keyPassword = System.getenv("CENTINELA_KEY_PASSWORD") ?: "centinela-firma"
            }
        }
    }

    buildTypes {
        release {
            // Sin R8: quitaba los constructores que Google ML Kit busca por su
            // nombre y el traductor no llegaba a registrarse (hasta la v0.62 el
            // APK no traducía nada). El APK casi no crece: pesan las librerías nativas.
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.findByName("fixed") ?: signingConfigs.getByName("debug")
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
    // Reconocer plantas en el móvil (Apache-2.0).
    implementation("com.google.ai.edge.litert:litert:1.4.0")
    // Leer etiquetas sin conexión: el modelo va dentro de la app.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // Pruebas en la JVM de la lógica del botón de emergencia (src/test).
    testImplementation("junit:junit:4.13.2")
}
