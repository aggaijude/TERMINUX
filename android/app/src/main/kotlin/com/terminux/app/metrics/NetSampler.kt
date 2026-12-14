package com.terminux.app.metrics

import android.net.TrafficStats
import android.os.SystemClock

/** Spec §6.5. Device-wide network throughput from TrafficStats deltas. First sample is NaN. */
class NetSampler {
    private var lastRx = -1L
    private var lastTx = -1L
    private var lastAt = 0L

    fun sample(s: Snapshot) {
        val rx = TrafficStats.getTotalRxBytes()
        val tx = TrafficStats.getTotalTxBytes()
        val now = SystemClock.elapsedRealtime()
        if (rx == TrafficStats.UNSUPPORTED.toLong() || tx == TrafficStats.UNSUPPORTED.toLong()) {
            s.netRxBps = Float.NaN; s.netTxBps = Float.NaN
            lastRx = -1; return
        }
        val dt = (now - lastAt) / 1000f
        if (lastRx >= 0 && dt > 0.05f && rx >= lastRx && tx >= lastTx) {
            s.netRxBps = (rx - lastRx) / dt
            s.netTxBps = (tx - lastTx) / dt
        } else {
            s.netRxBps = Float.NaN; s.netTxBps = Float.NaN
        }
        lastRx = rx; lastTx = tx; lastAt = now
    }
}
