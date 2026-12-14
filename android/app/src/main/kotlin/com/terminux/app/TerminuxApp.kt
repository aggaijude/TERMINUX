package com.terminux.app

import android.app.Application
import android.os.Build
import java.io.File

/**
 * Process-aware Application. In the `:hud` process it does nothing beyond the bare minimum,
 * so the overlay process stays small (spec §9).
 */
class TerminuxApp : Application() {

    override fun onCreate() {
        super.onCreate()
        isHudProcess = currentProcessName().endsWith(":hud")
        // Intentionally empty for both processes: everything is created lazily by the
        // component that needs it (MainActivity in the main process, HudService in :hud).
    }

    companion object {
        @Volatile
        var isHudProcess = false
            private set

        fun currentProcessName(): String {
            if (Build.VERSION.SDK_INT >= 28) return getProcessName() ?: ""
            return try {
                File("/proc/self/cmdline").readText().trim { it <= ' ' || it == '\u0000' }
            } catch (_: Exception) {
                ""
            }
        }
    }
}
