# TERMINUX

An Android task manager and performance monitor with a terminal look, plus a system-wide floating HUD.

* **Flutter**: the app UI (DASH · PERF · PROCS · HUD Studio · Settings).
* **Native Kotlin**: the samplers, the HUD (a single Canvas View in its own `:hud` process, run as a foreground service), and the optional Shizuku **Power Mode**.

TERMINUX never makes numbers up. If this device doesn't expose a value, the app shows `--` and a badge such as `[N/A]` or `[SHIZUKU]`. Settings → *Data transparency* lists every metric with the reason.

## What works in which mode

| Metric | Basic (no setup) | Power Mode (Shizuku) |
|---|---|---|
| RAM used / available / composition | ✅ | ✅ |
| CPU per-core clock speed | ✅ | ✅ |
| CPU usage % (total + per core) | `--` (Android 8+ blocks `/proc/stat`) | ✅ |
| CPU temperature | ✅ if the device exposes a CPU thermal zone | tried through the shell |
| Battery level / temp / current / voltage | ✅ | ✅ |
| Thermal status & headroom | ✅ (Android 10+/11+) | ✅ |
| Network speed | ✅ | ✅ |
| FPS (screen composition) | `--` | ✅ experimental |
| Process list | apps used today (Usage access) | every process, RSS, avg CPU |
| Per-app memory (PSS, heaps) | `--` | ✅ (`dumpsys meminfo`) |
| GPU | `--` (no public API) | `--` |

## Permissions

| Permission | Why |
|---|---|
| Display over other apps | the floating HUD (required for the HUD) |
| Usage access | the PROCS list in Basic mode |
| Notifications | the HUD's ongoing notification (Android requires one) |
| Battery unrestricted (recommended) | stops Android from killing the HUD |
| OEM autostart (Xiaomi, Oppo, Realme, Vivo, Huawei, …) | keeps the HUD alive and restarts it after reboot |

There's no `QUERY_ALL_PACKAGES` and no network permission. TERMINUX never kills or changes other apps; App info links to the system page.

## Power Mode (Shizuku)

1. Install [Shizuku](https://shizuku.rikka.app/download/) and start it, either with *Wireless debugging* (Android 11+, no PC needed) or with root.
2. In TERMINUX, tap the **BASIC MODE** chip (top-right) → **ALLOW**, and accept the Shizuku prompt.

TERMINUX then runs a small helper process (`:shell`) with shell rights. It only reads data: `/proc/stat`, thermal zones, `ps -A`, `dumpsys meminfo`, and the SurfaceFlinger frame counter. The helper is only bound while a screen or HUD metric needs it. After a reboot, Shizuku has to be started again (unless you use root).

## The HUD

* Turn it on in the **HUD** tab. It keeps running after you close TERMINUX, and it can only be turned off with that toggle.
* **Drag** it to move it, or **long-press** it for *Move · Collapse · Open TERMINUX*. You can also drag the block on the phone map in HUD Studio.
* **Lock (click-through)**: touches go straight to the app underneath. While it's on, the HUD can't be dragged.
* Opacity is capped at 80%, because Android 12+ only passes touches through overlays up to that opacity.
* Nothing samples while the screen is off.
* Measured on a Realme RMX3371 (release build): `:hud` ≈ 16.5 MB PSS, ≈ 0.8% CPU at 1 s.

## Build

Requirements: Flutter 3.44+, JDK 21 (Android Studio's bundled JBR works), Android SDK 36.

```powershell
flutter build apk --release --split-per-abi
```

The output is in `build/app/outputs/flutter-apk/`. Most phones use `app-arm64-v8a-release.apk`.

### Signing with your own key

Without a key, release builds are signed with the debug key. That's fine for sideloading, but not for the Play Store. To use your own key:

```powershell
keytool -genkey -v -keystore $HOME\terminux-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias terminux
```

Then create `android/key.properties` (it's git-ignored, so never commit it):

```
storeFile=C:/Users/<you>/terminux-release.jks
storePassword=<password>
keyAlias=terminux
keyPassword=<password>
```

Note: an APK signed with a different key can't be installed over the debug-signed one. Uninstall the old one first.

## Project layout

```
lib/
  app.dart                     first-run gate, tab shell, global banners
  core/state/                  LiveMetrics (shared stream + history), PowerMode, Caps, AppSettings
  features/                    onboarding, dashboard, performance, processes, hud_studio, settings
android/app/src/main/kotlin/com/terminux/app/
  metrics/                     allocation-free samplers + MetricsEngine
  hud/                         HudService (:hud process), HudView (Canvas), config/state files
  shizuku/                     ShizukuManager, ShellService (Shizuku UserService)
  procs/                       ps / dumpsys parsing, usage stats, app labels & icons
  capability/                  CapabilityProbe (what this device really exposes)
  system/                      permissions, OEM keep-alive, boot receiver
```
