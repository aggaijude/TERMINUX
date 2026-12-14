package com.terminux.app.system

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build

/** Tries the known OEM autostart / background-launch screens; falls back to App info. */
object OemKeepAlive {
    private val OEMS = setOf("xiaomi", "redmi", "poco", "oppo", "realme", "vivo", "iqoo", "huawei", "honor", "oneplus", "samsung")

    fun isRelevant(): Boolean = Build.MANUFACTURER.lowercase() in OEMS || Build.BRAND.lowercase() in OEMS

    private val COMPONENTS = listOf(
        // Xiaomi / Redmi / POCO
        "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
        // Oppo / Realme / OnePlus (ColorOS / OxygenOS 12+)
        "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
        "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
        "com.oplus.safecenter" to "com.oplus.safecenter.startupapp.StartupAppListActivity",
        "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
        // Vivo / iQOO
        "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
        "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
        // Huawei / Honor
        "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        "com.huawei.systemmanager" to "com.huawei.systemmanager.optimize.process.ProtectActivity",
        "com.hihonor.systemmanager" to "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        // Samsung
        "com.samsung.android.lool" to "com.samsung.android.sm.ui.battery.BatteryActivity",
    )

    /** Returns "oem" if an OEM screen opened, "appDetails" for the fallback, or "none". */
    fun open(context: Context): String {
        for ((pkg, cls) in COMPONENTS) {
            val i = Intent().setComponent(ComponentName(pkg, cls))
            if (PermissionHelper.launch(context, i)) return "oem"
        }
        return if (PermissionHelper.openAppDetails(context, context.packageName)) "appDetails" else "none"
    }
}
