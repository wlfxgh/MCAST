package com.mine.mcast

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import java.nio.charset.StandardCharsets

internal class Clip private constructor(c: Context) : ClipboardManager.OnPrimaryClipChangedListener {
    companion object {
        @Volatile var instance: Clip? = null
        var focused = false

        fun open(c: Context) {
            val clip = Clip(c.applicationContext)
            instance = clip
            clip.h.post { clip.cm.addPrimaryClipChangedListener(clip) }
        }

        fun close() {
            val clip = instance
            instance = null
            clip?.h?.post { clip.cm.removePrimaryClipChangedListener(clip) }
        }
    }

    private val cm = c.getSystemService(ClipboardManager::class.java)
    private val h = Handler(Looper.getMainLooper())
    private var last: String? = null
    private var known = false
    private var enabled = false
    private var reading = 0L
    private var forward = false

    fun enable(on: Boolean) {
        h.post {
            if (on && !enabled) {
                enabled = true
                known = false
                if (focused) read(false)
            }
            enabled = on
        }
    }

    fun write(s: String) {
        h.post {
            if (!enabled) return@post
            last = s
            known = true
            cm.setPrimaryClip(ClipData.newPlainText("MCAST", s))
        }
    }

    fun copied(delay: Long) {
        h.postDelayed({
            if (!enabled) return@postDelayed
            known = true
            read(true)
        }, delay)
    }

    override fun onPrimaryClipChanged() {
        if (enabled && focused) read(true)
    }

    private fun current(): String? {
        val d = cm.primaryClip ?: return null
        if (d.itemCount == 0) return null
        val desc = d.description
        if (desc?.extras?.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE) == true) return null
        return d.getItemAt(0).text?.toString()
    }

    private fun read(fwd: Boolean) {
        if (focused) {
            take(current(), fwd)
            return
        }
        val svc = ControlService.instance ?: return
        val now = SystemClock.uptimeMillis()
        if (reading != 0L && now - reading < 1500) {
            forward = forward || fwd
            return
        }
        reading = now
        forward = fwd
        try {
            svc.startActivity(
                Intent(svc, ClipActivity::class.java).addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_NO_ANIMATION or
                        Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                )
            )
        } catch (t: Throwable) {
            reading = 0
            Log.w("mcast", "clip activity", t)
        }
    }

    fun fromActivity(ok: Boolean) {
        reading = 0
        if (!ok) return
        take(current(), forward)
    }

    private fun take(s: String?, fwd: Boolean) {
        if (!enabled) return
        if (!known) {
            known = true
            last = s
            return
        }
        if (!fwd || s.isNullOrEmpty() || s == last) return
        last = s
        val b = s.toByteArray(StandardCharsets.UTF_8)
        if (b.size > 64 * 1024) return
        Core.clipboard(b)
    }
}
