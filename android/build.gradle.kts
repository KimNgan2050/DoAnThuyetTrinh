import java.io.File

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
    val hasNonAscii = newBuildDir.asFile.absolutePath.any { it.code > 127 }
    val newSubprojectBuildDir: Directory = if (hasNonAscii && project.name != "app") {
        val asciiDir = File(System.getProperty("java.io.tmpdir"), "datt_flutter_build/${project.name}")
        rootProject.layout.buildDirectory.dir(asciiDir.absolutePath).get()
    } else {
        newBuildDir.dir(project.name)
    }
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    afterEvaluate {
        plugins.withId("com.android.library") {
            extensions.configure<com.android.build.gradle.LibraryExtension> {
                compileSdk = 36
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
