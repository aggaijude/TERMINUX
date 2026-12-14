# TERMINUX — End-to-End Build Spec (for Claude Code)

> Android task manager + performance monitor with a system-wide floating HUD.
> Windows Task Manager structure × hacker-terminal look.
> **Stack:** Flutter (main UI) + native Kotlin (HUD overlay, foreground service, samplers) + optional Shizuku ("Power Mode").

Read this whole file before writing any code. Build in the phase order in §12. After each phase, stop, summarise what was built, and list what to test on a real device.

---

## 0. Ground rules (non-negotiable)

1. **Never fabricate metrics.** If a value can't be read, show `--` with a status badge (`N/A`, `SHIZUKU`, `EXPERIMENTAL`, `ESTIMATED`). No random, simulated or placeholder numbers anywhere in release builds. Demo or mock data is allowed only inside HUD Studio's preview *when live data is unavailable*, and it must be visibly labelled `PREVIEW`.
2. **The HUD is fully native Kotlin.** No Flutter engine, no Jetpack Compose and no XML layouts in the overlay. It is one custom `View` drawing on a `Canvas`.
3. **The HUD runs in its own process (`:hud`).** When the user swipes TERMINUX away from Recents, the Flutter/main process may die. The `:hud` process keeps running because it holds a foreground service.
4. **The HUD can only be turned OFF from the toggle inside the TERMINUX app.** It has no stop button in the notification and no "close" on the HUD itself. Swiping away from Recents must NOT stop it.
5. **Resource efficiency is a feature.** Targets are in §9. Every phase must respect them.
6. Do not use the `QUERY_ALL_PACKAGES` permission. Use a `<queries>` launcher intent instead.
7. Do not use runtime font downloading (`google_fonts` network fetch). Bundle the fonts.

---

## 1. Design source

The Stitch export ZIP is extracted into `design/stitch/`. Each screen folder contains `code.html` (Tailwind HTML) and `screen.png`.

- Treat these as the **visual spec**. Rebuild every screen as native Flutter widgets. **Never use a WebView.**
- Extract the colours, spacing, radii and type scale into `lib/core/theme/`.
- Where the design conflicts with this spec, **this spec wins**. Known overrides:
  - The persistent notification has **no "STOP HUD" action**. Tapping it opens the app.
  - The HUD long-press menu has only **Move · Collapse/Expand · Open TERMINUX**. There is no hide or close option.
  - The HUD opacity slider maxes out at **80%** (Android 12+ touch rule, see §5.6).

### Design tokens (fallback if the export is missing a token)

| Token | Value |
|---|---|
| bg | `#0A0E0C` |
| surface | `#111714` |
| elevated | `#18201C` |
| border | `#1F2A24` |
| CPU / primary | `#39FF88` |
| RAM | `#22D3EE` |
| Warning / thermal | `#FFB020` |
| Critical | `#FF4D5E` |
| Network | `#60A5FA` |
| FPS / display | `#A78BFA` |
| Text primary | `#E6F2EA` |
| Text dim | `#7C8F84` |
| Radius | 6 px |
| Numbers / labels font | JetBrains Mono (bundled, tabular figures) |
| Body font | Inter (bundled) |

---

## 2. What's possible on Android (capability matrix)

The app must detect each capability **at runtime per device** (see `CapabilityProbe`, §6.6) and never assume.

| Metric | Basic mode (no Shizuku) | Power Mode (Shizuku) | Source |
|---|---|---|---|
| RAM total / used / available | ✅ LIVE | ✅ | `ActivityManager.getMemoryInfo` or `/proc/meminfo` |
| CPU total usage % | ❌ blocked since Android 8 | ✅ LIVE | `/proc/stat` read as shell uid |
| CPU per-core frequency | ✅ LIVE on most devices | ✅ | `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` |
| CPU model, cores, clusters | ✅ | ✅ | `Build.SOC_MODEL` (API 31+), `/proc/cpuinfo`, `cpuinfo_max_freq` |
| CPU temperature | ⚠️ rarely (SELinux) | ⚠️ more often | `/sys/class/thermal/thermal_zone*/` |
| Battery temp / level / current | ✅ LIVE | ✅ | `ACTION_BATTERY_CHANGED` sticky intent, `BatteryManager` |
| Thermal status / headroom | ✅ (API 29+ / 30+) | ✅ | `PowerManager` |
| Network up/down speed (total) | ✅ LIVE | ✅ | `TrafficStats` |
| Display refresh rate | ✅ | ✅ | `Display.getRefreshRate()` |
| FPS (screen composition) | ❌ | 🧪 EXPERIMENTAL | SurfaceFlinger frame counter (§7.3) |
| Running process list | ❌ (only own app) | ✅ | `ps -A` via shell |
| Per-app RAM | ❌ | ✅ | `ps` RSS for the list, `dumpsys meminfo <pkg>` PSS for detail |
| App usage time / last used | ✅ with Usage Access | ✅ | `UsageStatsManager` |
| Kill other apps | ❌ never | ❌ | Open the system App Info page instead |
| GPU usage | ❌ | ❌ (vendor-specific) | Show `N/A` |

