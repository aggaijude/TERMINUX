package com.terminux.app.metrics

/**
 * One sample of every metric. Primitive fields only, reused between ticks, so sampling in the
 * HUD allocates nothing. Unavailable values are NaN (floats) or -1 (ints/longs); they become
 * `null` when sent to Flutter and `--` in the HUD. Never a guessed number (spec §0.1).
 */
class Snapshot(maxCores: Int) {
    var t = 0L

    // Memory
    var ramTotalMb = -1L
    var ramAvailMb = -1L
    var ramUsedPct = Float.NaN
    var lowMemory = false
    var memCachedMb = -1L
    var memBuffersMb = -1L
    var swapTotalMb = -1L
    var swapFreeMb = -1L

    // CPU
    val coresMhz = IntArray(maxCores)
    var coreCount = 0
    var cpuAvgMhz = Float.NaN
    var cpuMaxMhz = 0
    var cpuPct = Float.NaN
    val corePct = FloatArray(maxCores) { Float.NaN }
    /** True when Power Mode (Shizuku shell) supplied data for this sample. */
    var powerMode = false
    var uptimeMs = 0L
    var cpuTempC = Float.NaN

    // Battery / thermal
    var battTempC = Float.NaN
    var battLevel = -1
    var battCurrentMa = Float.NaN
    var battCurrentEstimated = false
    var battPlugged = -1
    var battHealth = -1
    var battVoltageMv = -1
    var thermalStatus = -1
    var thermalHeadroom = Float.NaN

    // Network
    var netRxBps = Float.NaN
    var netTxBps = Float.NaN

    // Display
    var refreshHz = Float.NaN
    var fps = Float.NaN

    /** Flat map for the EventChannel (spec §8). Allocates; main process only. */
    fun toMap(mask: Int): Map<String, Any?> {
        val m = HashMap<String, Any?>(40)
        m["t"] = t
        m["powerMode"] = powerMode
        m["uptimeMs"] = uptimeMs
        if (mask and Metric.RAM != 0) {
            m["ramTotalMb"] = ramTotalMb.orNull()
            m["ramAvailMb"] = ramAvailMb.orNull()
            m["ramUsedMb"] = if (ramTotalMb >= 0 && ramAvailMb >= 0) ramTotalMb - ramAvailMb else null
            m["ramUsedPct"] = ramUsedPct.orNull()
            m["lowMemory"] = lowMemory
        }
        if (mask and Metric.MEMINFO != 0) {
            m["memCachedMb"] = memCachedMb.orNull()
            m["memBuffersMb"] = memBuffersMb.orNull()
            m["swapTotalMb"] = swapTotalMb.orNull()
            m["swapFreeMb"] = swapFreeMb.orNull()
        }
        if (mask and Metric.CPU != 0) {
            m["coresMhz"] = if (coreCount > 0) coresMhz.copyOf(coreCount).toList() else null
            m["cpuAvgMhz"] = cpuAvgMhz.orNull()
            m["cpuMaxMhz"] = if (cpuMaxMhz > 0) cpuMaxMhz else null
            m["cpuPct"] = cpuPct.orNull()
            m["corePct"] = if (coreCount > 0 && !corePct[0].isNaN()) corePct.copyOf(coreCount).map { if (it.isNaN()) null else it.toDouble() } else null
        }
        if (mask and Metric.TEMP != 0) {
            m["cpuTempC"] = cpuTempC.orNull()
            m["thermalStatus"] = if (thermalStatus >= 0) thermalStatus else null
            m["thermalHeadroom"] = thermalHeadroom.orNull()
        }
        if (mask and (Metric.TEMP or Metric.BATTERY) != 0) {
            m["battTempC"] = battTempC.orNull()
        }
        if (mask and Metric.BATTERY != 0) {
            m["battLevel"] = if (battLevel >= 0) battLevel else null
            m["battCurrentMa"] = battCurrentMa.orNull()
            m["battCurrentEstimated"] = battCurrentEstimated
            m["battPlugged"] = if (battPlugged >= 0) battPlugged else null
            m["battHealth"] = if (battHealth >= 0) battHealth else null
            m["battVoltageMv"] = if (battVoltageMv >= 0) battVoltageMv else null
        }
        if (mask and Metric.NET != 0) {
            m["netRxBps"] = netRxBps.orNull()
            m["netTxBps"] = netTxBps.orNull()
        }
        if (mask and (Metric.DISPLAY or Metric.FPS) != 0) {
            m["refreshHz"] = refreshHz.orNull()
            m["fps"] = fps.orNull()
        }
        return m
    }

    private fun Float.orNull(): Double? = if (isNaN()) null else toDouble()
    private fun Long.orNull(): Long? = if (this < 0) null else this
}

/** Bit mask of metric groups to sample. */
object Metric {
    const val RAM = 1
    const val CPU = 2
    const val TEMP = 4
    const val FPS = 8
    const val NET = 16
    const val BATTERY = 32
    const val MEMINFO = 64
    const val DISPLAY = 128
    const val ALL = 255

    fun fromNames(names: Collection<*>?): Int {
        if (names == null) return ALL
        var m = 0
        for (n in names) m = m or when (n.toString().uppercase()) {
            "RAM" -> RAM
            "CPU" -> CPU
            "TEMP", "THERMAL" -> TEMP
            "FPS" -> FPS
            "NET", "NETWORK" -> NET
            "BATTERY" -> BATTERY
            "MEMINFO", "MEMORY" -> MEMINFO or RAM
            "DISPLAY" -> DISPLAY
            else -> 0
        }
        return m
    }
}
