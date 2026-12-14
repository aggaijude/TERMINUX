package com.terminux.app.metrics

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.SystemClock
import android.view.Display
import com.terminux.app.shell.IShellService

/**
 * Owns one instance of each sampler for its process. Samplers are created lazily on first use,
 * so the HUD only pays for the metrics the user selected.
 */
class MetricsEngine(private val context: Context) {
    private var mem: MemorySampler? = null
    private var freq: CpuFreqSampler? = null
    private val usage = CpuUsageSampler(CpuFreqSampler.discoverCores())
    private val fpsSampler = FpsSampler()
    private var batt: BatterySampler? = null
    private var thermal: ThermalSampler? = null
    private var net: NetSampler? = null
    private val dm = context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager

    val maxCores: Int = CpuFreqSampler.discoverCores()

    /** Supplies the Shizuku shell when Power Mode is bound; null in Basic mode. */
    var shellProvider: () -> IShellService? = { null }

    val fpsUnsupported get() = fpsSampler.unsupported

    fun newSnapshot() = Snapshot(maxCores)

    val cpuTempSource: String? get() = thermal?.cpuTempSource

    fun sample(mask: Int, s: Snapshot) {
        s.t = System.currentTimeMillis()
        s.uptimeMs = SystemClock.elapsedRealtime()
        val shell = shellProvider()
        s.powerMode = shell != null
        if (mask and (Metric.RAM or Metric.MEMINFO) != 0) {
            val m = mem ?: MemorySampler(context).also { mem = it }
            m.sample(s)
            if (mask and Metric.MEMINFO != 0) m.sampleMeminfo(s)
        }
        if (mask and Metric.CPU != 0) {
            (freq ?: CpuFreqSampler().also { freq = it }).sample(s)
            s.cpuPct = usage.sampleDirect() // NaN in Basic mode on Android 8+ (blocked)
            if (usage.isBlocked && shell != null) {
                s.cpuPct = try { usage.sampleText(shell.readProcStat()) } catch (_: Exception) { Float.NaN }
            }
            if (usage.isBlocked && shell == null) s.corePct.fill(Float.NaN)
            else System.arraycopy(usage.corePct, 0, s.corePct, 0, minOf(s.corePct.size, usage.corePct.size))
        }
        if (mask and (Metric.TEMP or Metric.BATTERY) != 0) {
            (batt ?: BatterySampler(context).also { batt = it }).sample(s, mask and Metric.BATTERY != 0)
        }
        if (mask and Metric.TEMP != 0) {
            val th = thermal ?: ThermalSampler(context).also { thermal = it }
            th.sample(s)
            if (s.cpuTempC.isNaN() && th.cpuZones.isEmpty() && shell != null) th.sampleShell(s, shell)
        }
        if (mask and Metric.NET != 0) {
            (net ?: NetSampler().also { net = it }).sample(s)
        }
        if (mask and (Metric.DISPLAY or Metric.FPS) != 0) {
            s.refreshHz = dm.getDisplay(Display.DEFAULT_DISPLAY)?.refreshRate ?: Float.NaN
        }
        // FPS: Power Mode only, experimental. Unavailable otherwise, never estimated.
        s.fps = if (mask and Metric.FPS != 0) fpsSampler.sample(shell, s.refreshHz) else Float.NaN
    }
}
