package com.terminux.app.hud

import android.animation.ValueAnimator
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Point
import android.os.Build
import android.os.Debug
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.os.SystemClock
import android.provider.Settings
import android.system.Os
import android.system.OsConstants
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import com.terminux.app.MainActivity
import com.terminux.app.metrics.Metric
import com.terminux.app.metrics.MetricsEngine
import com.terminux.app.metrics.Snapshot
import com.terminux.app.shizuku.ShizukuManager
import com.terminux.app.system.PermissionHelper
import java.io.RandomAccessFile
import kotlin.math.roundToInt

/**
 * Spec §5. Runs in its own `:hud` process as a foreground service.
 * - Survives the Recents swipe (separate process, stopWithTask=false, onTaskRemoved does nothing).
 * - Stops only on ACTION_STOP, which only the in-app toggle sends.
 * - START_STICKY: after a system kill it re-reads `enabled` and re-attaches.
 * - Screen off: no ticks, no wakeups.
 */
class HudService : Service() {

    companion object {
        const val ACTION_START = "com.terminux.app.hud.START"
        const val ACTION_RELOAD = "com.terminux.app.hud.RELOAD"
        const val ACTION_STOP = "com.terminux.app.hud.STOP"
        private const val HEARTBEAT_MS = 10_000L

        fun intent(c: Context, action: String): Intent =
            Intent(c, HudService::class.java).setAction(action).setPackage(c.packageName)
    }

    private lateinit var wm: WindowManager
    private var view: HudView? = null
    private var lp: WindowManager.LayoutParams? = null
    private val main = Handler(Looper.getMainLooper())
    private var worker: HandlerThread? = null
    private var bg: Handler? = null
    private var engine: MetricsEngine? = null
    @Volatile private var config = HudConfig.DEFAULT
    @Volatile private var mask = 0
    @Volatile private var screenOn = true
    @Volatile private var ticking = false
    private var snaps: Array<Snapshot>? = null
    private var snapIdx = 0
    @Volatile private var latest: Snapshot? = null
    private var lastHeartbeat = 0L
    private var screenW = 0
    private var screenH = 0
    // Safe vertical band: below the status bar, above the navigation bar. The status bar window
    // sits above app overlays, so a HUD under it can't be touched (touches pull the shade down).
    private var topInset = 0
    private var bottomInset = 0
    private var dragStartX = 0
    private var dragStartY = 0
    private var snapAnim: ValueAnimator? = null
    private var dragging = false
    private var foreground = false
    private var holdsPower = false

    // ------------------------------------------------------------------ lifecycle

