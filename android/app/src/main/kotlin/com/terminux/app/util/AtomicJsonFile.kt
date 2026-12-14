package com.terminux.app.util

import android.os.Process
import org.json.JSONObject
import java.io.File

/**
 * Tiny cross-process state files (spec §5.3). Writes go to a per-process temp file and are
 * then renamed over the target, which is atomic on Linux, so a reader in the other process
 * never sees a half-written file.
 */
object AtomicJsonFile {

    fun read(file: File): JSONObject? = try {
        if (file.exists()) JSONObject(file.readText()) else null
    } catch (_: Exception) {
        null
    }

    fun write(file: File, obj: JSONObject): Boolean = try {
        val tmp = File(file.parentFile, "${file.name}.${Process.myPid()}.tmp")
        tmp.writeText(obj.toString())
        if (!tmp.renameTo(file)) {
            file.delete()
            tmp.renameTo(file)
        } else true
    } catch (_: Exception) {
        false
    }
}
