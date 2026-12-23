allprojects {
    // Match the Flutter template's plugin versions across plugin subprojects.
    buildscript.configurations.matching { it.name == "classpath" }.configureEach {
        resolutionStrategy.force(
            "com.android.tools.build:gradle:9.3.1",
            "org.jetbrains.kotlin:kotlin-gradle-plugin:2.4.20"
        )
    }
    buildscript.repositories {
        mavenCentral {
            content {
                includeGroupByRegex("org\\.jetbrains.*")
                includeGroupByRegex("org\\.apache.*")
            }
        }
    }
    repositories {
        mavenCentral()
        google()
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