**Basic-mode CPU display:** show the average frequency in GHz (for example `CPU 2.1GHz`) with the `LIVE` badge. **Never convert frequency to a fake percentage.**

---

## 3. Project structure

```
terminux/
├── design/stitch/                     # Stitch export (input, read-only)
├── lib/
│   ├── main.dart
│   ├── app.dart                       # MaterialApp, theme, root shell (IndexedStack + bottom nav)
│   ├── core/
│   │   ├── theme/ (colors.dart, typography.dart, theme.dart)
│   │   ├── platform/terminux_bridge.dart   # MethodChannel + EventChannel wrapper
│   │   ├── models/ (metrics.dart, capability.dart, process_info.dart, hud_config.dart, device_info.dart)
│   │   └── utils/ (ring_buffer.dart, formatters.dart)
│   ├── features/
│   │   ├── onboarding/   # boot-sequence + permission checklist
│   │   ├── dashboard/    # DASH tab
│   │   ├── performance/  # PERF tab (CPU, MEMORY, THERMAL, BATTERY, NETWORK, DISPLAY)
│   │   ├── processes/    # PROCS tab + app detail bottom sheet
│   │   ├── hud_studio/   # HUD tab (customise + on/off)
│   │   └── settings/     # settings + capabilities table
│   └── widgets/ (live_line_chart.dart, metric_tile.dart, status_badge.dart, terminal_header.dart, segmented_bar.dart, core_grid.dart)
├── android/app/src/main/
│   ├── AndroidManifest.xml
│   ├── aidl/com/terminux/app/shell/IShellService.aidl
│   ├── res/font/ (jetbrains_mono_medium.ttf, jetbrains_mono_bold.ttf)
│   └── kotlin/com/terminux/app/
│       ├── MainActivity.kt            # FlutterActivity + channel registration
│       ├── TerminuxApp.kt             # Application: process-aware, near-empty in :hud
│       ├── bridge/ (ControlChannel.kt, MetricsStreamHandler.kt)
│       ├── metrics/ (MemorySampler.kt, CpuFreqSampler.kt, CpuUsageSampler.kt, ThermalSampler.kt,
│       │             BatterySampler.kt, NetSampler.kt, FpsSampler.kt, Snapshot.kt)
│       ├── capability/CapabilityProbe.kt
│       ├── shizuku/ (ShizukuManager.kt, ShellService.kt)
│       ├── procs/ (ProcessLister.kt, UsageRepository.kt, AppInfoResolver.kt)
│       ├── hud/ (HudService.kt, HudView.kt, HudConfig.kt, HudStore.kt, HudNotification.kt)
│       ├── system/ (BootReceiver.kt, OemKeepAlive.kt, PermissionHelper.kt)
│       └── util/AtomicJsonFile.kt
└── pubspec.yaml
```

Package / applicationId: `com.terminux.app` (change it if needed before the first build).

---

## 4. Dependencies (keep minimal)

**Flutter (`pubspec.yaml`):**
- `flutter_riverpod` for state
- Nothing else unless truly required. **Do not use chart libraries.** All graphs are `CustomPainter`.
- Fonts bundled under `assets/fonts/`: JetBrains Mono (Regular, Medium, Bold) and Inter (Regular, Medium).

