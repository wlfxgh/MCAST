package com.mine.mcast

import android.app.Activity
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager

/** Invisible activity that briefly acquires focus to read the clipboard on Android 10+. */
class ClipActivity : Activity() {
    private var done = false

    @Suppress("DEPRECATION")
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        window.addFlags(
            WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        )
        overridePendingTransition(0, 0)
        Handler(Looper.getMainLooper()).postDelayed({ finishRead(false) }, 800)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) finishRead(true)
    }

    @Suppress("DEPRECATION")
    private fun finishRead(ok: Boolean) {
        if (done) return
        done = true
        Clip.instance?.fromActivity(ok)
        finish()
        overridePendingTransition(0, 0)
    }
}
