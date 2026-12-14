package com.terminux.app.hud

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.util.TypedValue
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import com.terminux.app.R
import com.terminux.app.metrics.Snapshot
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Spec §5.7. The whole HUD is this one View drawing on a Canvas.
 * - All Paint/RectF/Path/char buffers are created once; onDraw allocates nothing.
 * - Values are written into fixed-width CharArray slots, so the width doesn't change per tick and
 *   no relayout happens on updates. relayout() runs only when config/collapse/menu changes.
 * - Unavailable values draw as `--` in the dim colour. Never a guessed number.
 */
@SuppressLint("ViewConstructor")
class HudView(context: Context, private val cb: Callbacks) : View(context) {

    interface Callbacks {
        fun onDragStart()
        fun onDragBy(dx: Int, dy: Int)
        fun onDragEnd()
        fun onToggleCollapse()
        fun onOpenApp()
    }

    // ---- colours (design tokens) ----
    private object C {
        const val BG = 0xFF0A0E0C.toInt()
        const val BORDER = 0xFF1F2A24.toInt()
        const val SURFACE = 0xFF111714.toInt()
        const val CPU = 0xFF39FF88.toInt()
        const val PRIMARY_DIM = 0xFF2BA862.toInt()
        const val RAM = 0xFF22D3EE.toInt()
        const val WARN = 0xFFFFB020.toInt()
        const val CRIT = 0xFFFF4D5E.toInt()
        const val NET = 0xFF60A5FA.toInt()
        const val FPS = 0xFFA78BFA.toInt()
        const val TEXT = 0xFFE6F2EA.toInt()
        const val DIM = 0xFF7C8F84.toInt()
    }

    private val metricColor = intArrayOf(C.RAM, C.CPU, C.WARN, C.FPS, C.NET, C.CPU)
    private val slotW = intArrayOf(4, 6, 5, 3, 5, 4)                // value chars per metric
    private val pillPrefix = arrayOf("RAM ", "CPU ", "", "", "↓", "BAT ")
    private val pillSuffix = arrayOf("", "", "", "FPS", "", "")
    private val label = arrayOf("RAM", "CPU", "TEMP", "FPS", "NET", "BAT")
    private val miniLabel = arrayOf("RAM", "CPU", "°C", "FPS", "NET", "BAT")

    // ---- per-metric state (indexed by HudMetric id) ----
    private val valBuf = Array(6) { CharArray(8) }
    private val valLen = IntArray(6)
    private val valColor = IntArray(6)
    private val avail = BooleanArray(6)
    private val prog = FloatArray(6)
    private val hist = Array(6) { FloatArray(HIST) }
    private var histPos = 0
    private var histCount = 0
    private var netPeak = 1f
    private val miniBuf = CharArray(8)
    private var miniLen = 0

    // ---- config-derived ----
    private var cfg = HudConfig.DEFAULT
    private val order = IntArray(6)
    private var n = 0
    private var maxWidthPx = Int.MAX_VALUE
    private var pillShown = 0           // items that fit in PILL
    private var pillEllipsis = false

