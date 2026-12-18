# 百度地图 SDK 的类通过 JNI 按字符串反射查找（如
# com.baidu.platform.comjni.tools.ParcelItem），R8 会误判为未使用而移除，
# 导致 Application 启动即 ClassNotFoundException。整包保留百度命名空间。
-keep class com.baidu.** { *; }
-keep interface com.baidu.** { *; }
-keepattributes *Annotation*
-keepclasseswithmembernames class * {
    native <methods>;
}

# 个推 SDK 的服务与 JNI/反射类不能被 R8 裁剪，否则 CID 注册失败或推送进程无法启动。
-keep class com.igexin.** { *; }
-keep class com.getui.** { *; }
-dontwarn com.igexin.**
-dontwarn com.getui.**
