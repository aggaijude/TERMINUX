package com.terminux.app.system

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Settings
import com.terminux.app.hud.HudNotification
import com.terminux.app.hud.HudService
import com.terminux.app.hud.HudStore

/** Spec §5.1: after reboot or app update, resume the HUD if the user had it on. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action != Intent.ACTION_BOOT_COMPLETED && action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (!HudStore.isEnabled(context)) return
        if (!Settings.canDrawOverlays(context)) {
            HudNotification.postOverlayRevoked(context)
            return
        }
        try {
            context.startForegroundService(HudService.intent(context, HudService.ACTION_START))
        } catch (_: Exception) {
            HudNotification.postResume(context)
        }
    }
}
