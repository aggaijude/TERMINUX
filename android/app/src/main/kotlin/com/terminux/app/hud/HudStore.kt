package com.terminux.app.hud

import android.content.Context
import com.terminux.app.util.AtomicJsonFile
import org.json.JSONObject
import java.io.File

/** Spec §5.3. Cross-process HUD state as small JSON files in filesDir. */
object HudStore {
    private const val STATE = "hud_state.json"
    private const val CONFIG = "hud_config.json"
    private const val STATUS = "hud_status.json"
    const val HEARTBEAT_STALE_MS = 25_000L

    private fun f(c: Context, name: String) = File(c.filesDir, name)

    fun isEnabled(c: Context) = AtomicJsonFile.read(f(c, STATE))?.optBoolean("enabled", false) ?: false

    fun setEnabled(c: Context, enabled: Boolean) {
        AtomicJsonFile.write(f(c, STATE), JSONObject().put("enabled", enabled))
    }

    fun loadConfigJson(c: Context): JSONObject = AtomicJsonFile.read(f(c, CONFIG)) ?: HudConfig.DEFAULT.toJson()

    fun loadConfig(c: Context): HudConfig = HudConfig.fromJson(AtomicJsonFile.read(f(c, CONFIG)))

    /**
     * Main process: save a config coming from the app. Normalised through HudConfig.
     * By default the position/collapsed state the user set by dragging the HUD is kept, because
     * the app's copy of the config may be older than the HUD's (it is only re-read on open).
     */
    fun saveConfig(c: Context, json: JSONObject, keepPosition: Boolean = true) {
        if (keepPosition) {
            AtomicJsonFile.read(f(c, CONFIG))?.let { cur ->
                for (k in arrayOf("posXFrac", "posYFrac", "collapsed")) if (cur.has(k)) json.put(k, cur.get(k))
            }
        }
        AtomicJsonFile.write(f(c, CONFIG), HudConfig.fromJson(json).toJson())
    }

    /** :hud process: persist only position/collapsed, keeping whatever else the app saved. */
    fun savePosition(c: Context, xFrac: Float, yFrac: Float, collapsed: Boolean) {
        val o = loadConfigJson(c)
        o.put("posXFrac", xFrac.toDouble()).put("posYFrac", yFrac.toDouble()).put("collapsed", collapsed)
        AtomicJsonFile.write(f(c, CONFIG), o)
    }

    fun writeStatus(c: Context, pssKb: Int, cpuPct: Float, shizuku: Boolean) {
        AtomicJsonFile.write(
            f(c, STATUS),
            JSONObject()
                .put("heartbeat", System.currentTimeMillis())
                .put("pssKb", pssKb)
                .put("cpuPct", if (cpuPct.isNaN()) JSONObject.NULL else cpuPct.toDouble())
                .put("shizuku", shizuku)
        )
    }

    fun status(c: Context): Map<String, Any?> {
        val st = AtomicJsonFile.read(f(c, STATUS))
        val enabled = isEnabled(c)
        val hb = st?.optLong("heartbeat", 0L) ?: 0L
        val fresh = hb > 0 && System.currentTimeMillis() - hb < HEARTBEAT_STALE_MS
        return mapOf(
            "enabled" to enabled,
            "running" to (enabled && fresh),
            "heartbeat" to hb,
            "pssKb" to st?.optInt("pssKb")?.takeIf { fresh },
            "cpuPct" to st?.let { if (fresh && !it.isNull("cpuPct")) it.optDouble("cpuPct") else null },
        )
    }

    /** Called when the HUD is turned off, so a stale heartbeat never reads as "running". */
    fun clearStatus(c: Context) { f(c, STATUS).delete() }
}
