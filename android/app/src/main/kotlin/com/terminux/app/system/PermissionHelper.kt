package com.terminux.app.system

import android.Manifest
import android.app.Activity
import android.app.AppOpsManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.Process
import android.provider.Settings

object PermissionHelper {

    fun canDrawOverlays(c: Context) = Settings.canDrawOverlays(c)

    fun hasUsageAccess(c: Context): Boolean {
        val ops = c.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= 29)
            ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName)
        else @Suppress("DEPRECATION")
            ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.packageName)
        return if (mode == AppOpsManager.MODE_DEFAULT)
            c.checkCallingOrSelfPermission(Manifest.permission.PACKAGE_USAGE_STATS) == PackageManager.PERMISSION_GRANTED
        else mode == AppOpsManager.MODE_ALLOWED
    }

    fun notificationsEnabled(c: Context): Boolean =
        (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled()

    fun batteryUnrestricted(c: Context): Boolean =
        (c.getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(c.packageName)

    fun status(c: Context): Map<String, Any?> = mapOf(
        "overlay" to canDrawOverlays(c),
        "usage" to hasUsageAccess(c),
        "notifications" to notificationsEnabled(c),
        "batteryUnrestricted" to batteryUnrestricted(c),
        "shizuku" to com.terminux.app.shizuku.ShizukuManager.state(c),
        "oemKeepAliveRelevant" to OemKeepAlive.isRelevant(),
        "manufacturer" to Build.MANUFACTURER,
    )

    /** Opens the right settings screen or runtime prompt. Returns false if nothing could be opened. */
    fun request(activity: Activity, name: String): Boolean {
        val pkgUri = Uri.parse("package:${activity.packageName}")
        return when (name) {
            "overlay" -> launch(activity, Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, pkgUri))
            "usage" -> launch(activity, Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS, pkgUri)) ||
                    launch(activity, Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
            "notifications" -> {
                val perm = Manifest.permission.POST_NOTIFICATIONS
                val canPrompt = Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(perm) != PackageManager.PERMISSION_GRANTED &&
                        // The system dialog can be shown the first time, or again after one denial
                        // (rationale = true). After a second denial it never shows: use settings.
                        (!askedNotificationsOnce(activity) || activity.shouldShowRequestPermissionRationale(perm))
                if (canPrompt) {
                    markAskedNotifications(activity)
                    activity.requestPermissions(arrayOf(perm), 42)
                    true
                } else {
                    launch(activity, Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
                }
            }
            "shizuku" -> {
                val i = activity.packageManager.getLaunchIntentForPackage(SHIZUKU_PKG)
                if (i != null) launch(activity, i) else openUrl(activity, SHIZUKU_URL)
            }
            "battery" -> launch(activity, Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkgUri)) ||
                    launch(activity, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            "appDetails" -> openAppDetails(activity, activity.packageName)
            else -> false
        }
    }

    const val SHIZUKU_PKG = "moe.shizuku.privileged.api"
    const val SHIZUKU_URL = "https://shizuku.rikka.app/download/"

    fun shizukuInstalled(c: Context): Boolean = try {
        c.packageManager.getPackageInfo(SHIZUKU_PKG, 0); true
    } catch (_: Exception) {
        false
    }

    fun openUrl(c: Context, url: String): Boolean = launch(c, Intent(Intent.ACTION_VIEW, Uri.parse(url)))

    fun openAppDetails(c: Context, pkg: String): Boolean =
        launch(c, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$pkg")))

    fun launch(c: Context, i: Intent): Boolean = try {
        if (c !is Activity) i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        c.startActivity(i); true
    } catch (_: Exception) {
        false
    }

    private fun askedNotificationsOnce(c: Context) =
        c.getSharedPreferences("perm", Context.MODE_PRIVATE).getBoolean("askedNotif", false)

    private fun markAskedNotifications(c: Context) =
        c.getSharedPreferences("perm", Context.MODE_PRIVATE).edit().putBoolean("askedNotif", true).apply()
}
