package com.terminux.app.shizuku

import android.content.ComponentName
import android.content.Context
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import com.terminux.app.BuildConfig
import com.terminux.app.shell.IShellService
import com.terminux.app.system.PermissionHelper
import rikka.shizuku.Shizuku
import rikka.shizuku.ShizukuProvider

/**
 * Spec §7.1. One per process. Tracks Shizuku state and binds the ShellService only while
 * something needs it (ref-counted acquire/release). Auto-rebinds when the binder comes back.
 */
object ShizukuManager {
    const val NOT_INSTALLED = "not_installed"
    const val NOT_RUNNING = "not_running"
    const val UNSUPPORTED = "unsupported"
    const val PERMISSION = "permission"
    const val CONNECTED = "connected"

    private const val REQUEST_CODE = 7231
    private val main = Handler(Looper.getMainLooper())
    private var appContext: Context? = null
    private var initialised = false
    private var users = 0
    private var bound = false

    @Volatile
    var shell: IShellService? = null
        private set

    /** Called on every state change (binder received/dead, permission result). Main thread. */
    var onStateChanged: (() -> Unit)? = null

    fun init(context: Context, nonProviderProcess: Boolean) {
        if (initialised) return
        initialised = true
        appContext = context.applicationContext
        if (nonProviderProcess) {
            // The :hud process doesn't host ShizukuProvider; ask the provider process for the binder.
            try { ShizukuProvider.requestBinderForNonProviderProcess(context) } catch (_: Throwable) {}
        }
        Shizuku.addBinderReceivedListenerSticky {
            if (users > 0) bindNow()
            onStateChanged?.invoke()
        }
        Shizuku.addBinderDeadListener {
            shell = null
            bound = false
            onStateChanged?.invoke()
        }
        Shizuku.addRequestPermissionResultListener { _, _ ->
            if (users > 0) bindNow()
            onStateChanged?.invoke()
        }
    }

    fun state(c: Context): String {
        val alive = try { Shizuku.pingBinder() } catch (_: Throwable) { false }
        if (!alive) return if (PermissionHelper.shizukuInstalled(c)) NOT_RUNNING else NOT_INSTALLED
        return try {
            when {
                Shizuku.isPreV11() -> UNSUPPORTED
                Shizuku.checkSelfPermission() != PackageManager.PERMISSION_GRANTED -> PERMISSION
                else -> CONNECTED
            }
        } catch (_: Throwable) {
            NOT_RUNNING
        }
    }

    val isConnected: Boolean
        get() = try {
            Shizuku.pingBinder() && !Shizuku.isPreV11() &&
                    Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
        } catch (_: Throwable) {
            false
        }

    val shellVersion: Int get() = try { Shizuku.getVersion() } catch (_: Throwable) { -1 }

    /** Shows Shizuku's permission dialog. Returns false if Shizuku isn't running. */
    fun requestPermission(): Boolean = try {
        if (!Shizuku.pingBinder() || Shizuku.isPreV11()) false
        else if (Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED) true
        else { Shizuku.requestPermission(REQUEST_CODE); true }
    } catch (_: Throwable) {
        false
    }

    // ------------------------------------------------------------------ user service

    private val args by lazy {
        val c = appContext ?: error("ShizukuManager.init not called")
        Shizuku.UserServiceArgs(ComponentName(c.packageName, ShellService::class.java.name))
            .daemon(false)
            .processNameSuffix("shell")
            .debuggable(BuildConfig.DEBUG)
            .version(BuildConfig.VERSION_CODE)
    }

    private val conn = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            shell = if (binder != null && binder.pingBinder()) IShellService.Stub.asInterface(binder) else null
            onStateChanged?.invoke()
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            shell = null
            bound = false
            onStateChanged?.invoke()
        }
    }

    /** Something needs Power Mode: bind the shell service if this is the first user. */
    fun acquire() = main.post {
        users++
        if (users == 1 || shell == null) bindNow()
    }

    /** Release; the shell process is removed when nobody needs it (spec §7.2). */
    fun release() = main.post {
        if (users > 0) users--
        if (users == 0) unbindNow()
    }

    private fun bindNow() {
        if (bound || !isConnected) return
        try {
            Shizuku.bindUserService(args, conn)
            bound = true
        } catch (_: Throwable) {
            bound = false
        }
    }

    private fun unbindNow() {
        if (!bound) return
        try { Shizuku.unbindUserService(args, conn, true) } catch (_: Throwable) {}
        bound = false
        shell = null
    }
}