    override fun onCreate() {
        super.onCreate()
        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        screenOn = (getSystemService(POWER_SERVICE) as PowerManager).isInteractive
        val f = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
        }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(screenReceiver, f, RECEIVER_NOT_EXPORTED)
        else registerReceiver(screenReceiver, f)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                teardown()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_RELOAD -> {
                if (view == null) return startHud()
                ensureForeground()
                config = HudStore.loadConfig(this)
                applyConfig()
            }
            else -> return startHud() // ACTION_START, or a null intent after a sticky restart
        }
        return START_STICKY
    }

    private fun startHud(): Int {
        ensureForeground()
        if (!HudStore.isEnabled(this) || !Settings.canDrawOverlays(this)) {
            if (HudStore.isEnabled(this)) HudNotification.postOverlayRevoked(this)
            teardown()
            stopSelf()
            return START_NOT_STICKY
        }
        config = HudStore.loadConfig(this)
        attachOverlayIfNeeded()
        applyConfig()
        startTicking()
        return START_STICKY
    }

    private fun ensureForeground() {
        if (foreground) return
        val n = HudNotification.build(this)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(HudNotification.ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(HudNotification.ID, n)
        }
        foreground = true
    }

    /** Intentionally empty: the HUD survives the Recents swipe. */
    override fun onTaskRemoved(rootIntent: Intent?) {}

    override fun onDestroy() {
        try { unregisterReceiver(screenReceiver) } catch (_: Exception) {}
        teardown()
        worker?.quitSafely()
        worker = null; bg = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun teardown() {
        if (holdsPower) { ShizukuManager.release(); holdsPower = false }
        ticking = false
        bg?.removeCallbacksAndMessages(null)
        main.removeCallbacksAndMessages(null)
        snapAnim?.cancel()
        view?.let { try { wm.removeView(it) } catch (_: Exception) {} }
        view = null
        lp = null
    }

    // ------------------------------------------------------------------ overlay

    private fun attachOverlayIfNeeded() {
        if (view != null) return
        val v = HudView(this, viewCallbacks)
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                    WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            title = "TERMINUX HUD"
        }
        // When the HUD's own size changes (menu, collapse, layout), keep it where it is: only clamp
        // it on-screen, and keep it flush with the right edge if it was snapped there. Re-applying
        // the saved fractions here would make it jump back mid-drag.
        v.addOnLayoutChangeListener { _, l, t, r, b, ol, ot, or_, ob ->
            val oldW = or_ - ol
            if (r - l != oldW || b - t != ob - ot) {
                if (oldW == 0) positionFromFractions() else keepInBounds(oldW)
            }
        }
        try {
            wm.addView(v, params)
            view = v
            lp = params
        } catch (_: Exception) {
            // Permission revoked between the check and the add.
            HudNotification.postOverlayRevoked(this)
            stopSelf()
        }
    }

    private fun applyConfig() {
        val v = view ?: return
        val p = lp ?: return
        val c = config
        mask = maskFor(c)
        updatePowerBinding(c)
        readScreenSize()
        v.setMaxWidth(screenW)
        v.applyConfig(c)
        // Opacity is capped at 0.8: Android 12+ only passes touches through overlays with alpha ≤ 0.8.
        p.alpha = c.opacity.coerceIn(0.3f, 0.8f)
        p.flags = if (c.locked) p.flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        else p.flags and WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE.inv()
        positionFromFractions()
        latest?.let { v.update(it) }
        // Restart the tick so a new interval/metric set takes effect immediately.
        if (ticking) { bg?.removeCallbacks(tick); bg?.post(tick) }
    }

    /**
     * Spec §7.2: bind the Shizuku shell in :hud only when a selected metric needs Power Mode
     * (CPU % or FPS), and only if Shizuku is installed. Without it the HUD shows Basic metrics.
     */
    private fun updatePowerBinding(c: HudConfig) {
        val wants = (HudMetric.CPU in c.metrics || HudMetric.FPS in c.metrics) && PermissionHelper.shizukuInstalled(this)
        if (wants && !holdsPower) {
            ShizukuManager.init(this, nonProviderProcess = true)
            ShizukuManager.acquire()
            holdsPower = true
        } else if (!wants && holdsPower) {
            ShizukuManager.release()
            holdsPower = false
        }
    }

    private fun maskFor(c: HudConfig): Int {
        var m = 0
        for (id in c.metrics) m = m or when (id) {
            HudMetric.RAM -> Metric.RAM
            HudMetric.CPU -> Metric.CPU
            HudMetric.TEMP -> Metric.TEMP
            HudMetric.FPS -> Metric.FPS
            HudMetric.NET -> Metric.NET
            HudMetric.BATTERY -> Metric.BATTERY
            else -> 0
        }
        return m
    }

    private fun readScreenSize() {
        if (Build.VERSION.SDK_INT >= 30) {
            val m = wm.currentWindowMetrics
            screenW = m.bounds.width(); screenH = m.bounds.height()
            val ins = m.windowInsets.getInsetsIgnoringVisibility(
                android.view.WindowInsets.Type.statusBars() or android.view.WindowInsets.Type.displayCutout())
            val nav = m.windowInsets.getInsetsIgnoringVisibility(android.view.WindowInsets.Type.navigationBars())
            topInset = ins.top
            bottomInset = nav.bottom
        } else {
            val pt = Point()
            @Suppress("DEPRECATION") wm.defaultDisplay.getRealSize(pt)
            screenW = pt.x; screenH = pt.y
            val id = resources.getIdentifier("status_bar_height", "dimen", "android")
            topInset = if (id > 0) resources.getDimensionPixelSize(id) else 0
            bottomInset = 0
        }
    }

    private fun minY() = topInset
    private fun maxY(h: Int) = (screenH - bottomInset - h).coerceAtLeast(topInset)

    /** Places the HUD from its saved fractions, clamped inside the screen. */
    private fun positionFromFractions() {
        val v = view ?: return
        val p = lp ?: return
        val w = if (v.width > 0) v.width else v.measuredWidth
        val h = if (v.height > 0) v.height else v.measuredHeight
        val rangeX = (screenW - w).coerceAtLeast(0)
        val rangeY = maxY(h) - minY()
        p.x = (config.posXFrac * rangeX).roundToInt().coerceIn(0, rangeX)
        p.y = minY() + (config.posYFrac * rangeY).roundToInt().coerceIn(0, rangeY)
        try { wm.updateViewLayout(v, p) } catch (_: Exception) {}
    }

    private fun keepInBounds(oldW: Int) {
        val v = view ?: return
        val p = lp ?: return
        if (dragging) return
        val wasRight = oldW > 0 && p.x > 0 && p.x >= screenW - oldW - 2
        val maxX = (screenW - v.width).coerceAtLeast(0)
        p.x = if (wasRight) maxX else p.x.coerceIn(0, maxX)
        p.y = p.y.coerceIn(minY(), maxY(v.height))
        try { wm.updateViewLayout(v, p) } catch (_: Exception) {}
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Rotation, fold, split screen: recompute bounds and clamp.
        readScreenSize()
        view?.setMaxWidth(screenW)
        positionFromFractions()
    }

    private val viewCallbacks = object : HudView.Callbacks {
        override fun onDragStart() {
            snapAnim?.cancel()
            dragging = true
            dragStartX = lp?.x ?: 0
            dragStartY = lp?.y ?: 0
        }

        override fun onDragBy(dx: Int, dy: Int) {
            val v = view ?: return
            val p = lp ?: return
            p.x = (dragStartX + dx).coerceIn(0, (screenW - v.width).coerceAtLeast(0))
            p.y = (dragStartY + dy).coerceIn(minY(), maxY(v.height))
            try { wm.updateViewLayout(v, p) } catch (_: Exception) {}
        }

        override fun onDragEnd() {
            dragging = false
            val v = view ?: return
            val p = lp ?: return
            if (config.snapToEdge) {
                val maxX = (screenW - v.width).coerceAtLeast(0)
                val target = if (p.x + v.width / 2 < screenW / 2) 0 else maxX
                snapAnim?.cancel()
                snapAnim = ValueAnimator.ofInt(p.x, target).apply {
                    duration = 150
                    interpolator = DecelerateInterpolator()
                    addUpdateListener {
                        val vv = view ?: return@addUpdateListener
                        val pp = lp ?: return@addUpdateListener
                        pp.x = it.animatedValue as Int
                        try { wm.updateViewLayout(vv, pp) } catch (_: Exception) {}
                    }
                    addListener(object : android.animation.AnimatorListenerAdapter() {
                        override fun onAnimationEnd(animation: android.animation.Animator) { savePosition() }
                    })
                    start()
                }
            } else savePosition()
        }

        override fun onToggleCollapse() {
            config = config.copy(collapsed = !config.collapsed)
            view?.applyConfig(config)
            latest?.let { view?.update(it) }
            savePosition()
        }

        override fun onOpenApp() {
            startActivity(Intent(this@HudService, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
        }
    }

    private fun savePosition() {
        val v = view ?: return
        val p = lp ?: return
        val rangeX = (screenW - v.width).coerceAtLeast(1)
        val rangeY = (maxY(v.height) - minY()).coerceAtLeast(1)
        val fx = (p.x.toFloat() / rangeX).coerceIn(0f, 1f)
        val fy = ((p.y - minY()).toFloat() / rangeY).coerceIn(0f, 1f)
        config = config.copy(posXFrac = fx, posYFrac = fy)
        val collapsed = config.collapsed
        bg?.post { HudStore.savePosition(this, fx, fy, collapsed) }
    }

    // ------------------------------------------------------------------ sampling

    private fun startTicking() {
        if (worker == null) {
            worker = HandlerThread("hud-sampler", Process.THREAD_PRIORITY_BACKGROUND).apply { start() }
            bg = Handler(worker!!.looper)
        }
        if (ticking) return
        ticking = true
        if (screenOn) bg?.post(tick)
    }

    private val pushToView = Runnable { latest?.let { view?.update(it) } }

    private val tick = object : Runnable {
        override fun run() {
            if (!screenOn || !ticking) return
            val eng = engine ?: MetricsEngine(this@HudService).also {
                it.shellProvider = { if (holdsPower) ShizukuManager.shell else null }
                engine = it
                snaps = arrayOf(it.newSnapshot(), it.newSnapshot())
            }
            val pair = snaps!!
            // Double buffer: the main thread reads `latest` while we fill the other one.
            val s = pair[snapIdx]
            snapIdx = snapIdx xor 1
            eng.sample(mask, s)
            latest = s
            main.post(pushToView)
            val now = SystemClock.elapsedRealtime()
            if (now - lastHeartbeat >= HEARTBEAT_MS) {
                lastHeartbeat = now
                heartbeat(s)
            }
            bg?.postDelayed(this, config.intervalMs)
        }
    }

    // own-process CPU% for the footprint card
    private var lastCpuTicks = -1L
    private var lastCpuAt = 0L
    private val clkTck: Long by lazy { try { Os.sysconf(OsConstants._SC_CLK_TCK) } catch (_: Exception) { 100L } }

    private fun heartbeat(s: Snapshot) {
        if (!Settings.canDrawOverlays(this)) {
            // Overlay permission revoked: explain and stop. `enabled` stays true so the app shows a banner.
            HudNotification.postOverlayRevoked(this)
            main.post { teardown(); stopSelf() }
            return
        }
        val pssKb = try { (Debug.getPss()).toInt() } catch (_: Exception) { 0 }
        val cpu = ownCpuPct()
        HudStore.writeStatus(this, pssKb, cpu, holdsPower && ShizukuManager.shell != null)
        HudNotification.update(this, notificationText(s))
    }

    private fun ownCpuPct(): Float {
        val ticks = try {
            val txt = RandomAccessFile("/proc/self/stat", "r").use { it.readLine() } ?: return Float.NaN
            val f = txt.substring(txt.lastIndexOf(')') + 2).split(' ')
            // after "pid (comm) ": index 0 = state, utime = 11, stime = 12
            f[11].toLong() + f[12].toLong()
        } catch (_: Exception) { return Float.NaN }
        val now = SystemClock.elapsedRealtime()
        val prev = lastCpuTicks
        val prevAt = lastCpuAt
        lastCpuTicks = ticks; lastCpuAt = now
        if (prev < 0 || now <= prevAt) return Float.NaN
        val cpuMs = (ticks - prev) * 1000f / clkTck
        return cpuMs / (now - prevAt) * 100f
    }

    private fun notificationText(s: Snapshot): String {
        val sb = StringBuilder()
        for (id in config.metrics) {
            val part = when (id) {
                HudMetric.RAM -> if (s.ramUsedPct.isNaN()) "RAM --" else "RAM ${s.ramUsedPct.toInt()}%"
                HudMetric.CPU -> when {
                    !s.cpuPct.isNaN() -> "CPU ${s.cpuPct.toInt()}%"
                    !s.cpuAvgMhz.isNaN() -> "CPU " + String.format(java.util.Locale.US, "%.1fGHz", s.cpuAvgMhz / 1000f)
                    else -> "CPU --"
                }
                HudMetric.TEMP -> {
                    val t = if (!s.cpuTempC.isNaN()) s.cpuTempC else s.battTempC
                    if (t.isNaN()) "--°C" else "${t.roundToInt()}°C"
                }
                HudMetric.FPS -> if (s.fps.isNaN()) "FPS --" else "${s.fps.roundToInt()}FPS"
                HudMetric.NET -> if (s.netRxBps.isNaN()) "NET --" else "↓${(s.netRxBps / 1024).roundToInt()}K/s"
                HudMetric.BATTERY -> if (s.battLevel < 0) "BAT --" else "BAT ${s.battLevel}%"
                else -> null
            } ?: continue
            if (sb.isNotEmpty()) sb.append(" · ")
            sb.append(part)
        }
        val iv = config.intervalMs
        sb.append(" · ").append(if (iv < 1000) "${iv}ms" else "${iv / 1000}s").append(" tick")
        return sb.toString()
    }

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                Intent.ACTION_SCREEN_OFF -> {
                    screenOn = false
                    bg?.removeCallbacks(tick) // zero ticks, zero wakeups while the screen is off
                }
                Intent.ACTION_SCREEN_ON -> {
                    screenOn = true
                    if (ticking) { bg?.removeCallbacks(tick); bg?.post(tick) }
                }
            }
        }
    }
}
