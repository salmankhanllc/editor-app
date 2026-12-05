allprojects {
    repositories {
        google()
        mavenCentral()
        // JitPack (PlayCut download fix #2): NewPipeExtractor —
        // the engine the "editor/clipper" channel runs — is
        // published ONLY here, as a build of its GitHub repo
        // (see the dependency in app/build.gradle.kts).
        maven { url = uri("https://jitpack.io") }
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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