**Android (`app/build.gradle(.kts)`):**
- `androidx.core:core-ktx`
- `dev.rikka.shizuku:api:13.1.5` and `dev.rikka.shizuku:provider:13.1.5` (or the latest 13.x)
- `org.lsposed.hiddenapibypass:hiddenapibypass`, only if the hidden-API reflection in `ShellService` is blocked on test devices
- **No** AppCompat, Material Components, Compose or coroutines in the HUD code path. Use `Handler`/`HandlerThread`.
- `minSdk 26`, `compileSdk`/`targetSdk` = latest stable available in the installed SDK.
- Release: `isMinifyEnabled = true`, `isShrinkResources = true`, with R8 keep rules for AIDL and Shizuku.

---

## 5. Floating HUD (the most important feature)

### 5.1 Lifecycle rules

| Event | Required behaviour |
|---|---|
| User toggles HUD ON in the app | Save `enabled=true`, then `startForegroundService(HudService)` |
| User swipes TERMINUX from Recents | HUD **keeps running** (separate process + foreground service + `stopWithTask=false`) |
| User opens other apps, games, home screen | HUD stays visible over everything Android allows |
| User toggles HUD OFF in the app | Save `enabled=false`, send `ACTION_STOP` (explicit, non-exported), service removes view and stops |
| System kills `:hud` (low memory or OEM) | `START_STICKY`. On restart, read the `enabled` flag; if true, re-attach the overlay |
| Device reboot or app update | `BootReceiver` (`BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`): if `enabled` and overlay permission still granted, start the service. If the start throws, post a notification "Tap to resume HUD" |
| Overlay permission revoked | Stop the service and post a notification explaining it. On next app open, show a banner |
| Screen off | Pause sampling entirely (no ticks). Resume on screen on |

**Honest limitation (also shown to the user in Settings → About HUD):** Android still lets the user stop the app from the system *Force stop* button, or (Android 13+) from the "Active apps" list in quick settings. The app cannot block these. If the `enabled` flag is true but the service isn't running when the app opens, show the banner: `HUD was stopped by the system. [RESUME]`.

### 5.2 Manifest

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">

    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>
    <uses-permission android:name="android.permission.PACKAGE_USAGE_STATS"
        tools:ignore="ProtectedPermissions"/>

    <queries>
        <intent>
            <action android:name="android.intent.action.MAIN"/>
            <category android:name="android.intent.category.LAUNCHER"/>
        </intent>
    </queries>

    <application android:name=".TerminuxApp" ...>

        <activity android:name=".MainActivity" ... />

        <service
            android:name=".hud.HudService"
            android:process=":hud"
            android:exported="false"
            android:stopWithTask="false"
            android:foregroundServiceType="specialUse">
            <property
                android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE"
                android:value="User-enabled always-on performance overlay (RAM/CPU/FPS) drawn over other apps; started and stopped only by the user inside the app."/>
        </service>

        <receiver android:name=".system.BootReceiver" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
            </intent-filter>
        </receiver>

        <provider
            android:name="rikka.shizuku.ShizukuProvider"
            android:authorities="${applicationId}.shizuku"
            android:multiprocess="false"
            android:enabled="true"
            android:exported="true"
            android:permission="android.permission.INTERACT_ACROSS_USERS_FULL"/>
    </application>
</manifest>
```

### 5.3 Cross-process state (main ⇄ `:hud`)

Don't use `SharedPreferences` across processes. Use small JSON files in `filesDir`, written atomically (temp file + `renameTo`) through `AtomicJsonFile`.

| File | Written by | Read by | Content |
|---|---|---|---|
| `hud_state.json` | main (toggle) | `:hud`, BootReceiver | `{ "enabled": true }` |
| `hud_config.json` | main (HUD Studio) | `:hud` on start and `ACTION_RELOAD` | `HudConfig` (§5.5) |
| `hud_status.json` | `:hud` every 10 s | main (dashboard footprint card) | `{ "heartbeat": epochMs, "pssKb": 0, "cpuPct": 0.0, "shizuku": true }` |

Intents to the service (explicit, `exported=false`): `ACTION_START`, `ACTION_RELOAD`, `ACTION_STOP`.
`isHudRunning` = heartbeat is less than 25 s old **and** `enabled` is true.

### 5.4 HudService skeleton

```kotlin
class HudService : Service() {
    private lateinit var wm: WindowManager
    private var view: HudView? = null
    private lateinit var lp: WindowManager.LayoutParams
    private val main = Handler(Looper.getMainLooper())
    private val worker = HandlerThread("hud-sampler", Process.THREAD_PRIORITY_BACKGROUND).apply { start() }
    private val bg = Handler(worker.looper)
    private lateinit var engine: HudMetricsEngine   // owns the samplers; reuses buffers
    private var config = HudConfig.DEFAULT
    private var screenOn = true

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ServiceCompat.startForeground(this, NOTIF_ID, HudNotification.build(this),
            if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0)

