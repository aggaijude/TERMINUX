package com.terminux.app.procs

import com.terminux.app.shell.IShellService

/**
 * Spec §7.4 (Power Mode). Lists every process with `ps -A` through the Shizuku shell and groups
 * them: apps (has a launcher entry) / background (other app uids, incl. app sub-processes) /
 * system (uid < 10000). CPU here is ps' %CPU, which on Android's toybox is the average since the
 * process started, so it's labelled "avg" in the UI.
 */
class ProcessLister(private val apps: AppInfoResolver) {

    data class Proc(
        val pid: Int,
        val uid: Int,
        val rssKb: Long,
        val cpuPct: Double?,
        val state: String,
        val name: String,
    )

    fun list(shell: IShellService): List<Map<String, Any?>>? {
        val out = shell.exec(arrayOf("ps", "-A", "-o", "PID,UID,RSS,PCPU,S,NAME")) ?: return null
        val procs = parse(out)
        if (procs.isEmpty()) return null
        val launchable = apps.launchablePackages()
        return procs.map { p ->
            val pkg = p.name.substringBefore(':')
            val isAppUid = p.uid >= 10000
            val label = if (isAppUid) apps.label(pkg) else null
            val group = when {
                !isAppUid -> "system"
                pkg in launchable && !p.name.contains(':') -> "apps"
                else -> "background"
            }
            mapOf(
                "pid" to p.pid,
                "uid" to p.uid,
                "rssKb" to p.rssKb,
                "cpuPct" to p.cpuPct,
                "state" to stateLabel(p.state),
                "name" to p.name,
                "pkg" to if (isAppUid) pkg else null,
                "label" to (label ?: p.name.substringAfterLast('/')),
                "group" to group,
            )
        }
    }

    companion object {
        fun parse(text: String): List<Proc> {
            val res = ArrayList<Proc>()
            for (line in text.lineSequence()) {
                val t = line.trim()
                if (t.isEmpty() || t.startsWith("PID")) continue
                val parts = t.split(Regex("\\s+"), limit = 6)
                if (parts.size < 6) continue
                val pid = parts[0].toIntOrNull() ?: continue
                val uid = parts[1].toIntOrNull() ?: uidFromName(parts[1]) ?: continue
                val rss = parts[2].toLongOrNull() ?: 0L
                val cpu = parts[3].toDoubleOrNull()
                val name = parts[5]
                if (name.startsWith("[") || name == "ps") continue // kernel threads, ourselves
                res.add(Proc(pid, uid, rss, cpu, parts[4], name))
            }
            return res
        }

        /** toybox may print user names (u0_a123, system, root) instead of numeric uids. */
        private fun uidFromName(s: String): Int? {
            val m = Regex("u(\\d+)_a(\\d+)").matchEntire(s)
            if (m != null) return m.groupValues[1].toInt() * 100000 + 10000 + m.groupValues[2].toInt()
            return when (s) {
                "root" -> 0; "system" -> 1000; "radio" -> 1001; "bluetooth" -> 1002; "shell" -> 2000
                "media" -> 1013; "audioserver" -> 1041; "cameraserver" -> 1047; "nobody" -> 9999
                else -> if (s.startsWith("u0_i") || s.startsWith("u0_")) 10000 else 1000
            }
        }

        private fun stateLabel(s: String) = when (s.firstOrNull()) {
            'R' -> "RUN"
            'S' -> "SLEEP"
            'D' -> "IO"
            'T', 't' -> "STOP"
            'Z' -> "ZOMBIE"
            else -> s
        }

        /** `dumpsys meminfo <pkg>`: total PSS, private dirty, Java/native heap (kB). */
        fun parseMeminfo(text: String): Map<String, Any?> {
            fun row(label: String): List<Long>? = text.lineSequence()
                .map { it.trim() }
                .firstOrNull { it.startsWith(label) }
                ?.removePrefix(label)?.trim()?.split(Regex("\\s+"))
                ?.mapNotNull { it.toLongOrNull() }
            val total = row("TOTAL PSS:")?.firstOrNull() ?: row("TOTAL")?.firstOrNull()
            val totalRow = row("TOTAL")
            val pids = Regex("pid (\\d+)").findAll(text).map { it.groupValues[1].toInt() }.toList()
            return mapOf(
                "totalPssKb" to total,
                // column 2 of the TOTAL row is Private Dirty
                "privateDirtyKb" to totalRow?.getOrNull(1),
                "javaHeapKb" to (row("Java Heap:")?.firstOrNull()),
                "nativeHeapKb" to (row("Native Heap:")?.firstOrNull()),
                "graphicsKb" to (row("Graphics:")?.firstOrNull()),
                "pid" to pids.firstOrNull(),
                "running" to (total != null),
            )
        }
    }
}
