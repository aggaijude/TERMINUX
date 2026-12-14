package com.terminux.app.shizuku

import android.content.Context
import android.os.IBinder
import android.os.Parcel
import androidx.annotation.Keep
import com.terminux.app.shell.IShellService
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Spec §7.2. Shizuku UserService: runs in its own process (`com.terminux.app:shell`) as the shell
 * uid, so it can read /proc/stat, protected thermal zones, `ps -A` and `dumpsys`.
 * Direct file reads spawn nothing; exec() is reserved for the PROCS screen (never per second).
 */
@Keep
class ShellService() : IShellService.Stub() {

    /** Shizuku 13+ calls this constructor when it exists. */
    @Keep
    constructor(@Suppress("UNUSED_PARAMETER") context: Context) : this()

    override fun destroy() {
        System.exit(0)
    }

    override fun readProcStat(): String? = try {
        // Only the cpu lines are needed: stop at the first non-cpu line.
        val sb = StringBuilder(1024)
        File("/proc/stat").bufferedReader().use { r ->
            while (true) {
                val line = r.readLine() ?: break
                if (!line.startsWith("cpu")) break
                sb.append(line).append('\n')
            }
        }
        sb.toString()
    } catch (_: Exception) {
        null
    }

    override fun readFile(path: String?): String? = try {
        if (path == null) null else File(path).readText()
    } catch (_: Exception) {
        null
    }

    private var surfaceFlinger: IBinder? = null
    private var sfBroken = false

    /** SurfaceFlinger transaction 1013 returns the composited-frame counter. -1 if unsupported. */
    override fun sfFrameCount(): Int {
        if (sfBroken) return -1
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        return try {
            val sf = surfaceFlinger ?: run {
                val sm = Class.forName("android.os.ServiceManager")
                (sm.getMethod("getService", String::class.java).invoke(null, "SurfaceFlinger") as IBinder)
                    .also { surfaceFlinger = it }
            }
            data.writeInterfaceToken("android.ui.ISurfaceComposer")
            if (!sf.transact(1013, data, reply, 0)) { sfBroken = true; -1 } else reply.readInt()
        } catch (_: Throwable) {
            sfBroken = true
            -1
        } finally {
            data.recycle()
            reply.recycle()
        }
    }

    override fun exec(cmd: Array<String>?): String? {
        if (cmd.isNullOrEmpty()) return null
        return try {
            val p = ProcessBuilder(*cmd).redirectErrorStream(true).start()
            val out = p.inputStream.bufferedReader().use { it.readText() }
            if (!p.waitFor(10, TimeUnit.SECONDS)) p.destroy()
            out
        } catch (_: Exception) {
            null
        }
    }
}
