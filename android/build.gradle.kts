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
    project.afterEvaluate {
        val androidExtension = project.extensions.findByType(com.android.build.gradle.LibraryExtension::class.java)
        if (androidExtension != null) {
            val currentNamespace = androidExtension.namespace
            if (currentNamespace.isNullOrEmpty()) {
                androidExtension.namespace = project.group.toString()
            }
            androidExtension.compileSdk = 36
            androidExtension.lint {
                checkDependencies = false
                abortOnError = false
                checkReleaseBuilds = false
            }
        }

        project.plugins.withId("com.android.library") {
            project.tasks.withType(JavaCompile::class.java).configureEach {
                doFirst {
                    options.compilerArgs.add("-Xlint:-deprecation")
                }
            }
        }
    }

    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    project.evaluationDependsOn(":app")
}

// AGP 9 下给第三方插件补 com.android.library，但不能误伤 :app
subprojects {
    if (name != "app") {
        pluginManager.withPlugin("org.jetbrains.kotlin.android") {
            if (!pluginManager.hasPlugin("com.android.application") &&
                !pluginManager.hasPlugin("com.android.library")) {
                pluginManager.apply("com.android.library")
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}