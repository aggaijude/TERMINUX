package com.terminux.app.metrics

import android.app.ActivityManager
import android.content.Context
import java.io.RandomAccessFile

/** Spec §6.1. RAM via ActivityManager (always LIVE); composition via /proc/meminfo if readable. */
class MemorySampler(context: Context) {
    private val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
    private val info = ActivityManager.MemoryInfo()

    fun sample(s: Snapshot) {
        am.getMemoryInfo(info)
        val total = info.totalMem
        val avail = info.availMem
        if (total > 0) {
            s.ramTotalMb = total / MB
            s.ramAvailMb = avail / MB
            s.ramUsedPct = ((total - avail).toDouble() / total * 100.0).toFloat()
        } else {
            s.ramTotalMb = -1; s.ramAvailMb = -1; s.ramUsedPct = Float.NaN
        }
        s.lowMemory = info.lowMemory
    }

    private var meminfo: RandomAccessFile? = null
    private var meminfoBroken = false
    private val buf = ByteArray(4096)

    /** Parses MemTotal/MemAvailable/Cached/Buffers/SwapTotal/SwapFree (kB) without allocation. */
    fun sampleMeminfo(s: Snapshot) {
        s.memCachedMb = -1; s.memBuffersMb = -1; s.swapTotalMb = -1; s.swapFreeMb = -1
        if (meminfoBroken) return
        try {
            val f = meminfo ?: RandomAccessFile("/proc/meminfo", "r").also { meminfo = it }
            f.seek(0)
            val n = f.read(buf, 0, buf.size)
            if (n <= 0) return
            var i = 0
            while (i < n) {
                val lineStart = i
                while (i < n && buf[i] != ':'.code.toByte() && buf[i] != '\n'.code.toByte()) i++
                val keyEnd = i
                // skip ':' and spaces
                while (i < n && (buf[i] == ':'.code.toByte() || buf[i] == ' '.code.toByte())) i++
                var v = 0L
                while (i < n) {
                    val c = buf[i].toInt() - '0'.code
                    if (c < 0 || c > 9) break
                    v = v * 10 + c; i++
                }
                while (i < n && buf[i] != '\n'.code.toByte()) i++
                i++
                val mb = v / 1024
                when {
                    keyIs(lineStart, keyEnd, "Cached") -> s.memCachedMb = mb
                    keyIs(lineStart, keyEnd, "Buffers") -> s.memBuffersMb = mb
                    keyIs(lineStart, keyEnd, "SwapTotal") -> s.swapTotalMb = mb
                    keyIs(lineStart, keyEnd, "SwapFree") -> s.swapFreeMb = mb
                }
            }
        } catch (_: Exception) {
            meminfoBroken = true
            try { meminfo?.close() } catch (_: Exception) {}
            meminfo = null
        }
    }

    private fun keyIs(start: Int, end: Int, key: String): Boolean {
        if (end - start != key.length) return false
        for (k in key.indices) if (buf[start + k].toInt() != key[k].code) return false
        return true
    }

    companion object {
        private const val MB = 1024L * 1024L
    }
}
