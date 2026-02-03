/*
  android/build.gradle.kts (project-level)
  Minimal valid root Kotlin DSL file — repository declarations are handled in settings.gradle.kts
*/

plugins {
    // Keep google-services declared for modules (no version here)
    id("com.google.gms.google-services") apply false
}

// Custom buildDir relocation (optional)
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
