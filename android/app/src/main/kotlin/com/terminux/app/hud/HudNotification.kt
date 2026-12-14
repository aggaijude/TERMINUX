package com.terminux.app.hud

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import com.terminux.app.MainActivity
import com.terminux.app.R

/**
 * Spec §5.8. Silent, low-importance, ongoing. Tapping opens the app.
 * There is deliberately NO stop action: the HUD is turned off only inside TERMINUX.
 */
object HudNotification {
    const val CHANNEL = "hud"
    private const val CHANNEL_ALERTS = "hud_alerts"
    const val ID = 7
    private const val ID_ALERT = 8

    private fun ensureChannels(c: Context) {
        val nm = c.getSystemService(NotificationManager::class.java)
        if (nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Floating HUD", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Shown while the floating HUD is running"
                    setShowBadge(false)
                    setSound(null, null)
                    enableVibration(false)
                }
            )
        }
        if (nm.getNotificationChannel(CHANNEL_ALERTS) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ALERTS, "HUD alerts", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "When the HUD could not start or lost its permission"
                    setShowBadge(false)
                }
            )
        }
    }

    private fun openApp(c: Context): PendingIntent = PendingIntent.getActivity(
        c, 0,
        Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )

    fun build(c: Context, text: String = "Starting…"): Notification {
        ensureChannels(c)
        return Notification.Builder(c, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_terminal)
            .setContentTitle("TERMINUX HUD running")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setContentIntent(openApp(c))
            .build()
    }

    fun update(c: Context, text: String) {
        c.getSystemService(NotificationManager::class.java).notify(ID, build(c, text))
    }

    private fun alert(c: Context, title: String, text: String) {
        ensureChannels(c)
        val n = Notification.Builder(c, CHANNEL_ALERTS)
            .setSmallIcon(R.drawable.ic_stat_terminal)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setContentIntent(openApp(c))
            .build()
        try { c.getSystemService(NotificationManager::class.java).notify(ID_ALERT, n) } catch (_: Exception) {}
    }

    fun postResume(c: Context) = alert(c, "TERMINUX HUD paused", "Tap to resume HUD")

    fun postOverlayRevoked(c: Context) = alert(
        c, "TERMINUX HUD stopped",
        "The \"Display over other apps\" permission was turned off. Open TERMINUX to grant it again."
    )
}
