package com.terminux.app.procs

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.util.LruCache
import java.io.ByteArrayOutputStream

/**
 * Labels and icons for packages. Visibility comes from the `<queries>` launcher intent (no
 * QUERY_ALL_PACKAGES), so packages without a launcher entry resolve to their package name only.
 * Icons are cached as small PNGs (LRU 64, spec §7.4).
 */
class AppInfoResolver(private val context: Context) {
    private val pm = context.packageManager
    private val labels = HashMap<String, String?>()
    private val icons = object : LruCache<String, ByteArray>(64) {}
    private var launchable: Set<String>? = null

    /** Packages that have a launcher entry (= user-facing apps). */
    fun launchablePackages(): Set<String> = launchable ?: run {
        val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        pm.queryIntentActivities(i, 0).map { it.activityInfo.packageName }.toHashSet().also { launchable = it }
    }

    fun invalidate() { launchable = null }

    fun label(pkg: String): String? = labels.getOrPut(pkg) {
        try {
            pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
        } catch (_: Exception) {
            null
        }
    }

    fun isSystem(pkg: String): Boolean = try {
        (pm.getApplicationInfo(pkg, 0).flags and ApplicationInfo.FLAG_SYSTEM) != 0
    } catch (_: Exception) {
        false
    }

    fun iconPng(pkg: String, sizePx: Int = 96): ByteArray? {
        icons.get(pkg)?.let { return it }
        return try {
            val d = pm.getApplicationIcon(pkg)
            val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            d.setBounds(0, 0, sizePx, sizePx)
            d.draw(c)
            val out = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
            bmp.recycle()
            out.toByteArray().also { icons.put(pkg, it) }
        } catch (_: PackageManager.NameNotFoundException) {
            null
        } catch (_: Exception) {
            null
        }
    }

    fun versionName(pkg: String): String? = try {
        pm.getPackageInfo(pkg, 0).versionName
    } catch (_: Exception) {
        null
    }

    fun firstInstall(pkg: String): Long? = try {
        pm.getPackageInfo(pkg, 0).firstInstallTime
    } catch (_: Exception) {
        null
    }
}
