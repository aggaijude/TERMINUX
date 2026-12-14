package com.terminux.app.metrics

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager

/** Spec §6.4/§6.5. Battery temp/level/plug/health from the sticky intent; current from BatteryManager. */
class BatterySampler(private val context: Context) {
    private val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
    private val bm = context.getSystemService(Context.BATTERY_SERVICE) as BatteryManager

    private var lastIntentAt = 0L
    private var cached: Intent? = null

    fun sample(s: Snapshot, withCurrent: Boolean) {
        // The sticky battery broadcast is a binder round-trip and the system only refreshes it
        // every few seconds, so re-read it at most every 5 s.
        val now = android.os.SystemClock.elapsedRealtime()
        if (cached == null || now - lastIntentAt >= INTENT_REFRESH_MS) {
            cached = try { context.registerReceiver(null, filter) } catch (_: Exception) { null }
            lastIntentAt = now
        }
        val i: Intent? = cached
        if (i == null) {
            s.battTempC = Float.NaN; s.battLevel = -1; s.battPlugged = -1; s.battHealth = -1; s.battVoltageMv = -1
        } else {
            val t = i.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
            s.battTempC = if (t == Int.MIN_VALUE || t <= 0) Float.NaN else t / 10f
            val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
            val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
            s.battLevel = if (level >= 0 && scale > 0) level * 100 / scale else -1
            s.battPlugged = i.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1)
            s.battHealth = i.getIntExtra(BatteryManager.EXTRA_HEALTH, -1)
            val v = i.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1)
            s.battVoltageMv = if (v > 0) v else -1
        }
        if (withCurrent) sampleCurrent(s) else { s.battCurrentMa = Float.NaN; s.battCurrentEstimated = false }
    }

    companion object {
        private const val INTENT_REFRESH_MS = 5_000L
    }

    private fun sampleCurrent(s: Snapshot) {
        val raw = bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
        if (raw == Int.MIN_VALUE || raw == 0) {
            s.battCurrentMa = Float.NaN; s.battCurrentEstimated = false; return
        }
        // Documented unit is µA, but some vendors report mA. Values under 10 000 in magnitude
        // are almost certainly mA; we use them as-is and flag the reading as ESTIMATED.
        val abs = kotlin.math.abs(raw)
        if (abs < 10_000) {
            s.battCurrentMa = raw.toFloat(); s.battCurrentEstimated = true
        } else if (abs <= 20_000_000) {
            s.battCurrentMa = raw / 1000f; s.battCurrentEstimated = false
        } else {
            s.battCurrentMa = Float.NaN; s.battCurrentEstimated = false
        }
    }
}
