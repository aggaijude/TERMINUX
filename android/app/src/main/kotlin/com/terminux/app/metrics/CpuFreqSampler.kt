package com.terminux.app.metrics

import android.os.Build
import java.io.File

/** Spec §6.2. Per-core current frequency from cpufreq sysfs; offline cores read 0 (`OFF`). */
class CpuFreqSampler {
    val coreCount: Int = discoverCores()
    /** Max frequency per core in MHz (0 if unknown). Read once. */
    val maxMhz = IntArray(coreCount) { core ->
        val v = SysFile("/sys/devices/system/cpu/cpu$core/cpufreq/cpuinfo_max_freq").let { f ->
            f.readLong().also { f.close() }
        }
        if (v > 0) (v / 1000).toInt() else 0
    }
    private val topMhz = maxMhz.maxOrNull() ?: 0
    private val cur = Array(coreCount) { SysFile("/sys/devices/system/cpu/cpu$it/cpufreq/scaling_cur_freq") }

    /** Fills [s] and returns true if at least one core was readable. */
    fun sample(s: Snapshot): Boolean {
        var sum = 0L
        var online = 0
        val n = minOf(coreCount, s.coresMhz.size)
        for (i in 0 until n) {
            val khz = cur[i].readLong()
            val mhz = if (khz > 0) (khz / 1000).toInt() else 0
            s.coresMhz[i] = mhz
            if (mhz > 0) { sum += mhz; online++ }
        }
        s.coreCount = n
        s.cpuMaxMhz = topMhz
        s.cpuAvgMhz = if (online > 0) sum.toFloat() / online else Float.NaN
        return online > 0
    }

    /** Clusters grouped by max frequency: list of (maxMhz, coreCount), slowest first. */
    fun clusters(): List<Pair<Int, Int>> =
        maxMhz.toList().groupingBy { it }.eachCount().toSortedMap().map { it.key to it.value }

    companion object {
        fun discoverCores(): Int {
            // "0-7" or "0-3,4-7"
            val txt = SysFile.readText("/sys/devices/system/cpu/possible")?.trim()
            if (txt != null) {
                var max = -1
                for (part in txt.split(',')) {
                    val hi = part.substringAfter('-', part).trim().toIntOrNull() ?: continue
                    if (hi > max) max = hi
                }
                if (max >= 0) return max + 1
            }
            return Runtime.getRuntime().availableProcessors()
        }

        fun socModel(): String {
            if (Build.VERSION.SDK_INT >= 31) {
                val m = Build.SOC_MODEL
                if (!m.isNullOrBlank() && m != Build.UNKNOWN) {
                    val mfr = Build.SOC_MANUFACTURER
                    return if (!mfr.isNullOrBlank() && mfr != Build.UNKNOWN) "$mfr $m" else m
                }
            }
            SysFile.readText("/proc/cpuinfo")?.lineSequence()?.forEach { line ->
                if (line.startsWith("Hardware")) return line.substringAfter(':').trim()
            }
            return Build.HARDWARE ?: "unknown"
        }

        fun exists(path: String) = File(path).exists()
    }
}
