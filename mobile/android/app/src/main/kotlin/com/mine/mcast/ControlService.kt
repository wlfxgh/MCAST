package com.mine.mcast

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.accessibilityservice.InputMethod
import android.content.Intent
import android.graphics.Path
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.DisplayMetrics
import android.view.Display
import android.view.KeyEvent
import android.view.ViewConfiguration
import android.view.accessibility.AccessibilityEvent
import java.nio.charset.StandardCharsets
import java.util.ArrayDeque
import java.util.Locale
import kotlin.math.hypot
import kotlin.math.roundToInt

class ControlService : AccessibilityService() {
    companion object {
        @Volatile var instance: ControlService? = null
        private const val MIN_TAP = 40L
    }

    private val h = Handler(Looper.getMainLooper())
    private var stroke: GestureDescription.StrokeDescription? = null
    private var busy = false
    private var down = false
    private var releasing = false
    private var moved = false
    private var scrolling = false
    private var recovered = false
    private var x = 0f
    private var y = 0f
    private var tx = 0f
    private var ty = 0f
    private var ox = 0f
    private var oy = 0f
    private var slop = 0f
    private var downAt = 0L
    private var segAt = 0L
    private var gen = 0
    private var scrollAcc = 0
    private var sx = 0f
    private var sy = 0f
    private val queued = ArrayDeque<ByteArray>()