    // ---- paints / geometry (allocated once) ----
    private val font: Typeface = try { resources.getFont(R.font.jetbrains_mono_bold) } catch (_: Exception) { Typeface.MONOSPACE }
    private val valuePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = font }
    private val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = font; color = C.DIM }
    private val miniPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = font; textAlign = Paint.Align.CENTER }
    private val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val sparkPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeJoin = Paint.Join.ROUND }
    private val ringBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = C.BORDER }
    private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val menuBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = C.SURFACE }
    private val rect = RectF()
    private val ring = RectF()
    private val path = Path()

    private var textPx = 0f
    private var charW = 0f
    private var lineH = 0f
    private var ascent = 0f
    private var padX = 0f
    private var padY = 0f
    private var radius = 0f
    private var contentW = 0f
    private var contentH = 0f
    private var totalW = 0
    private var totalH = 0

    // ---- menu (Move · Collapse/Expand · Open TERMINUX) ----
    private var menuOpen = false
    private var moveHighlight = false
    private val menuX0 = FloatArray(3)
    private val menuX1 = FloatArray(3)
    private var menuTop = 0f
    private val MENU_MOVE = "Move"
    private val MENU_COLLAPSE = "Collapse"
    private val MENU_EXPAND = "Expand"
    private val MENU_OPEN = "Open TERMINUX"
    private val SEP = " · "

    // ===================================================================== config & layout

    fun applyConfig(c: HudConfig) {
        cfg = c
        n = 0
        for (m in c.metrics) if (n < 6) order[n++] = m
        textPx = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, c.textSp, resources.displayMetrics)
        valuePaint.textSize = textPx
        labelPaint.textSize = textPx
        charW = valuePaint.measureText("0")
        val fm = valuePaint.fontMetrics
        ascent = -fm.ascent
        lineH = fm.descent - fm.ascent
        padX = textPx * 0.7f
        padY = textPx * 0.4f
        radius = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 6f, resources.displayMetrics)
        val stroke = max(1f, resources.displayMetrics.density)
        borderPaint.strokeWidth = stroke
        sparkPaint.strokeWidth = stroke * 1.3f
        ringBgPaint.strokeWidth = textPx * 0.28f
        ringPaint.strokeWidth = textPx * 0.28f

        when (c.background) {
            0 -> bgPaint.color = C.BG                                // SOLID
            1 -> bgPaint.color = (0xB3 shl 24) or (C.BG and 0xFFFFFF) // GLASS ~70%
            else -> bgPaint.color = Color.TRANSPARENT                  // NONE
        }
        // With no background, a soft shadow keeps text legible over any wallpaper.
        val shadow = if (c.background == 2) textPx * 0.25f else 0f
        valuePaint.setShadowLayer(shadow, 0f, 0f, if (shadow > 0) Color.BLACK else 0)
        labelPaint.setShadowLayer(shadow, 0f, 0f, if (shadow > 0) Color.BLACK else 0)
        for (i in 0 until 6) if (!avail[i]) writeUnavailable(i)
        relayout()
    }

    /** Max allowed width: PILL must never exceed 90% of the screen width (spec §11). */
    fun setMaxWidth(px: Int) {
        if (px != maxWidthPx) { maxWidthPx = px; relayout() }
    }

    val isMenuOpen get() = menuOpen

    private fun relayout() {
        val collapsed = cfg.collapsed
        if (n == 0) {
            contentW = padX * 2 + charW * 2; contentH = padY * 2 + lineH
        } else if (collapsed) {
            val id = order[0]
            contentW = padX * 2 + charW * itemChars(id)
            contentH = padY * 2 + lineH
        } else when (cfg.layout) {
            HudLayout.STACK -> {
                var slot = 0
                for (i in 0 until n) slot = max(slot, slotW[order[i]])
                contentW = padX * 2 + charW * (4 + 1 + slot)
                contentH = padY * 2 + n * lineH * ROW
            }
            HudLayout.MINI -> {
                val d = lineH * 2.4f
                contentW = padX * 2 + d + charW * 4
                contentH = padY * 2 + d
            }
            HudLayout.GRAPH -> {
                val rows = min(n, 3)
                var slot = 0
                for (i in 0 until rows) slot = max(slot, slotW[order[i]])
                contentW = padX * 2 + charW * (4 + 1 + SPARK_CHARS + 1 + slot)
                contentH = padY * 2 + rows * lineH * ROW
            }
            else -> { // PILL
                val maxW = maxWidthPx * 0.9f
                var w = padX * 2
                pillShown = 0
                pillEllipsis = false
                for (i in 0 until n) {
                    val add = (if (i > 0) SEP.length * charW else 0f) + itemChars(order[i]) * charW
                    val ellipsisRoom = if (i < n - 1) 2 * charW else 0f
                    if (w + add + ellipsisRoom > maxW && pillShown > 0) { pillEllipsis = true; break }
                    w += add; pillShown++
                }
                if (pillEllipsis) w += 2 * charW
                contentW = w
                contentH = padY * 2 + lineH
            }
        }
        var w = contentW
        var h = contentH
        if (menuOpen) {
            val chars = MENU_MOVE.length + SEP.length * 2 +
                    (if (collapsed) MENU_EXPAND.length else MENU_COLLAPSE.length) + MENU_OPEN.length
            w = max(w, padX * 2 + chars * charW)
            menuTop = h
            h += lineH + padY * 2.5f
        }
        totalW = kotlin.math.ceil(w).toInt()
        totalH = kotlin.math.ceil(h).toInt()
        forceDraw = true
        requestLayout()
        invalidate()
    }

    private fun itemChars(id: Int) = pillPrefix[id].length + slotW[id] + pillSuffix[id].length

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(totalW, totalH)
    }

    // ===================================================================== data

    // Previous frame's visible text/colour, to skip invalidate() when nothing on screen changed.
    private val prevBuf = Array(6) { CharArray(8) }
    private val prevLen = IntArray(6)
    private val prevColor = IntArray(6)
    private var forceDraw = true

    /**
     * Main thread. Copies primitives out of [s]; allocation-free. At most one invalidate() per
     * tick, and none when the visible text and colours are unchanged (PILL/STACK/collapsed).
     */
    fun update(s: Snapshot) {
        val load = cfg.colorByLoad
        // RAM
        if (!s.ramUsedPct.isNaN()) {
            begin(); appendInt(s.ramUsedPct.toInt()); appendChar('%'); commit(HudMetric.RAM)
            prog[HudMetric.RAM] = s.ramUsedPct / 100f
            valColor[HudMetric.RAM] = colorFor(HudMetric.RAM, if (load) loadColor(s.ramUsedPct) else 0)
        } else writeUnavailable(HudMetric.RAM)
        // CPU: % in Power Mode, else average frequency in GHz (never a fake %)
        if (!s.cpuPct.isNaN()) {
            begin(); appendInt(s.cpuPct.toInt()); appendChar('%'); commit(HudMetric.CPU)
            prog[HudMetric.CPU] = s.cpuPct / 100f
            valColor[HudMetric.CPU] = colorFor(HudMetric.CPU, if (load) loadColor(s.cpuPct) else 0)
        } else if (!s.cpuAvgMhz.isNaN()) {
            begin(); appendFixed1(s.cpuAvgMhz / 1000f); appendStr("GHz"); commit(HudMetric.CPU)
            prog[HudMetric.CPU] = if (s.cpuMaxMhz > 0) s.cpuAvgMhz / s.cpuMaxMhz else 0f
            valColor[HudMetric.CPU] = colorFor(HudMetric.CPU, 0)
        } else writeUnavailable(HudMetric.CPU)
        // TEMP: CPU zone if readable, else battery
        val t = if (!s.cpuTempC.isNaN()) s.cpuTempC else s.battTempC
        if (!t.isNaN()) {
            begin(); appendInt(Math.round(t)); appendStr("°C"); commit(HudMetric.TEMP)
            prog[HudMetric.TEMP] = ((t - 20f) / 40f).coerceIn(0f, 1f)
            val lc = if (!load) 0 else if (t >= 45f) C.CRIT else if (t >= 40f) C.WARN else 0
            valColor[HudMetric.TEMP] = colorFor(HudMetric.TEMP, lc)
        } else writeUnavailable(HudMetric.TEMP)
        // FPS (Power Mode, experimental). Capped at the refresh rate.
        if (!s.fps.isNaN()) {
            val cap = if (!s.refreshHz.isNaN()) s.refreshHz else 240f
            val f = min(s.fps, cap)
            begin(); appendInt(Math.round(f)); commit(HudMetric.FPS)
            prog[HudMetric.FPS] = if (cap > 0) f / cap else 0f
            valColor[HudMetric.FPS] = colorFor(HudMetric.FPS, 0)
        } else writeUnavailable(HudMetric.FPS)
        // NET (download)
        if (!s.netRxBps.isNaN()) {
            begin(); appendBytes(s.netRxBps); commit(HudMetric.NET)
            netPeak = max(netPeak * 0.98f, max(s.netRxBps, 1024f))
            prog[HudMetric.NET] = (s.netRxBps / netPeak).coerceIn(0f, 1f)
            valColor[HudMetric.NET] = colorFor(HudMetric.NET, 0)
        } else writeUnavailable(HudMetric.NET)
        // BATTERY
        if (s.battLevel >= 0) {
            begin(); appendInt(s.battLevel); appendChar('%'); commit(HudMetric.BATTERY)
            prog[HudMetric.BATTERY] = s.battLevel / 100f
            val lc = if (!load) 0 else if (s.battLevel <= 10) C.CRIT else if (s.battLevel <= 20) C.WARN else 0
            valColor[HudMetric.BATTERY] = colorFor(HudMetric.BATTERY, lc)
        } else writeUnavailable(HudMetric.BATTERY)

        for (i in 0 until 6) hist[i][histPos] = if (avail[i]) prog[i] else Float.NaN
        histPos = (histPos + 1) % HIST
        if (histCount < HIST) histCount++
        if (needsRedraw()) invalidate()
    }

    private fun needsRedraw(): Boolean {
        // Sparklines and the ring move every tick, so those layouts always redraw.
        if (!cfg.collapsed && (cfg.layout == HudLayout.GRAPH || cfg.layout == HudLayout.MINI)) {
            forceDraw = false
            return true
        }
        var changed = forceDraw
        forceDraw = false
        val count = if (cfg.collapsed) min(n, 1) else n
        for (i in 0 until count) {
            val id = order[i]
            val len = valLen[id]
            if (len != prevLen[id] || valColor[id] != prevColor[id]) changed = true
            else {
                val a = valBuf[id]; val b = prevBuf[id]
                for (k in 0 until len) if (a[k] != b[k]) { changed = true; break }
            }
            if (changed) {
                System.arraycopy(valBuf[id], 0, prevBuf[id], 0, len)
                prevLen[id] = len
                prevColor[id] = valColor[id]
            }
        }
        return changed
    }

    private fun loadColor(pct: Float) = if (pct >= 90f) C.CRIT else if (pct >= 70f) C.WARN else 0

    private fun colorFor(id: Int, loadColor: Int): Int = when {
        loadColor != 0 -> loadColor
        cfg.textColor != 0 -> cfg.textColor
        else -> metricColor[id]
    }

    // ---- zero-allocation formatting into a scratch buffer, then right-aligned into the slot ----
    private val tmp = CharArray(12)
    private var tl = 0
    private fun begin() { tl = 0 }
    private fun appendChar(c: Char) { if (tl < tmp.size) tmp[tl++] = c }
    private fun appendStr(s: String) { for (i in s.indices) appendChar(s[i]) }
    private fun appendInt(v0: Int) {
        var v = v0
        if (v < 0) { appendChar('-'); v = -v }
        val start = tl
        do { appendChar('0' + (v % 10)); v /= 10 } while (v > 0)
        var a = start; var b = tl - 1
        while (a < b) { val x = tmp[a]; tmp[a] = tmp[b]; tmp[b] = x; a++; b-- }
    }
    private fun appendFixed1(v: Float) {
        val tenths = Math.round(v * 10f)
        appendInt(tenths / 10); appendChar('.'); appendInt(abs(tenths % 10))
    }
    /** Bytes/s as "512K", "4.2M", "12M" (kilo = 1024). */
    private fun appendBytes(bps: Float) {
        val k = bps / 1024f
        if (k < 1000f) { appendInt(Math.round(k)); appendChar('K'); return }
        val m = k / 1024f
        if (m < 10f) { appendFixed1(m); appendChar('M') } else { appendInt(Math.round(m)); appendChar('M') }
    }
    private fun commit(id: Int) {
        val w = slotW[id]
        val out = valBuf[id]
        val pad = max(0, w - tl)
        for (i in 0 until pad) out[i] = ' '
        val len = min(tl, out.size - pad)
        for (i in 0 until len) out[pad + i] = tmp[i]
        valLen[id] = pad + len
        avail[id] = true
    }
    private fun writeUnavailable(id: Int) {
        begin(); appendStr("--"); commit(id)
        avail[id] = false
        valColor[id] = C.DIM
        prog[id] = 0f
    }

    // ===================================================================== drawing

    override fun onDraw(canvas: Canvas) {
        val w = width.toFloat()
        val h = height.toFloat()
        // background + border (menu always gets a solid background)
        if (cfg.background != 2) {
            rect.set(0f, 0f, w, if (menuOpen) menuTop else h)
            canvas.drawRoundRect(rect, radius, radius, bgPaint)
        }
        borderPaint.color = if (moveHighlight || menuOpen) C.PRIMARY_DIM else C.BORDER
        if (cfg.background != 2 || moveHighlight) {
            rect.set(borderPaint.strokeWidth / 2, borderPaint.strokeWidth / 2,
                contentW - borderPaint.strokeWidth / 2, contentH - borderPaint.strokeWidth / 2)
            canvas.drawRoundRect(rect, radius, radius, borderPaint)
        }

        if (n == 0) {
            labelPaint.color = C.DIM
            canvas.drawText("--", padX, padY + ascent, labelPaint)
        } else if (cfg.collapsed) {
            drawPillItem(canvas, order[0], padX, padY + ascent)
        } else when (cfg.layout) {
            HudLayout.STACK -> drawStack(canvas)
            HudLayout.MINI -> drawMini(canvas)
            HudLayout.GRAPH -> drawGraph(canvas)
            else -> drawPill(canvas)
        }

        if (menuOpen) drawMenu(canvas, w, h)
    }

    private fun drawPill(canvas: Canvas) {
        var x = padX
        val y = padY + ascent
        for (i in 0 until pillShown) {
            if (i > 0) {
                labelPaint.color = C.DIM
                canvas.drawText(SEP, x, y, labelPaint)
                x += SEP.length * charW
            }
            x = drawPillItem(canvas, order[i], x, y)
        }
        if (pillEllipsis) {
            labelPaint.color = C.DIM
            canvas.drawText(" …", x, y, labelPaint)
        }
    }

    /** "RAM 65%" — prefix + fixed-width value + suffix, all in the value colour. Returns new x. */
    private fun drawPillItem(canvas: Canvas, id: Int, x0: Float, y: Float): Float {
        var x = x0
        val color = valColor[id]
        val pre = pillPrefix[id]
        if (pre.isNotEmpty()) {
            labelPaint.color = if (avail[id]) color else C.DIM
            canvas.drawText(pre, x, y, labelPaint)
            x += pre.length * charW
        }
        valuePaint.color = color
        canvas.drawText(valBuf[id], 0, valLen[id], x, y, valuePaint)
        x += slotW[id] * charW
        val suf = pillSuffix[id]
        if (suf.isNotEmpty()) {
            labelPaint.color = if (avail[id]) color else C.DIM
            canvas.drawText(suf, x, y, labelPaint)
            x += suf.length * charW
        }
        return x
    }

    private fun drawStack(canvas: Canvas) {
        var slot = 0
        for (i in 0 until n) slot = max(slot, slotW[order[i]])
        val valueRight = contentW - padX
        for (i in 0 until n) {
            val id = order[i]
            val y = padY + i * lineH * ROW + ascent
            labelPaint.color = C.DIM
            canvas.drawText(label[id], padX, y, labelPaint)
            valuePaint.color = valColor[id]
            canvas.drawText(valBuf[id], 0, valLen[id], valueRight - valLen[id] * charW, y, valuePaint)
        }
    }

    private fun drawMini(canvas: Canvas) {
        val id = order[0]
        val d = lineH * 2.4f
        val inset = ringPaint.strokeWidth / 2 + 1
        ring.set(padX + inset, padY + inset, padX + d - inset, padY + d - inset)
        canvas.drawArc(ring, 0f, 360f, false, ringBgPaint)
        ringPaint.color = valColor[id]
        if (avail[id]) canvas.drawArc(ring, -90f, 360f * prog[id].coerceIn(0f, 1f), false, ringPaint)
        // centre text: the value without padding, shrunk to fit inside the ring
        var start = 0
        val buf = valBuf[id]
        while (start < valLen[id] && buf[start] == ' ') start++
        miniLen = 0
        for (k in start until valLen[id]) {
            val c = buf[k]
            // drop unit letters to keep it short inside the ring (label shows the metric)
            if (c == '%' || c == 'G' || c == 'H' || c == 'z' || c == '°' || c == 'C') continue
            miniBuf[miniLen++] = c
        }
        val inner = d - ringPaint.strokeWidth * 2.5f
        miniPaint.textSize = min(textPx, inner / max(2, miniLen) / 0.6f)
        miniPaint.color = valColor[id]
        val fm = miniPaint.fontMetrics
        val cy = padY + d / 2 - (fm.ascent + fm.descent) / 2
        canvas.drawText(miniBuf, 0, miniLen, padX + d / 2, cy, miniPaint)
        labelPaint.color = C.DIM
        canvas.drawText(miniLabel[id], padX + d + charW * 0.6f, padY + d / 2 + ascent / 2 - lineH * 0.1f, labelPaint)
    }

    private fun drawGraph(canvas: Canvas) {
        val rows = min(n, 3)
        var slot = 0
        for (i in 0 until rows) slot = max(slot, slotW[order[i]])
        val sparkX0 = padX + charW * 5
        val sparkW = charW * SPARK_CHARS
        val valueRight = contentW - padX
        for (i in 0 until rows) {
            val id = order[i]
            val rowTop = padY + i * lineH * ROW
            val y = rowTop + ascent
            labelPaint.color = if (avail[id]) metricColor[id] else C.DIM
            canvas.drawText(label[id], padX, y, labelPaint)
            // sparkline from the ring buffer (Path is reset, never reallocated)
            val top = rowTop + lineH * 0.15f
            val bottom = rowTop + lineH * 0.9f
            path.reset()
            var started = false
            if (histCount > 1) {
                val step = sparkW / (HIST - 1)
                val first = HIST - histCount
                for (k in 0 until histCount) {
                    val v = hist[id][(histPos + HIST - histCount + k) % HIST]
                    if (v.isNaN()) { started = false; continue }
                    val px = sparkX0 + (first + k) * step
                    val py = bottom - (bottom - top) * v.coerceIn(0f, 1f)
                    if (!started) { path.moveTo(px, py); started = true } else path.lineTo(px, py)
                }
            }
            sparkPaint.color = valColor[id]
            canvas.drawPath(path, sparkPaint)
            valuePaint.color = valColor[id]
            canvas.drawText(valBuf[id], 0, valLen[id], valueRight - valLen[id] * charW, y, valuePaint)
        }
    }

    private fun drawMenu(canvas: Canvas, w: Float, h: Float) {
        val top = menuTop + padY * 0.5f
        rect.set(0f, top, w, h)
        canvas.drawRoundRect(rect, radius, radius, menuBgPaint)
        borderPaint.color = C.PRIMARY_DIM
        rect.inset(borderPaint.strokeWidth / 2, borderPaint.strokeWidth / 2)
        canvas.drawRoundRect(rect, radius, radius, borderPaint)
        val y = top + padY + ascent
        var x = padX
        x = drawMenuItem(canvas, 0, MENU_MOVE, x, y, C.CPU)
        labelPaint.color = C.DIM; canvas.drawText(SEP, x, y, labelPaint); x += SEP.length * charW
        x = drawMenuItem(canvas, 1, if (cfg.collapsed) MENU_EXPAND else MENU_COLLAPSE, x, y, C.TEXT)
        labelPaint.color = C.DIM; canvas.drawText(SEP, x, y, labelPaint); x += SEP.length * charW
        drawMenuItem(canvas, 2, MENU_OPEN, x, y, C.TEXT)
    }

    private fun drawMenuItem(canvas: Canvas, i: Int, s: String, x: Float, y: Float, color: Int): Float {
        labelPaint.color = color
        canvas.drawText(s, x, y, labelPaint)
        menuX0[i] = x
        menuX1[i] = x + s.length * charW
        return menuX1[i]
    }

    // ===================================================================== touch (unlocked mode)

    private val slop = ViewConfiguration.get(context).scaledTouchSlop
    private var downX = 0f
    private var downY = 0f
    private var dragging = false
    private var longPressed = false
    private val longPress = Runnable {
        longPressed = true
        setMenu(true)
        performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS)
    }
    private val closeMenu = Runnable { setMenu(false) }
    private val endMoveHighlight = Runnable { moveHighlight = false; invalidate() }

    private fun setMenu(open: Boolean) {
        if (menuOpen == open) return
        menuOpen = open
        removeCallbacks(closeMenu)
        if (open) postDelayed(closeMenu, 5000)
        relayout()
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = e.rawX; downY = e.rawY
                dragging = false; longPressed = false
                postDelayed(longPress, ViewConfiguration.getLongPressTimeout().toLong())
            }
            MotionEvent.ACTION_MOVE -> {
                val dx = e.rawX - downX
                val dy = e.rawY - downY
                // Press-and-hold then move must still drag (people instinctively "pick up" the
                // HUD), so a long press only blocks dragging until the finger actually moves.
                val threshold = if (longPressed) slop * 2 else slop
                if (!dragging && (abs(dx) > threshold || abs(dy) > threshold)) {
                    dragging = true
                    removeCallbacks(longPress)
                    if (menuOpen) setMenu(false)
                    cb.onDragStart()
                }
                if (dragging) cb.onDragBy(dx.toInt(), dy.toInt())
            }
            MotionEvent.ACTION_UP -> {
                removeCallbacks(longPress)
                if (dragging) {
                    cb.onDragEnd()
                } else if (!longPressed) {
                    if (menuOpen && e.y >= menuTop) {
                        handleMenuTap(e.x)
                    } else if (menuOpen) {
                        setMenu(false)
                    } else {
                        cb.onToggleCollapse()
                    }
                }
                dragging = false
            }
            MotionEvent.ACTION_CANCEL -> {
                removeCallbacks(longPress)
                if (dragging) cb.onDragEnd()
                dragging = false
            }
        }
        return true
    }

    private fun handleMenuTap(x: Float) {
        val pad = charW
        when {
            x >= menuX0[0] - pad && x <= menuX1[0] + pad -> {
                setMenu(false)
                moveHighlight = true
                removeCallbacks(endMoveHighlight)
                postDelayed(endMoveHighlight, 3000)
                invalidate()
            }
            x >= menuX0[1] - pad && x <= menuX1[1] + pad -> { setMenu(false); cb.onToggleCollapse() }
            x >= menuX0[2] - pad && x <= menuX1[2] + pad -> { setMenu(false); cb.onOpenApp() }
        }
    }

    // Must stay below every property declaration: Kotlin runs property initializers and init
    // blocks in source order, and applyConfig() uses the formatting buffers declared above.
    init {
        applyConfig(HudConfig.DEFAULT)
    }

    override fun onDetachedFromWindow() {
        removeCallbacks(longPress); removeCallbacks(closeMenu); removeCallbacks(endMoveHighlight)
        super.onDetachedFromWindow()
    }

    companion object {
        private const val HIST = 30
        private const val SPARK_CHARS = 10
        private const val ROW = 1.2f
    }
}
