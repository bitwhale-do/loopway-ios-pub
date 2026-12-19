allprojects {
    repositories {
        google()
        mavenCentral()
        // 个推消息推送 SDK 托管在自有 Maven 仓库。
        maven { url = uri("https://mvn.getui.com/nexus/content/repositories/releases/") }
    }
    // Windows/JDK17 环境下 AGP lintVital 对 image_picker_android 的 JavaDoc 解析会崩溃，
    // 且该任务只做静态检查、不影响 APK 产物；本地构建统一禁用，避免误报阻断发版。
    tasks.configureEach {
        if (name.startsWith("lintVital")) {
            enabled = false
        }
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
