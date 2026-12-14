package com.terminux.app.metrics

import java.io.RandomAccessFile

/**
 * Spec §6.3. CPU usage from /proc/stat: usage = 1 - Δ(idle+iowait)/Δtotal, for the total line
 * and per core. Since Android 8 /proc/stat is normally blocked for apps, so Basic mode reports
 * unavailable; Power Mode feeds [sampleText] with the text read through the Shizuku shell.
 * The first sample always returns NaN (no previous values yet). Never estimated.
 */
class CpuUsageSampler(maxCores: Int = 16) {
    private var raf: RandomAccessFile? = null
    private var blocked = false
    private val buf = ByteArray(2048)

    // index 0 = total, 1..n = cpu0..cpuN-1
    private val prevIdle = LongArray(maxCores + 1) { -1 }
    private val prevTotal = LongArray(maxCores + 1) { -1 }
    /** Per-core usage % from the last sample (NaN = unknown/offline). */
    val corePct = FloatArray(maxCores) { Float.NaN }
    var coreCount = 0
        private set

    /** True once a direct read of /proc/stat has failed on this device. */
    val isBlocked get() = blocked

    fun sampleDirect(): Float {
        if (blocked) return Float.NaN
        return try {
            val f = raf ?: RandomAccessFile("/proc/stat", "r").also { raf = it }
            f.seek(0)
            val n = f.read(buf, 0, buf.size)
            if (n <= 0) { blocked = true; Float.NaN } else parse(n) { buf[it].toInt().toChar() }
        } catch (_: Exception) {
            blocked = true
            try { raf?.close() } catch (_: Exception) {}
            raf = null
            Float.NaN
        }
    }

    /** Power Mode: parse the cpu lines returned by ShellService.readProcStat(). */
    fun sampleText(text: String?): Float {
        if (text.isNullOrEmpty()) return Float.NaN
        return parse(text.length) { text[it] }
    }

    /** Parses all "cpu…" lines. Returns total usage %, fills [corePct]. */
    private inline fun parse(n: Int, at: (Int) -> Char): Float {
        var i = 0
        var total = Float.NaN
        var cores = 0
        while (i < n) {
            // line must start with "cpu"
            if (i + 3 > n || at(i) != 'c' || at(i + 1) != 'p' || at(i + 2) != 'u') break
            i += 3
            var slot = 0
            if (i < n && at(i) != ' ') {
                var core = 0
                while (i < n && at(i) in '0'..'9') { core = core * 10 + (at(i) - '0'); i++ }
                slot = core + 1
            }
            var field = 0
            var sum = 0L
            var idle = 0L
            while (i < n && at(i) != '\n' && field < 8) {
                while (i < n && at(i) == ' ') i++
                var v = 0L
                var digits = 0
                while (i < n && at(i) in '0'..'9') { v = v * 10 + (at(i) - '0'); i++; digits++ }
                if (digits == 0) break
                sum += v
                if (field == 3 || field == 4) idle += v
                field++
            }
            while (i < n && at(i) != '\n') i++
            i++
            if (field < 4 || slot >= prevTotal.size) continue
            val dT = sum - prevTotal[slot]
            val dI = idle - prevIdle[slot]
            val first = prevTotal[slot] < 0
            prevTotal[slot] = sum; prevIdle[slot] = idle
            val pct = if (first || dT <= 0) Float.NaN else ((1.0 - dI.toDouble() / dT) * 100.0).toFloat().coerceIn(0f, 100f)
            if (slot == 0) total = pct else {
                corePct[slot - 1] = pct
                if (slot > cores) cores = slot
            }
        }
        coreCount = cores
        return total
    }
}