    override fun onServiceConnected() {
        instance = this
        CastService.notifyUi()
    }

    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }

    override fun onUnbind(intent: Intent?): Boolean {
        instance = null
        return super.onUnbind(intent)
    }

    override fun onAccessibilityEvent(e: AccessibilityEvent) {
        val clip = Clip.instance ?: return
        if (e.eventType != AccessibilityEvent.TYPE_VIEW_CLICKED) return
        val sb = StringBuilder()
        for (t in e.text) if (t != null) sb.append(t)
        if (e.contentDescription != null) sb.append(e.contentDescription)
        val s = sb.toString().trim().lowercase(Locale.ROOT)
        if (s.isEmpty() || s.length > 12) return
        if (s.contains("复制") || s.contains("拷贝") || s.contains("剪切") || s == "copy" || s == "cut") {
            clip.copied(250)
        }
    }

    override fun onInterrupt() {}

    fun handle(m: ByteArray) {
        if (m.isEmpty()) return
        h.post {
            if (queued.isNotEmpty() || (m[0].toInt() == 1 && finishing())) {
                queued.add(m)
            } else {
                apply(m)
            }
        }
    }

    fun release() {
        h.post {
            queued.clear()
            if (down) up(tx, ty)
        }
    }

    private fun finishing(): Boolean = (busy && !down && !scrolling) || (down && releasing)

    private fun drain() {
        while (queued.isNotEmpty()) {
            if (queued.peek()?.get(0)?.toInt() == 1 && finishing()) return
            queued.poll()?.let(::apply)
        }
    }

    private fun u16(m: ByteArray, i: Int): Int = ((m[i].toInt() and 0xff) shl 8) or (m[i + 1].toInt() and 0xff)

    @Suppress("DEPRECATION")
    private fun metrics(): DisplayMetrics {
        val d = DisplayMetrics()
        getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY).getRealMetrics(d)
        return d
    }

    private fun apply(m: ByteArray) {
        val t = m[0].toInt() and 0xff
        if ((t == 1 || t == 2 || t == 4 || t == 7) && m.size < 5) return
        val d = metrics()
        val px = if (m.size >= 5) (u16(m, 1) / 65535f * (d.widthPixels - 1)).roundToInt().toFloat() else 0f
        val py = if (m.size >= 5) (u16(m, 3) / 65535f * (d.heightPixels - 1)).roundToInt().toFloat() else 0f
        when (t) {
            1 -> {
                slop = ViewConfiguration.get(this).scaledTouchSlop * 0.5f
                recovered = false
                press(px, py)
            }
            7 -> if (down && !releasing) {
                target(px, py)
                if (!busy) next()
            }
            2 -> if (down) up(px, py)
            3 -> if (m.size >= 2) {
                val a = when (m[1].toInt()) {
                    1 -> GLOBAL_ACTION_BACK
                    2 -> GLOBAL_ACTION_HOME
                    else -> GLOBAL_ACTION_RECENTS
                }
                performGlobalAction(a)
            }
            4 -> if (m.size >= 7) {
                scrollAcc += u16(m, 5).toShort()
                sx = px
                sy = py
                flushScroll()
            }
            5 -> text(String(m, 1, m.size - 1, StandardCharsets.UTF_8))
            6 -> if (m.size >= 3) key(u16(m, 1))
            13 -> if (m.size >= 2) edit(m[1].toInt())
        }
    }

    private fun press(px: Float, py: Float) {
        gen++
        scrolling = false
        down = true
        releasing = false
        moved = false
        ox = px; x = px; tx = px
        oy = py; y = py; ty = py
        downAt = SystemClock.uptimeMillis()
        segAt = downAt
        val p = Path().apply { moveTo(x, y) }
        val s = GestureDescription.StrokeDescription(p, 0, 1, true)
        stroke = s
        dispatch(s)
    }

    private fun target(px: Float, py: Float) {
        if (!moved && hypot((px - ox).toDouble(), (py - oy).toDouble()) < slop) return
        moved = true
        tx = px
        ty = py
    }

    private fun up(px: Float, py: Float) {
        target(px, py)
        releasing = true
        val held = SystemClock.uptimeMillis() - downAt
        if (held < MIN_TAP) {
            val g = gen
            h.postDelayed({ if (g == gen && !busy) next() }, MIN_TAP - held)
            return
        }
        if (!busy) next()
    }

    private fun next() {
        val current = stroke ?: return
        if (!down) return
        val now = SystemClock.uptimeMillis()
        val still = tx == x && ty == y
        if (!releasing && still) return
        if (releasing && now - downAt < MIN_TAP) return
        val p = Path().apply {
            moveTo(x, y)
            if (!still) lineTo(tx, ty)
        }
        x = tx
        y = ty
        val last = releasing
        val dur = if (still) 1L else maxOf(4L, minOf(16L, now - segAt))
        segAt = now
        val s = current.continueStroke(p, 0, dur, !last)
        stroke = if (last) null else s
        if (last) down = false
        dispatch(s)
    }

    private fun dispatch(s: GestureDescription.StrokeDescription) {
        val g = gen
        busy = true
        val ok = dispatchGesture(
            GestureDescription.Builder().addStroke(s).build(),
            object : GestureResultCallback() {
                override fun onCompleted(gestureDescription: GestureDescription) {
                    if (g != gen) return
                    busy = false
                    scrolling = false
                    if (down) next() else { drain(); flushScroll() }
                }

                override fun onCancelled(gestureDescription: GestureDescription) {
                    if (g != gen) return
                    busy = false
                    scrolling = false
                    stroke = null
                    if (down && !releasing && !recovered) {
                        recovered = true
                        val m = moved
                        press(tx, ty)
                        moved = m
                        return
                    }
                    down = false
                    drain()
                }
            },
            h
        )
        if (!ok) {
            busy = false
            down = false
            stroke = null
            queued.clear()
        }
    }

    private fun flushScroll() {
        if (busy || down || scrollAcc == 0) return
        val d = metrics()
        val dist = maxOf(-0.4f, minOf(0.4f, scrollAcc / 120f * 0.12f)) * d.heightPixels
        scrollAcc = 0
        val y0 = maxOf(d.heightPixels * 0.25f, minOf(d.heightPixels * 0.75f, sy))
        val y1 = maxOf(1f, minOf(d.heightPixels - 2f, y0 + dist))
        val p = Path().apply {
            moveTo(sx, y0)
            lineTo(sx, y1)
        }
        gen++
        scrolling = true
        dispatch(GestureDescription.StrokeDescription(p, 0, 120, false))
    }

    private fun input(): InputMethod.AccessibilityInputConnection? =
        inputMethod?.currentInputConnection

    private fun text(s: String) {
        input()?.commitText(s, 1, null)
    }

    private fun edit(a: Int) {
        val ic = input() ?: return
        val id = when (a) {
            1 -> android.R.id.copy
            2 -> android.R.id.cut
            3 -> android.R.id.paste
            else -> android.R.id.selectAll
        }
        ic.performContextMenuAction(id)
        if (a == 1 || a == 2) Clip.instance?.copied(200)
    }

    private fun key(code: Int) {
        val ic = input() ?: return
        val now = SystemClock.uptimeMillis()
        ic.sendKeyEvent(KeyEvent(now, now, KeyEvent.ACTION_DOWN, code, 0))
        ic.sendKeyEvent(KeyEvent(now, now, KeyEvent.ACTION_UP, code, 0))
    }
}
