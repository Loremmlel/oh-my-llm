allprojects {
    // 通知插件在自己的 buildscript 中解析 AGP，也应使用项目配置的镜像。
    buildscript.repositories {
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/central") }
    }
    repositories {
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/central") }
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

// shortcut: wakelock_plus 1.8.2 的 JVM 测试缺少 Gradle 9 所需的 launcher，插件补齐后删除。
project(":wakelock_plus") {
    pluginManager.withPlugin("com.android.library") {
        dependencies.add("testRuntimeOnly", "org.junit.platform:junit-platform-launcher")
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
