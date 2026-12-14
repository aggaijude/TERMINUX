// Spec §7.2. Runs as the shell uid inside a Shizuku UserService process (":shell").
package com.terminux.app.shell;

interface IShellService {
    void destroy() = 16777114;          // required by Shizuku
    String readProcStat() = 1;
    String readFile(String path) = 2;
    int sfFrameCount() = 3;             // SurfaceFlinger frame counter, -1 if unsupported
    String exec(in String[] cmd) = 4;   // for ps / dumpsys (heavy, never per-second)
}
