package com.terminux.app.hud

import org.json.JSONArray
import org.json.JSONObject

/** Spec §5.5. Mirrored in Dart (lib/core/models/hud_config.dart); same JSON schema. */
data class HudConfig(
    val metrics: List<Int>,           // HudMetric ids, in display order
    val layout: Int,                  // HudLayout
    val opacity: Float,               // clamped 0.3..0.8
    val size: Int,                    // 0=S, 1=M, 2=L
    val textColor: Int,               // ARGB; 0 = use each metric's own colour
    val background: Int,              // 0=SOLID, 1=GLASS, 2=NONE
    val colorByLoad: Boolean,
    val snapToEdge: Boolean,
    val locked: Boolean,
    val intervalMs: Long,
    val posXFrac: Float,
    val posYFrac: Float,
    val collapsed: Boolean,
) {
    val textSp: Float get() = when (size) { 0 -> 9f; 2 -> 13f; else -> 11f }

    fun toJson(): JSONObject = JSONObject().apply {
        put("metrics", JSONArray(metrics.map { HudMetric.NAMES[it] }))
        put("layout", HudLayout.NAMES[layout])
        put("opacity", opacity.toDouble())
        put("size", SIZES[size])
        put("textColor", textColor.toLong() and 0xFFFFFFFFL)
        put("background", BGS[background])
        put("colorByLoad", colorByLoad)
        put("snapToEdge", snapToEdge)
        put("locked", locked)
        put("intervalMs", intervalMs)
        put("posXFrac", posXFrac.toDouble())
        put("posYFrac", posYFrac.toDouble())
        put("collapsed", collapsed)
    }

    companion object {
        val SIZES = listOf("S", "M", "L")
        val BGS = listOf("SOLID", "GLASS", "NONE")
        val INTERVALS = longArrayOf(500, 1000, 2000, 5000)

        val DEFAULT = HudConfig(
            metrics = listOf(HudMetric.RAM, HudMetric.CPU, HudMetric.TEMP),
            layout = HudLayout.PILL,
            opacity = 0.8f,
            size = 1,
            textColor = 0,
            background = 1,
            colorByLoad = true,
            snapToEdge = true,
            locked = false,
            intervalMs = 1000,
            posXFrac = 0f,
            posYFrac = 0.08f,
            collapsed = false,
        )

        fun fromJson(o: JSONObject?): HudConfig {
            if (o == null) return DEFAULT
            val d = DEFAULT
            val metrics = o.optJSONArray("metrics")?.let { arr ->
                (0 until arr.length()).mapNotNull { HudMetric.NAMES.indexOf(arr.optString(it)).takeIf { i -> i >= 0 } }.distinct()
            }?.takeIf { it.isNotEmpty() } ?: d.metrics
            val interval = o.optLong("intervalMs", d.intervalMs)
            return HudConfig(
                metrics = metrics,
                layout = HudLayout.NAMES.indexOf(o.optString("layout")).takeIf { it >= 0 } ?: d.layout,
                opacity = o.optDouble("opacity", d.opacity.toDouble()).toFloat().coerceIn(0.3f, 0.8f),
                size = SIZES.indexOf(o.optString("size")).takeIf { it >= 0 } ?: d.size,
                textColor = o.optLong("textColor", 0L).toInt(),
                background = BGS.indexOf(o.optString("background")).takeIf { it >= 0 } ?: d.background,
                colorByLoad = o.optBoolean("colorByLoad", d.colorByLoad),
                snapToEdge = o.optBoolean("snapToEdge", d.snapToEdge),
                locked = o.optBoolean("locked", d.locked),
                intervalMs = if (interval in INTERVALS) interval else d.intervalMs,
                posXFrac = o.optDouble("posXFrac", d.posXFrac.toDouble()).toFloat().coerceIn(0f, 1f),
                posYFrac = o.optDouble("posYFrac", d.posYFrac.toDouble()).toFloat().coerceIn(0f, 1f),
                collapsed = o.optBoolean("collapsed", d.collapsed),
            )
        }
    }
}

object HudMetric {
    const val RAM = 0
    const val CPU = 1
    const val TEMP = 2
    const val FPS = 3
    const val NET = 4
    const val BATTERY = 5
    val NAMES = listOf("RAM", "CPU", "TEMP", "FPS", "NET", "BATTERY")
}

object HudLayout {
    const val PILL = 0
    const val STACK = 1
    const val MINI = 2
    const val GRAPH = 3
    val NAMES = listOf("PILL", "STACK", "MINI", "GRAPH")
}
