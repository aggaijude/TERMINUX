package com.terminux.app.metrics

import android.content.Context
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import com.terminux.app.shell.IShellService
import java.io.File

/** Spec §6.4. Thermal status/headroom from PowerManager; CPU temp from thermal zones if readable. */
class ThermalSampler(context: Context) {
    private val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
    private var lastHeadroomAt = 0L
    private var headroom = Float.NaN

    /** Readable CPU-ish thermal zones found at startup (may be empty: SELinux often blocks them). */
    val cpuZones: List<Zone> = scanZones()
    private val zoneFiles = cpuZones.map { SysFile(it.tempPath) }

    /** Label of the zone that produced the last CPU temp, e.g. "cpu-zone:cpuss-0". */
    var cpuTempSource: String? = null
        private set

    fun sample(s: Snapshot) {
        s.thermalStatus = if (Build.VERSION.SDK_INT >= 29) pm.currentThermalStatus else -1
        if (Build.VERSION.SDK_INT >= 30) {
            val now = SystemClock.elapsedRealtime()
            // getThermalHeadroom must not be called more often than about once per 10 s.
            if (lastHeadroomAt == 0L || now - lastHeadroomAt >= 10_000) {
                lastHeadroomAt = now
                headroom = try { pm.getThermalHeadroom(10) } catch (_: Exception) { Float.NaN }
            }
            s.thermalHeadroom = if (headroom.isNaN() || headroom <= 0f) Float.NaN else headroom
        } else s.thermalHeadroom = Float.NaN
        s.cpuTempC = readCpuTemp()
    }

    private fun readCpuTemp(): Float {
        for (i in zoneFiles.indices) {
            val c = normalise(zoneFiles[i].readLong())
            if (!c.isNaN()) { cpuTempSource = cpuZones[i].label; return c }
        }
        cpuTempSource = null
        return Float.NaN
    }

    // ---- Power Mode fallback: zones the app can't read, read through the Shizuku shell ----
    private var shellZones: List<Zone>? = null

    /** Called when the app-uid read found nothing. Scans once via the shell, then reads per tick. */
    fun sampleShell(s: Snapshot, shell: IShellService) {
        val zones = shellZones ?: scanZonesShell(shell).also { shellZones = it }
        for (z in zones) {
            val raw = try { shell.readFile(z.tempPath)?.trim()?.toLongOrNull() } catch (_: Exception) { null }
            val c = normalise(raw ?: Long.MIN_VALUE)
            if (!c.isNaN()) { s.cpuTempC = c; cpuTempSource = z.label + " (shell)"; return }
        }
    }

    private fun scanZonesShell(shell: IShellService): List<Zone> {
        val out = ArrayList<Zone>()
        var misses = 0
        for (i in 0 until 120) {
            val base = "/sys/class/thermal/thermal_zone$i"
            val type = try { shell.readFile("$base/type")?.trim() } catch (_: Exception) { null }
            if (type == null) { if (++misses > 5) break else continue }
            misses = 0
            if (!CPU_ZONE.containsMatchIn(type)) continue
            val raw = try { shell.readFile("$base/temp")?.trim()?.toLongOrNull() } catch (_: Exception) { null }
            if (!normalise(raw ?: Long.MIN_VALUE).isNaN()) out.add(Zone(type, "$base/temp"))
            if (out.size >= 4) break
        }
        return out
    }

    data class Zone(val type: String, val tempPath: String) {
        val label get() = "cpu-zone:$type"
    }

    companion object {
        private val CPU_ZONE = Regex("cpu|tsens|soc|cpuss|mtktscpu|big|little|tz", RegexOption.IGNORE_CASE)

        /** Millidegrees above 1000; sanity range 15–120 °C. */
        fun normalise(raw: Long): Float {
            if (raw == Long.MIN_VALUE) return Float.NaN
            val c = if (raw > 1000 || raw < -1000) raw / 1000f else raw.toFloat()
            return if (c in 15f..120f) c else Float.NaN
        }

        /** Zones whose type looks like a CPU sensor and whose temp is actually readable by this uid. */
        fun scanZones(): List<Zone> {
            val out = ArrayList<Zone>()
            val dirs = File("/sys/class/thermal").listFiles { f -> f.name.startsWith("thermal_zone") } ?: return out
            for (d in dirs.sortedBy { it.name.removePrefix("thermal_zone").toIntOrNull() ?: 0 }) {
                val type = SysFile.readText("${d.path}/type")?.trim() ?: continue
                if (!CPU_ZONE.containsMatchIn(type)) continue
                val path = "${d.path}/temp"
                val f = SysFile(path)
                val v = normalise(f.readLong())
                f.close()
                if (!v.isNaN()) out.add(Zone(type, path))
                if (out.size >= 4) break
            }
            return out
        }

        /** All zone types matching the CPU pattern, readable or not (for the capability reason). */
        fun matchingZoneCount(): Int {
            val dirs = File("/sys/class/thermal").listFiles { f -> f.name.startsWith("thermal_zone") } ?: return 0
            return dirs.count { CPU_ZONE.containsMatchIn(SysFile.readText("${it.path}/type")?.trim() ?: "") }
        }
    }
}
