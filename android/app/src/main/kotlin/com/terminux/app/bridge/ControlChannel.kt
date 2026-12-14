package com.terminux.app.bridge

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Debug
import android.provider.Settings
import android.view.Display
import com.terminux.app.capability.CapabilityProbe
import com.terminux.app.hud.HudService
import com.terminux.app.hud.HudStore
import com.terminux.app.metrics.CpuFreqSampler
import com.terminux.app.procs.AppInfoResolver
import com.terminux.app.procs.ProcessLister
import com.terminux.app.procs.UsageRepository
import com.terminux.app.shizuku.ShizukuManager
import com.terminux.app.system.OemKeepAlive
import com.terminux.app.system.PermissionHelper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.Executors

/** MethodChannel `terminux/control` (spec §8). Slow work runs off the main thread. */
class ControlChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val ctx: Context = activity.applicationContext
    private val io = Executors.newSingleThreadExecutor()
    /** ps / dumpsys run here so they never delay the quick calls above. */
    private val heavy = Executors.newSingleThreadExecutor()
    private val apps by lazy { AppInfoResolver(ctx) }
    private val lister by lazy { ProcessLister(apps) }
    private val usage by lazy { UsageRepository(ctx, apps) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getDeviceInfo" -> async(result) { deviceInfo() }
            "getCapabilities" -> async(result) {
                val fresh = call.argument<Boolean>("refresh") == true
                CapabilityProbe.toMap(if (fresh) CapabilityProbe.probe(ctx) else CapabilityProbe.get(ctx))
            }
            "getPermissionStatus" -> result.success(PermissionHelper.status(ctx))
            "requestPermission" -> result.success(PermissionHelper.request(activity, call.argument<String>("name") ?: ""))
            "openOemKeepAlive" -> result.success(OemKeepAlive.open(activity))
            "startHud" -> {
                if (!Settings.canDrawOverlays(ctx)) { result.error("NO_OVERLAY", "Overlay permission not granted", null); return }
                HudStore.setEnabled(ctx, true)
                try {
                    ctx.startForegroundService(HudService.intent(ctx, HudService.ACTION_START))
                    result.success(true)
                } catch (e: Exception) {
                    result.error("START_FAILED", e.message, null)
                }
            }
            "stopHud" -> {
                HudStore.setEnabled(ctx, false)
                HudStore.clearStatus(ctx)
                try { ctx.startService(HudService.intent(ctx, HudService.ACTION_STOP)) } catch (_: Exception) {}
                result.success(true)
            }
            "getHudStatus" -> async(result) { HudStore.status(ctx) }
            "getHudConfig" -> async(result) { HudStore.loadConfigJson(ctx).toString() }
            "saveHudConfig" -> {
                val json = call.argument<String>("json") ?: call.arguments as? String
                if (json == null) { result.error("BAD_ARGS", "json missing", null); return }
                val keepPosition = call.argument<Boolean>("keepPosition") ?: true
                io.execute {
                    try {
                        HudStore.saveConfig(ctx, JSONObject(json), keepPosition)
                        if (HudStore.isEnabled(ctx)) {
                            try { ctx.startService(HudService.intent(ctx, HudService.ACTION_RELOAD)) } catch (_: Exception) {}
                        }
                        activity.runOnUiThread { result.success(true) }
                    } catch (e: Exception) {
                        activity.runOnUiThread { result.error("BAD_JSON", e.message, null) }
                    }
                }
            }
            "openAppInfo" -> result.success(PermissionHelper.openAppDetails(activity, call.argument<String>("pkg") ?: ctx.packageName))
            "getOnboardingDone" -> result.success(prefs().getBoolean("onboardingDone", false))
            "setOnboardingDone" -> {
                prefs().edit().putBoolean("onboardingDone", call.argument<Boolean>("done") ?: true).apply()
                result.success(true)
            }
            "getSelfFootprint" -> async(result) {
                mapOf("pssKb" to Debug.getPss().toInt())
            }
            "getSettings" -> result.success(prefs().getString("settings", null))
            "saveSettings" -> {
                prefs().edit().putString("settings", call.argument<String>("json")).apply()
                result.success(true)
            }

            // ---- Power Mode (spec §7) ----
            "getShizukuInfo" -> result.success(mapOf(
                "state" to ShizukuManager.state(ctx),
                "version" to ShizukuManager.shellVersion,
                "shellBound" to (ShizukuManager.shell != null),
            ))
            "requestShizuku" -> {
                val st = ShizukuManager.state(ctx)
                result.success(when (st) {
                    ShizukuManager.NOT_INSTALLED, ShizukuManager.NOT_RUNNING -> PermissionHelper.request(activity, "shizuku")
                    else -> ShizukuManager.requestPermission()
                })
            }
            // Screens that need the shell (PROCS visible, app detail open) hold a reference.
            "acquirePower" -> { ShizukuManager.acquire(); result.success(true) }
            "releasePower" -> { ShizukuManager.release(); result.success(true) }
            "getProcesses" -> heavyAsync(result) {
                val shell = ShizukuManager.shell
                when {
                    shell != null -> mapOf("mode" to "power", "items" to lister.list(shell))
                    ShizukuManager.isConnected -> mapOf("mode" to "power", "items" to null, "binding" to true)
                    PermissionHelper.hasUsageAccess(ctx) -> mapOf("mode" to "basic", "items" to usage.today())
                    else -> mapOf("mode" to "basic", "items" to null, "needsUsage" to true)
                }
            }
            "getAppDetail" -> heavyAsync(result) {
                val pkg = call.argument<String>("pkg") ?: ""
                val base = mapOf(
                    "pkg" to pkg,
                    "label" to (apps.label(pkg) ?: pkg),
                    "version" to apps.versionName(pkg),
                    "system" to apps.isSystem(pkg),
                    "usage" to if (PermissionHelper.hasUsageAccess(ctx)) usage.forPackage(pkg) else null,
                )
                val shell = ShizukuManager.shell
                if (shell != null) {
                    val mem = shell.exec(arrayOf("dumpsys", "meminfo", pkg))?.let { ProcessLister.parseMeminfo(it) }
                    base + mapOf("mode" to "power", "mem" to mem)
                } else base + mapOf("mode" to "basic")
            }
            "getAppIcon" -> heavyAsync(result) { apps.iconPng(call.argument<String>("pkg") ?: "") }
            else -> result.notImplemented()
        }
    }

    /** Main-process-only UI prefs (the :hud process never reads these). */
    private fun prefs() = ctx.getSharedPreferences("ui", Context.MODE_PRIVATE)

    private fun heavyAsync(result: MethodChannel.Result, block: () -> Any?) {
        heavy.execute {
            try {
                val v = block()
                activity.runOnUiThread { result.success(v) }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("ERROR", e.message, null) }
            }
        }
    }

    private fun async(result: MethodChannel.Result, block: () -> Any?) {
        io.execute {
            try {
                val v = block()
                activity.runOnUiThread { result.success(v) }
            } catch (e: Exception) {
                activity.runOnUiThread { result.error("ERROR", e.message, null) }
            }
        }
    }

    private fun deviceInfo(): Map<String, Any?> {
        val freq = CpuFreqSampler()
        val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        val display = (ctx.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager).getDisplay(Display.DEFAULT_DISPLAY)
        val modes = display?.supportedModes?.map { it.refreshRate.toDouble() }?.distinct()?.sorted() ?: emptyList()
        return mapOf(
            "manufacturer" to Build.MANUFACTURER,
            "kernel" to (System.getProperty("os.version") ?: ""),
            "abi" to (Build.SUPPORTED_ABIS.firstOrNull() ?: ""),
            "appVersion" to try {
                ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName
            } catch (_: Exception) { null },
            "model" to Build.MODEL,
            "device" to Build.DEVICE,
            "androidVersion" to Build.VERSION.RELEASE,
            "sdkInt" to Build.VERSION.SDK_INT,
            "soc" to CpuFreqSampler.socModel(),
            "cores" to freq.coreCount,
            "clusters" to freq.clusters().map { mapOf("maxMhz" to it.first, "cores" to it.second) },
            "coreMaxMhz" to freq.maxMhz.toList(),
            "ramTotalMb" to mi.totalMem / (1024 * 1024),
            "refreshHz" to display?.refreshRate?.toDouble(),
            "supportedRefreshHz" to modes,
        )
    }

    fun dispose() {
        io.shutdown()
        heavy.shutdown()
    }
}
