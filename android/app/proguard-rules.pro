# TERMINUX R8 rules
# AIDL interfaces (Power Mode, Phase 5) are called across processes by name.
-keep class com.terminux.app.shell.** { *; }
# Shizuku (Phase 5)
-keep class rikka.shizuku.** { *; }
-dontwarn rikka.shizuku.**
# Shizuku instantiates the user service by class name.
-keep class com.terminux.app.shizuku.ShellService { *; }
-keep interface com.terminux.app.shell.IShellService { *; }
