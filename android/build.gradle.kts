allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// Older Flutter plugins still pin compileSdk 31/33 while their AndroidX
// dependencies require newer APIs. Align compilation with the host app without
// changing minSdk/targetSdk or patching packages in the shared Pub cache.
subprojects {
    plugins.withId("com.android.library") {
        extensions.configure<com.android.build.api.variant.LibraryAndroidComponentsExtension>("androidComponents") {
            finalizeDsl { library ->
                val host = rootProject.project(":app").extensions
                    .getByType<com.android.build.api.dsl.ApplicationExtension>()
                val hostSdk = requireNotNull(host.compileSdk)
                library.compileSdk = maxOf(library.compileSdk ?: 0, hostSdk)
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
