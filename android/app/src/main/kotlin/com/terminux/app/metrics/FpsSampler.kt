package com.terminux.app.metrics

import android.os.SystemClock
import com.terminux.app.shell.IShellService

/**
 * Spec §7.3 (EXPERIMENTAL). Screen composition FPS = Δframes / Δseconds from SurfaceFlinger's
 * frame counter (via the Shizuku shell). Drops toward 0 when nothing on screen changes.
 * If the counter is unsupported, FPS stays unavailable for this device. Never estimated.
 */
class FpsSampler {
    private var lastCount = -1
    private var lastAt = 0L
    var unsupported = false
        private set

    fun sample(shell: IShellService?, refreshHz: Float): Float {
        if (shell == null || unsupported) { lastCount = -1; return Float.NaN }
        val count = try { shell.sfFrameCount() } catch (_: Exception) { -1 }
        if (count < 0) { unsupported = true; return Float.NaN }
        val now = SystemClock.elapsedRealtime()
        val prev = lastCount
        val dt = (now - lastAt) / 1000f
        lastCount = count; lastAt = now
        if (prev < 0 || dt <= 0.1f || count < prev) return Float.NaN
        val fps = (count - prev) / dt
        // Clamp spikes to the refresh rate.
        return if (!refreshHz.isNaN() && refreshHz > 0) fps.coerceAtMost(refreshHz) else fps
    }
}
