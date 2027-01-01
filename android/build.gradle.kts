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

val minimalOrtAarProp = project.findProperty("minimalOrtAar") as String?
val minimalOrtAar = if (!minimalOrtAarProp.isNullOrBlank()) {
    file(minimalOrtAarProp)
} else {
    rootProject.file("../build/ort-minimal/onnxruntime-android-minimal.aar")
}
if (minimalOrtAar.isFile) {
    allprojects {
        repositories {
            flatDir {
                dirs(minimalOrtAar.parentFile)
                content {
                    includeGroup("local.ort")
                }
            }
        }
        configurations.configureEach {
            resolutionStrategy.eachDependency {
                if (requested.group == "com.microsoft.onnxruntime" && requested.name == "onnxruntime-android") {
                    useTarget("local.ort:${minimalOrtAar.nameWithoutExtension}:1.0.0")
                    artifactSelection { selectArtifact("aar", "aar", null) }
                }
            }
        }
    }
}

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
