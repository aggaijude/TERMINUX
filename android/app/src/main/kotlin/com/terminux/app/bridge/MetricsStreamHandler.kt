package com.terminux.app.bridge

import android.content.Context
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import com.terminux.app.metrics.Metric
import com.terminux.app.metrics.MetricsEngine
import com.terminux.app.shizuku.ShizukuManager
import io.flutter.plugin.common.EventChannel

/**
 * EventChannel `terminux/metrics` (spec §8). listen({intervalMs, include}) starts sampling on a
 * background HandlerThread; cancel stops it completely (thread quits).
 */
class MetricsStreamHandler(private val context: Context) : EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private var thread: HandlerThread? = null
    private var bg: Handler? = null
    private var engine: MetricsEngine? = null
    @Volatile private var sink: EventChannel.EventSink? = null
    @Volatile private var intervalMs = 1000L
    @Volatile private var mask = Metric.ALL
    private var holdsPower = false

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        stop()
        val args = arguments as? Map<*, *>
        intervalMs = ((args?.get("intervalMs") as? Number)?.toLong() ?: 1000L).coerceIn(250L, 10_000L)
        mask = Metric.fromNames(args?.get("include") as? List<*>)
        sink = events
        // Power Mode metrics (CPU %, per-core %, FPS) need the shell bound while streaming.
        if (ShizukuManager.isConnected) { ShizukuManager.acquire(); holdsPower = true }
        val t = HandlerThread("metrics-stream", Process.THREAD_PRIORITY_BACKGROUND).apply { start() }
        thread = t
        bg = Handler(t.looper).also { it.post(tick) }
    }

    override fun onCancel(arguments: Any?) = stop()

    private fun stop() {
        sink = null
        if (holdsPower) { ShizukuManager.release(); holdsPower = false }
        bg?.removeCallbacksAndMessages(null)
        thread?.quitSafely()
        thread = null
        bg = null
    }

    private val tick = object : Runnable {
        override fun run() {
            val s0 = sink ?: return
            val eng = engine ?: MetricsEngine(context).also {
                it.shellProvider = { ShizukuManager.shell }
                engine = it
            }
            val snap = eng.newSnapshot()
            eng.sample(mask, snap)
            val map = HashMap(snap.toMap(mask))
            map["cpuTempSource"] = eng.cpuTempSource
            map["fpsUnsupported"] = eng.fpsUnsupported
            main.post { if (sink === s0) s0.success(map) }
            bg?.postDelayed(this, intervalMs)
        }
    }
}
