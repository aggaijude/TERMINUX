package com.terminux.app.metrics

import java.io.RandomAccessFile

/**
 * A cached handle to a small sysfs/procfs file holding one integer. Re-reads by seeking to 0,
 * parses digits from a reused buffer: no allocation per read.
 */
class SysFile(private val path: String) {
    private var raf: RandomAccessFile? = null
    private var failures = 0
    private var skip = 0
    private val buf = ByteArray(32)

    /** Returns the parsed value or [Long.MIN_VALUE] if the file can't be read right now. */
    fun readLong(): Long {
        if (skip > 0) { skip--; return Long.MIN_VALUE }
        try {
            val f = raf ?: RandomAccessFile(path, "r").also { raf = it }
            f.seek(0)
            val n = f.read(buf, 0, buf.size)
            if (n <= 0) return fail()
            var i = 0
            while (i < n && (buf[i] == ' '.code.toByte() || buf[i] == '\t'.code.toByte())) i++
            var neg = false
            if (i < n && buf[i] == '-'.code.toByte()) { neg = true; i++ }
            var v = 0L
            var digits = 0
            while (i < n) {
                val c = buf[i].toInt() - '0'.code
                if (c < 0 || c > 9) break
                v = v * 10 + c; digits++; i++
            }
            if (digits == 0) return fail()
            failures = 0
            return if (neg) -v else v
        } catch (_: Exception) {
            close()
            return fail()
        }
    }

    private fun fail(): Long {
        // Back off on repeated failures (e.g. an offline core) so we don't reopen every tick.
        failures++
        if (failures >= 2) skip = 10
        return Long.MIN_VALUE
    }

    fun close() {
        try { raf?.close() } catch (_: Exception) {}
        raf = null
    }

    companion object {
        /** One-shot read, for probing. Allocates. */
        fun readText(path: String): String? = try {
            java.io.File(path).readText()
        } catch (_: Exception) {
            null
        }
    }
}