        when (intent?.action) {
            ACTION_STOP -> { teardown(); stopSelf(); return START_NOT_STICKY }
            ACTION_RELOAD -> { config = HudStore.loadConfig(this); applyConfig() }
            else -> { // ACTION_START, or null intent after a sticky restart
                if (!HudStore.isEnabled(this) || !Settings.canDrawOverlays(this)) {
                    stopSelf(); return START_NOT_STICKY
                }
                config = HudStore.loadConfig(this)
                attachOverlayIfNeeded()
                scheduleTick(0)
            }
        }
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) { /* intentionally empty: HUD survives Recents swipe */ }

    private val tick = object : Runnable {
        override fun run() {
            if (!screenOn) return
            val snap = engine.sample(config.metrics)     // runs on bg thread
            main.post { view?.update(snap) }
            bg.postDelayed(this, config.intervalMs)
        }
    }
    // + screen on/off receiver, heartbeat writer (every 10 s), teardown(), attachOverlayIfNeeded()
    override fun onBind(intent: Intent?) = null
}
```

### 5.5 HudConfig

```kotlin
data class HudConfig(
    val metrics: Set<Metric>,            // RAM, CPU, TEMP, FPS, NET, BATTERY
    val layout: Layout,                  // PILL, STACK, MINI, GRAPH
    val opacity: Float,                  // 0.3..0.8 (clamped)
    val size: Size,                      // S, M, L  -> text sp 9 / 11 / 13
    val textColor: Int,
    val background: Bg,                  // SOLID, GLASS, NONE
    val colorByLoad: Boolean,            // amber >= 70%, red >= 90% (CPU/RAM), temp: amber >= 40C, red >= 45C
    val snapToEdge: Boolean,
    val locked: Boolean,                 // click-through mode
    val intervalMs: Long,                // 500, 1000, 2000, 5000 (default 1000)
    val posXFrac: Float, val posYFrac: Float, // position as fraction of screen (survives rotation)
    val collapsed: Boolean
)
```

The same JSON schema is mirrored in Dart (`hud_config.dart`).

### 5.6 Window parameters and touch

```kotlin
lp = WindowManager.LayoutParams(
    WRAP_CONTENT, WRAP_CONTENT,
    WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
    FLAG_NOT_FOCUSABLE or FLAG_LAYOUT_IN_SCREEN or FLAG_LAYOUT_NO_LIMITS,
    PixelFormat.TRANSLUCENT
).apply { gravity = Gravity.TOP or Gravity.START }
```

- **Unlocked mode:** the view is touchable. Drag moves it (`updateViewLayout`), single tap toggles collapsed/expanded, long-press opens the mini menu (Move · Collapse/Expand · Open TERMINUX). On release with `snapToEdge`, animate x to the nearest left or right edge (≈150 ms `ValueAnimator`, then stop).
- **Locked mode:** add `FLAG_NOT_TOUCHABLE` and set `lp.alpha = min(config.opacity, 0.8f)`. Android 12+ only passes touches through overlays whose alpha is 0.8 or less, so this is mandatory.
- Clamp the position inside the screen on every `onConfigurationChanged` (rotation, fold).
- Some screens hide all overlays by design (lock screen, notification shade, permission dialogs, apps using `setHideOverlayWindows`). Do not try to work around this.

### 5.7 HudView (custom View, zero-allocation drawing)

- Extend `View`. Pre-create all `Paint`, `RectF`, `Path` and a reusable `StringBuilder` once.
- **No allocations in `onDraw`.** No string concatenation per frame; format into reusable `CharArray`/`StringBuilder`.
- Use fixed-width value slots (pad values, for example `" 5%"`, `"65%"`, `"100%"`) so width doesn't change every tick. This avoids `requestLayout()` and `updateViewLayout()` on each update. Re-measure only when the config changes.
- Font: `ResourcesCompat.getFont(ctx, R.font.jetbrains_mono_bold)`, loaded once.
- Layouts:
  - **PILL:** `RAM 65% · CPU 34% · 38°C · 60FPS`, one line, each value in its metric colour.
  - **STACK:** vertical rows, dim label on the left, bright value on the right.
  - **MINI:** one metric (the first selected) inside a ring progress.
  - **GRAPH:** up to 3 micro sparklines (30-point `FloatArray` ring buffers, drawn as a `Path` that is reset rather than reallocated).
- Unavailable value → `--` in dim colour. **Never show a guessed number.**
- `invalidate()` once per tick only. No continuous animation, no `postInvalidateOnAnimation` loops.

### 5.8 Notification

- Channel `hud`, importance LOW, silent, no badge.
- Title: `TERMINUX HUD running`. Text: the latest values, updated **at most every 10 s** (not every tick).
- `setOngoing(true)`, `contentIntent` opens `MainActivity`. **No stop action.**
- Small icon: a monochrome terminal glyph vector.

---

## 6. Native metrics layer (shared by both processes)

Each process creates its own sampler instances. The samplers are plain Kotlin classes with no Android UI dependencies.

### 6.1 MemorySampler
`ActivityManager.getMemoryInfo(reusedInfo)` gives `totalMem`, `availMem`, `threshold` and `lowMemory`.
Used % = `(total - avail) / total`. For the PERF memory composition, parse `/proc/meminfo` (MemTotal, MemAvailable, Cached, Buffers, SwapTotal, SwapFree). If it isn't readable, hide the composition and show the badge.

### 6.2 CpuFreqSampler
Discover cores once (`/sys/devices/system/cpu/possible`). For each core, cache `RandomAccessFile` handles to `scaling_cur_freq` and read `cpuinfo_max_freq` once. Group cores into clusters by max frequency. Offline cores read `0` or fail; show them as `OFF`.

### 6.3 CpuUsageSampler (Power Mode)
Through `ShellService.readProcStat()` → the first `cpu` line plus the per-core lines.
`usage = 1 - Δ(idle + iowait) / Δtotal`. Keep the previous values. The first sample returns `null` (render `--`).

### 6.4 ThermalSampler
- Battery temperature from the sticky `ACTION_BATTERY_CHANGED` (`EXTRA_TEMPERATURE / 10f`). Call `registerReceiver(null, filter)` with no persistent receiver.
- `PowerManager.currentThermalStatus` (API 29+) and `getThermalHeadroom(10)` (API 30+, called no more than once per 10 s, NaN-safe).
- CPU temp: at startup, scan `/sys/class/thermal/thermal_zone*/type` and keep zones whose type matches `cpu|tsens|soc|cpuss|mtktscpu|big|little|tz`. Try reading as the app uid first, then via `ShellService.readFile()` in Power Mode. Normalise (values over 1000 are millidegrees). Sanity range 15–120 °C, otherwise discard. Report the source to the UI (`cpu-zone` vs `battery`) and label clearly.

### 6.5 BatterySampler / NetSampler / Display
- `BatteryManager.BATTERY_PROPERTY_CURRENT_NOW` (sign and unit vary by vendor; show as `ESTIMATED` if implausible), level, health, plugged state.
- `TrafficStats.getTotalRxBytes/TxBytes` deltas per second.
- `display.refreshRate` and the supported modes.

### 6.6 CapabilityProbe
Runs once at app start and on Shizuku state changes. It returns `Map<MetricId, Capability(status: LIVE|SHIZUKU|EXPERIMENTAL|NA|ESTIMATED, reason: String)>`, built by **actually trying each read** on this device. Results are cached in `capabilities.json` so the HUD can read them. This drives every badge in the UI and the Settings → Capabilities table.

---

## 7. Shizuku Power Mode

### 7.1 Setup
- `ShizukuManager` handles binder received/dead listeners, `checkSelfPermission` and `requestPermission`.
- In the **`:hud` process**, call `ShizukuProvider.requestBinderForNonProviderProcess(context)` before using Shizuku there.
- Onboarding shows: Shizuku not installed (link to install) / not running (how to start it via wireless debugging) / permission needed / connected.
- Without Shizuku, **everything still works** in Basic mode. Power Mode is always optional.

### 7.2 ShellService (Shizuku UserService, runs as shell uid)

```aidl
// IShellService.aidl
package com.terminux.app.shell;
interface IShellService {
    void destroy() = 16777114;          // required by Shizuku
    String readProcStat() = 1;
    String readFile(String path) = 2;
    int sfFrameCount() = 3;             // SurfaceFlinger frame counter, -1 if unsupported
    String exec(in String[] cmd) = 4;   // for ps / dumpsys (heavy, never per-second)
}
```

- Bind with `Shizuku.UserServiceArgs(ComponentName(pkg, ShellService::class.java.name)).daemon(false).processNameSuffix("shell").version(BuildConfig.VERSION_CODE)`.
- **Bind only when a Power-Mode metric is actually needed** (a HUD metric that requires it, or the PROCS screen open). Unbind when it's no longer needed. Report its memory cost honestly in Settings.
- `readProcStat` / `readFile`: direct file reads (no process spawn).

### 7.3 FPS (EXPERIMENTAL)
- Primary method: in `ShellService`, get the SurfaceFlinger binder via reflection on `android.os.ServiceManager.getService("SurfaceFlinger")`. Then `transact(1013, data, reply, 0)` with interface token `android.ui.ISurfaceComposer`, and `reply.readInt()` gives the composited frame counter. FPS = Δframes / Δseconds.
- This measures **screen composition FPS**. It drops toward 0 when nothing on screen changes. The UI shows `idle` when the value is under 1 and the previous value was also low.
- Fallback, only if 1013 fails: `dumpsys SurfaceFlinger --latency "<foreground layer>"` every 2 s at most.
- If both fail, mark FPS `NA` for this device. **Never estimate.** Cap the display at the refresh rate (clamp spikes).

### 7.4 Processes (PROCS tab only, never in the HUD)
- List: `exec(["ps","-A","-o","PID,UID,RSS,%CPU,S,NAME"])` every 3 s while the tab is visible. Parse, group (apps / background / system by uid ≥ 10000 and package resolution), and resolve label and icon via `PackageManager` (cache icons as small bitmaps, LRU 64).
- Detail sheet: `exec(["dumpsys","meminfo",pkg])` once on open, then every 5 s while the sheet is open → total PSS, private dirty, Java/native heap.
- Basic mode: show the **"Recently used apps"** list from `UsageStatsManager` (today's foreground time, last used), with the RAM column `--` and the banner `Per-app RAM needs Power Mode (Shizuku) — Android restricts this.`
- "End task" → button **OPEN SYSTEM APP INFO** (`Settings.ACTION_APPLICATION_DETAILS_SETTINGS`) with the helper text from the design.

---

## 8. Flutter ⇄ Kotlin bridge

**MethodChannel `terminux/control`:**

| Method | Args | Returns |
|---|---|---|
| `getDeviceInfo` | – | model, android version, SoC, cores, clusters, RAM total, refresh rate |
| `getCapabilities` | – | `{metricId: {status, reason}}` |
| `getPermissionStatus` | – | overlay, usage, notifications, batteryUnrestricted, shizuku state |
| `requestPermission` | `name` | opens the right settings screen / runtime prompt |
| `openOemKeepAlive` | – | tries known OEM autostart screens (Xiaomi, Oppo/Realme, Vivo, Huawei, Samsung), falls back to app details |
| `startHud` / `stopHud` | – | writes `hud_state.json` + sends the intent |
| `getHudStatus` | – | `{enabled, running, pssKb, cpuPct}` |
| `saveHudConfig` | json | writes `hud_config.json` + `ACTION_RELOAD` if running |
| `getHudConfig` | – | json |
| `getProcesses` | – | list (Power Mode) or usage list (Basic) + `mode` |
| `getAppDetail` | `pkg` | detail map |
| `openAppInfo` | `pkg` | – |
| `requestShizuku` | – | – |

**EventChannel `terminux/metrics`:** on `listen(args: {intervalMs, include: [...]})`, start sampling on a `HandlerThread` and emit flat maps (`{"t":ms,"ramUsedPct":..,"ramUsedMb":..,"cpuPct":null,"coresMhz":[..],"battTempC":..,"thermalStatus":..,"netRxBps":..,"fps":null,...}`). On `cancel`, stop completely. Flutter cancels the subscription when the app goes to the background (`AppLifecycleState.paused`) and when no visible screen needs it.

`null` means unavailable. Dart renders `--` plus the capability badge.

---

## 9. Performance budgets (verify with `adb shell dumpsys meminfo`)

| Target | Budget |
|---|---|
| `:hud` process, Basic metrics, 1 s interval | **≤ 25 MB PSS**, **< 1% avg CPU** |
| Shizuku shell process (only while bound) | Measure and report. Unbind when unused |
| HUD redraw | 1 `invalidate()` per tick, **0 allocations in `onDraw`** |
| Screen off | 0 ticks, 0 wakeups from the HUD |
| Main app open (Flutter) | ≤ 150 MB PSS, graphs at 60 fps without jank |
| Main app swiped from Recents | Main process may die; only `:hud` (+ shell if bound) remains |

Rules:
- `TerminuxApp.onCreate()`: detect the process name (`Application.getProcessName()` API 28+, fallback `/proc/self/cmdline`). In `:hud`, do **nothing** except the minimum.
- No logging in release (`if (BuildConfig.DEBUG)` guards). No `Timer`, no polling while idle.
- Flutter graphs: one `CustomPainter` per graph backed by a `Float32List` ring buffer (60 points). Repaint via `ValueNotifier`/`Listenable` only. Wrap each graph in a `RepaintBoundary`. Don't rebuild whole screens per tick.
- PERF per-core grid: up to 8 tiny painters, same pattern.
- Avoid shadows and blur in lists. The scanline texture is a pre-rendered image at 3% opacity, used only on hero cards and switchable off in Settings.
- Add a debug-only "self-monitor" overlay on the dashboard showing the PSS of both processes.

---

## 10. Screens (match `design/stitch/` visuals)

1. **Onboarding:** terminal boot log animation (typed lines, under 2 s total, skippable), then the permission checklist: Overlay (REQUIRED), Usage access (REQUIRED), Notifications (REQUIRED), Battery unrestricted (RECOMMENDED), Shizuku Power Mode (OPTIONAL), OEM autostart card (shown only on Xiaomi, Oppo, Realme, Vivo, Huawei, Honor, OnePlus, Samsung). Button `> LAUNCH_`. Re-check statuses on `resumed`.
2. **DASH:** device line, mode chip (BASIC / POWER), 2×2 tiles (CPU, RAM, THERMAL, FPS) with sparklines + badges, TOP RAM CONSUMERS (Power Mode; lock card otherwise), FLOATING HUD card with the big toggle + live HUD footprint from `hud_status.json`, terminux footprint line.
3. **PERF:** horizontal selector with mini graphs (CPU | MEMORY | THERMAL | BATTERY | NETWORK | DISPLAY). Each has a big 60 s graph + a monospace stats table. CPU includes the per-core grid (MHz). THERMAL has a status ladder, headroom bar, and the CPU temp row with its source label or `-- N/A`. DISPLAY shows refresh rate + FPS (experimental).
4. **PROCS:** `$ grep _` search, sort chips (RAM, CPU, NAME, LAST USED), filter chips (All, Foreground, Background, System), grouped table with a RAM heat cell. Basic mode shows the usage list + banner. Tapping a row opens the **App detail sheet** (graphs, PSS stats, OPEN SYSTEM APP INFO, PIN TO HUD).
5. **HUD Studio:** live preview over a mock home screen (a Flutter reimplementation of the 4 layouts, drawn from real live metrics), drag to position (saved as fractions), metric chips (locked chips show the SHIZUKU badge), layout selector, style controls (opacity max 80%, size, colour, background, colour-by-load), behaviour (snap, lock/click-through, interval with the "slower = less battery" note). Big **HUD: ON/OFF** toggle with the note *"HUD keeps running after you close TERMINUX. Turn it off only here."* Changes save with a 300 ms debounce → `saveHudConfig`.
6. **Settings:** Monitoring (sampling interval, graph history 30 s / 60 s / 5 min, pause when screen off: always on for the HUD), Access & Power Mode (Shizuku card, permission statuses, OEM keep-alive guide), Data Transparency → **Capabilities table** (every metric, badge, reason), Appearance (accent, scanlines, AMOLED black), Units (°C/°F, MB/GB), About (version, footprint, the "About HUD" limitation text from §5.1).

Navigation: bottom nav `DASH · PERF · PROCS · HUD` with an `IndexedStack`. Only the visible tab subscribes to metrics.

---

## 11. Edge cases checklist

- Overlay permission granted while the app is in the background → re-check on resume.
- POST_NOTIFICATIONS denied (Android 13+) → the service still runs but the notification is hidden. Warn in onboarding.
- Android 14+: the user can swipe the FGS notification away. The service keeps running; don't fight it.
- Rotation, split screen, foldables → clamp the HUD position.
- Very small screens → MINI layout recommended. PILL width must never exceed 90% of the screen width (truncate metrics with `…`).
- Shizuku dies mid-session → Power-Mode values go to `--` with the badge. The HUD keeps showing Basic metrics. Auto-rebind when the binder returns.
- Locale: always use a `.` decimal in mono values (`Locale.US` formatting) to keep the width stable.
- Dark only (no light theme).

---

## 12. Build phases (do them in order; stop after each)

**Phase 0 — Scaffold.** `flutter create --org com.terminux --platforms android terminux`, add fonts, theme tokens, folder structure, Gradle config, manifest. Read `design/stitch/` and write `lib/core/theme` from it.
✅ App launches to a themed empty shell with the bottom nav.

**Phase 1 — Native samplers + CapabilityProbe + bridge.** Implement §6 (Basic mode only) and the EventChannel. Add a temporary debug screen that prints the raw stream.
✅ Real RAM, core MHz, battery temp, thermal status and net speed stream into Flutter, and capabilities are correct on the test phone.

**Phase 2 — HUD service + HudView.** §5 complete, with Basic metrics. Toggle start/stop via a temporary button.
✅ Test matrix: swipe from Recents → HUD stays · open a game → HUD visible · home screen → visible · reboot → resumes · rotation OK · screen off → no ticks · locked mode lets touches through · `dumpsys meminfo com.terminux.app:hud` within budget.

**Phase 3 — Onboarding + permissions + OEM keep-alive.**
✅ Fresh install → every permission flow works and statuses refresh on return.

**Phase 4 — DASH + PERF screens** with the `CustomPainter` graphs, matching the Stitch design.
✅ 60 fps scrolling, no jank, values match `adb shell cat /proc/meminfo` and the cpufreq files.

**Phase 5 — Shizuku Power Mode.** §7: ShellService, CPU %, CPU temp via shell, FPS (experimental), PROCS tab, app detail sheet. Enable Power-Mode metrics in the HUD (bind in `:hud` via `requestBinderForNonProviderProcess`).
✅ CPU % is close to `adb shell top`, the process list is correct, FPS reacts when scrolling and goes idle when static, and the shell process unbinds when unused.

**Phase 6 — HUD Studio.** Full customisation, live preview, config sync to the running HUD.
✅ Every control changes the real HUD within 1 s, and the position survives restart and rotation.

**Phase 7 — Settings + Capabilities table + banners** (HUD stopped by system, overlay revoked, Shizuku lost).

**Phase 8 — Optimisation + release.** Profile both processes, remove debug code, R8/shrink, ProGuard keep rules for AIDL/Shizuku, `flutter build apk --release --split-per-abi`. Write `README.md` (setup, Shizuku guide, known limitations).
✅ All budgets in §9 met. Final report with the measured numbers.

---

## 13. Definition of done

- [ ] The HUD shows over the home screen and any app, and survives the Recents swipe and reboot.
- [ ] The HUD turns off **only** from the in-app toggle (there are no other stop controls in the UI).
- [ ] No fabricated data anywhere. Every unavailable metric shows `--` + a badge + a reason.
- [ ] The `:hud` process stays at or under 25 MB PSS and under 1% CPU at a 1 s interval (Basic metrics) on the test device.
- [ ] Basic mode is fully usable without Shizuku, and Power Mode unlocks CPU %, processes, per-app RAM and FPS (experimental).
- [ ] The UI matches the Stitch designs (terminal × Task Manager look).
- [ ] The release APK builds cleanly. README documents the limitations honestly.
