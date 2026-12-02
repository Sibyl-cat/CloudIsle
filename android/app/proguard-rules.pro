# 保留 Go 移动端绑定库 (gomobile / go.Seq / openlistlib)
-keep class go.** { *; }
-keep interface go.** { *; }
-keep class openlistlib.** { *; }
-keep interface openlistlib.** { *; }

# 保留 Native JNI 导出函数
-keepclasseswithmembernames class * {
    native <methods>;
}

# 保留 Flutter 原生交互通道、应用主类与 Shizuku AIDL/Parcelable 容器
-keep class io.flutter.** { *; }
-keep class com.cloudisle.drive.** { *; }
-keep class moe.shizuku.** { *; }
