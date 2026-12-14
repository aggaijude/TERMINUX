package com.terminux.app.procs

import android.app.usage.UsageStatsManager
import android.content.Context
import java.util.Calendar

/**
 * Basic mode (spec §7.4): today's foreground time and last-used time per app from
 * UsageStatsManager. Needs Usage Access. RAM is not available here (Android restricts it).
 */
class UsageRepository(private val context: Context, private val apps: AppInfoResolver) {

    fun today(): List<Map<String, Any?>> {
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val start = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val now = System.currentTimeMillis()
        val stats = usm.queryAndAggregateUsageStats(start, now)
        val launchable = apps.launchablePackages()
        return stats.values
            .filter { it.packageName in launchable && (it.totalTimeInForeground > 0 || it.lastTimeUsed >= start) }
            .sortedByDescending { it.lastTimeUsed }
            .map {
                mapOf(
                    "pkg" to it.packageName,
                    "label" to (apps.label(it.packageName) ?: it.packageName),
                    "foregroundMs" to it.totalTimeInForeground,
                    "lastUsed" to it.lastTimeUsed,
                    "group" to if (apps.isSystem(it.packageName)) "system" else "apps",
                )
            }
    }

    fun forPackage(pkg: String): Map<String, Any?>? {
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val now = System.currentTimeMillis()
        val s = usm.queryAndAggregateUsageStats(now - 24 * 3600_000L, now)[pkg] ?: return null
        return mapOf("foregroundMs" to s.totalTimeInForeground, "lastUsed" to s.lastTimeUsed)
    }
}
