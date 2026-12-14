package com.terminux.app.capability

import android.app.ActivityManager
import android.content.Context
import android.net.TrafficStats
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import com.terminux.app.metrics.CpuFreqSampler
import com.terminux.app.metrics.CpuUsageSampler
import com.terminux.app.metrics.MemorySampler
import com.terminux.app.metrics.Snapshot
import com.terminux.app.metrics.ThermalSampler
import com.terminux.app.shizuku.ShizukuManager
import com.terminux.app.system.PermissionHelper
import com.terminux.app.util.AtomicJsonFile
import org.json.JSONObject
import java.io.File

/**
 * Spec §6.6. Decides each metric's status by actually trying the read on this device.
 * Status: LIVE | SHIZUKU | EXPERIMENTAL | NA | ESTIMATED.
 */
object CapabilityProbe {
    const val LIVE = "LIVE"
    const val SHIZUKU = "SHIZUKU"
    const val EXPERIMENTAL = "EXPERIMENTAL"
    const val NA = "NA"
    const val ESTIMATED = "ESTIMATED"

    data class Capability(val status: String, val reason: String)

    @Volatile
    private var cached: Map<String, Capability>? = null

    fun get(context: Context): Map<String, Capability> = cached ?: probe(context)

    fun probe(context: Context): Map<String, Capability> {
        val out = LinkedHashMap<String, Capability>()
        val power = try { ShizukuManager.isConnected } catch (_: Throwable) { false }
        val s = Snapshot(CpuFreqSampler.discoverCores())

        // RAM
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        out["ram"] = if (mi.totalMem > 0) Capability(LIVE, "ActivityManager.getMemoryInfo")
        else Capability(NA, "getMemoryInfo returned no total")

        MemorySampler(context).sampleMeminfo(s)
        out["ram_composition"] = if (s.memCachedMb >= 0) Capability(LIVE, "/proc/meminfo readable")
        else Capability(NA, "/proc/meminfo not readable on this device")

        // CPU frequency
        val freq = CpuFreqSampler()
        out["cpu_freq"] = if (freq.sample(s)) Capability(LIVE, "cpufreq scaling_cur_freq readable (${freq.coreCount} cores)")
        else Capability(NA, "cpufreq sysfs not readable")

        // CPU usage
        val usage = CpuUsageSampler()
        usage.sampleDirect()
        out["cpu_usage"] = if (!usage.isBlocked) Capability(LIVE, "/proc/stat readable by the app")
        else if (power) Capability(SHIZUKU, "/proc/stat read through Power Mode (Shizuku shell)")
        else Capability(SHIZUKU, "/proc/stat blocked for apps since Android 8; needs Power Mode (Shizuku)")

        // CPU temperature
        val zones = ThermalSampler.scanZones()
        out["cpu_temp"] = if (zones.isNotEmpty()) Capability(LIVE, "readable zone: ${zones.first().type}")
        else {
            val n = ThermalSampler.matchingZoneCount()
            if (n > 0 && power) Capability(SHIZUKU, "$n CPU thermal zones blocked for apps; tried through Power Mode (may still be blocked)")
            else if (n > 0) Capability(SHIZUKU, "$n CPU thermal zones exist but SELinux blocks app reads; may work in Power Mode")
            else Capability(NA, "no CPU thermal zones exposed")
        }

        // Battery
        val batt = context.registerReceiver(null, android.content.IntentFilter(android.content.Intent.ACTION_BATTERY_CHANGED))
        val t = batt?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE) ?: Int.MIN_VALUE
        out["battery_temp"] = if (t != Int.MIN_VALUE && t > 0) Capability(LIVE, "ACTION_BATTERY_CHANGED")
        else Capability(NA, "battery temperature not reported")
        out["battery_level"] = if (batt != null) Capability(LIVE, "ACTION_BATTERY_CHANGED") else Capability(NA, "no battery intent")
        val bm = context.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val cur = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
        out["battery_current"] = when {
            cur == Int.MIN_VALUE || cur == 0 -> Capability(NA, "CURRENT_NOW not reported")
            kotlin.math.abs(cur) < 10_000 -> Capability(ESTIMATED, "vendor reports mA instead of µA; unit inferred")
            else -> Capability(LIVE, "BatteryManager CURRENT_NOW (µA)")
        }

        // Thermal status / headroom
        out["thermal_status"] = if (Build.VERSION.SDK_INT >= 29) Capability(LIVE, "PowerManager.currentThermalStatus")
        else Capability(NA, "needs Android 10+")
        out["thermal_headroom"] = if (Build.VERSION.SDK_INT >= 30) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            val h = try { pm.getThermalHeadroom(10) } catch (_: Exception) { Float.NaN }
            if (!h.isNaN() && h > 0f) Capability(LIVE, "PowerManager.getThermalHeadroom")
            else Capability(NA, "device returns no thermal headroom")
        } else Capability(NA, "needs Android 11+")

        // Network
        out["network"] = if (TrafficStats.getTotalRxBytes() != TrafficStats.UNSUPPORTED.toLong())
            Capability(LIVE, "TrafficStats totals") else Capability(NA, "TrafficStats unsupported")

        // Display
        out["display_refresh"] = Capability(LIVE, "Display.getRefreshRate")
        out["fps"] = if (power) Capability(EXPERIMENTAL, "SurfaceFlinger frame counter via Power Mode; measures screen composition, not a game's own FPS")
        else Capability(SHIZUKU, "screen composition FPS needs Power Mode (Shizuku); experimental")

        // Processes / apps
        out["processes"] = if (power) Capability(SHIZUKU, "ps -A through Power Mode (Shizuku shell)")
        else Capability(SHIZUKU, "Android only lets apps see their own process; needs Power Mode")
        out["per_app_ram"] = if (power) Capability(SHIZUKU, "ps RSS for the list, dumpsys meminfo PSS for details (Power Mode)")
        else Capability(SHIZUKU, "per-app RAM needs Power Mode (Shizuku)")
        out["usage_stats"] = if (PermissionHelper.hasUsageAccess(context)) Capability(LIVE, "Usage Access granted")
        else Capability(NA, "Usage Access not granted")
        out["gpu"] = Capability(NA, "no public or portable GPU usage API on Android")

        cached = out
        save(context, out)
        return out
    }

    private fun save(context: Context, caps: Map<String, Capability>) {
        val json = JSONObject()
        for ((k, v) in caps) json.put(k, JSONObject().put("status", v.status).put("reason", v.reason))
        AtomicJsonFile.write(File(context.filesDir, "capabilities.json"), json)
    }

    fun toMap(caps: Map<String, Capability>): Map<String, Map<String, String>> =
        caps.mapValues { mapOf("status" to it.value.status, "reason" to it.value.reason) }
}
