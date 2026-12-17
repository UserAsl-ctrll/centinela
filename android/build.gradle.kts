allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// El lint "vital" de las compilaciones release se cuelga analizando el código
// generado de algunos plugins (webview_flutter_android: NoSuchMethodError en
// JavaDocParser, un fallo del propio lint). No aporta nada a una compilación
// de la app y la rompe: se desactiva. El análisis de Dart (flutter analyze)
// sigue en la CI.
subprojects {
    tasks.configureEach {
        if (name.startsWith("lintVital")) enabled = false
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
