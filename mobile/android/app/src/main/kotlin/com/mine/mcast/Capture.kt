package com.mine.mcast

import android.content.Context
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.DisplayMetrics
import android.util.Log
import android.util.Range
import android.view.Display
import android.view.Surface
import android.view.WindowManager
import java.util.concurrent.atomic.AtomicBoolean

/** Screen capture feeding a hardware H.264 encoder directly through its input Surface. */
internal class Capture(
    context: Context,
    private val projection: MediaProjection,
    initialMaxShort: Int = 0,
    private val onStop: () -> Unit,
) : MediaProjection.Callback(), DisplayManager.DisplayListener {
    companion object {
        private const val MIME = MediaFormat.MIMETYPE_VIDEO_AVC
        private const val FPS = 60
    }

    private val appCtx = context.applicationContext
    private val displays = context.getSystemService(DisplayManager::class.java)
    private val thread = HandlerThread("mcast-capture").apply { start() }
    private val h = Handler(thread.looper)
    private val streaming = AtomicBoolean(true)

    private var vd: VirtualDisplay? = null
    private var enc: Encoder? = null
    private var srcW = 0
    private var srcH = 0
    private var dpi = 0
    private var lastRotation = -1
    private var maxShort = initialMaxShort
    private var fps = FPS
    private var over = 0
    private var fpsAt = 0L
    private var lastBits = 0L
    @Volatile private var closed = false
    @Volatile private var rate = 1000

    private val adapt = object : Runnable {
        override fun run() {
            if (closed) return
            h.postDelayed(this, 1000)
            val rot = try { displays.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: lastRotation } catch (_: Throwable) { lastRotation }
            if (rot != lastRotation) {
                readSize()
            }
            val e = enc ?: return
            if (!streaming.get()) {
                e.takeBits()
                over = 0
                return
            }
            val actual = e.takeBits()
            lastBits = if (lastBits == 0L) actual else (lastBits + actual) / 2
            val target = e.base.toLong() * rate / 1000
            val now = SystemClock.elapsedRealtime()
            if (now - fpsAt < 5000) return
            if (rate < 1000 && actual > target * 15 / 10 && fps > 20) {
                if (++over >= 4) {
                    val want = fps * target / maxOf(1L, actual)
                    changeFps(if (fps > 30 && want >= 25) 30 else 20)
                }
                return
            }
            over = 0
            if (fps < FPS) {
                val up = if (fps < 30) 30 else FPS
                val projected = actual * up / fps
                if (rate >= 1000 || (now - fpsAt > 8000 && projected < target * 9 / 10)) {
                    changeFps(up)
                }
            }
        }
    }

    fun start() {
        h.post {
            try {
                projection.registerCallback(this, h)
                displays.registerDisplayListener(this, h)
                readSize()
                h.postDelayed(adapt, 1000)
            } catch (t: Throwable) {
                Log.e("mcast", "capture start", t)
                onStop()
            }
        }
    }

    fun setStreaming(on: Boolean) = streaming.set(on)

    fun announce() {
        h.post { enc?.let { Core.baseBitrate(it.base) } }
    }

    fun requestKey() {
        h.post { enc?.requestKey() }
    }

    fun setMaxShortSide(cap: Int) {
        h.post {
            if (cap == maxShort) return@post
            maxShort = cap
            val w = srcW
            val hh = srcH
            if (w > 0 && hh > 0) {
                srcW = 0
                resize(w, hh, dpi)
            }
        }
    }

    fun setRate(permille: Int) {
        val before = rate
        rate = permille
        h.post {
            val e = enc ?: return@post
            e.setRate(permille)
            val target = e.base.toLong() * permille / 1000
            if (permille < before && fps > 20 && lastBits > target * 18 / 10 && SystemClock.elapsedRealtime() - fpsAt > 5000) {
                val want = fps * target / maxOf(1L, lastBits)
                changeFps(if (fps > 30 && want >= 25) 30 else 20)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun readSize() {
        val d = displays.getDisplay(Display.DEFAULT_DISPLAY) ?: return
        lastRotation = d.rotation
        val m = DisplayMetrics()
        d.getRealMetrics(m)
        var w = m.widthPixels
        var hh = m.heightPixels
        try {
            val wm = appCtx.createDisplayContext(d).getSystemService(WindowManager::class.java)
            val bounds = wm?.maximumWindowMetrics?.bounds
            if (bounds != null && bounds.width() > 0 && bounds.height() > 0) {
                w = bounds.width()
                hh = bounds.height()
            }
        } catch (_: Throwable) {}
        resize(w, hh, m.densityDpi)
    }

    @Suppress("DEPRECATION")
    override fun onCapturedContentResize(w: Int, hh: Int) {
        val m = DisplayMetrics()
        displays.getDisplay(Display.DEFAULT_DISPLAY).getRealMetrics(m)
        resize(w, hh, m.densityDpi)
    }

    override fun onStop() {
        if (!closed) onStop()
    }

    override fun onDisplayAdded(id: Int) {}
    override fun onDisplayRemoved(id: Int) {}
    override fun onDisplayChanged(id: Int) {
        if (id == Display.DEFAULT_DISPLAY) readSize()
    }

    private fun changeFps(f: Int) {
        fps = f
        over = 0
        lastBits = 0
        fpsAt = SystemClock.elapsedRealtime()
        val w = srcW
        val hh = srcH
        srcW = 0
        resize(w, hh, dpi)
    }

    private fun resize(w: Int, hh: Int, newDpi: Int) {
        if (closed || (w == srcW && hh == srcH) || w <= 0 || hh <= 0) return
        srcW = w
        srcH = hh
        dpi = newDpi
        try {
            vd?.setSurface(null)
            enc?.close()
            val newEnc = Encoder.open(w, hh, fps, rate, maxShort, streaming)
            enc = newEnc
            Core.baseBitrate(newEnc.base)
            if (rate != 1000) newEnc.setRate(rate)
            if (vd == null) {
                vd = projection.createVirtualDisplay(
                    "mcast",
                    newEnc.w,
                    newEnc.h,
                    dpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                    newEnc.surface,
                    null,
                    h
                )
            } else {
                vd?.resize(newEnc.w, newEnc.h, dpi)
                vd?.setSurface(newEnc.surface)
            }
        } catch (t: Throwable) {
            Log.e("mcast", "capture resize", t)
            onStop()
        }
    }

    fun close() {
        closed = true
        h.post {
            try { projection.unregisterCallback(this) } catch (_: Throwable) {}
            try { displays.unregisterDisplayListener(this) } catch (_: Throwable) {}
            vd?.release()
            enc?.close()
            vd = null
            enc = null
            try { projection.stop() } catch (_: Throwable) {}
            thread.quitSafely()
        }
    }

    private class Encoder(
        private val codec: MediaCodec,
        val surface: Surface,
        val w: Int,
        val h: Int,
        val base: Int,
        private val range: Range<Int>,
        private val streaming: AtomicBoolean,
    ) {
        companion object {
            fun open(sw: Int, sh: Int, fps: Int, rate: Int, maxShort: Int, streaming: AtomicBoolean): Encoder {
                var last: Exception? = null
                for (info in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos) {
                    if (!info.isEncoder || !info.isHardwareAccelerated) continue
                    if (info.supportedTypes.none { it.equals(MIME, ignoreCase = true) }) continue
                    val caps = info.getCapabilitiesForType(MIME)
                    val v = caps.videoCapabilities
                    val size = chooseSize(v, sw, sh, maxShort) ?: continue
                    for (extra in booleanArrayOf(true, false)) {
                        var c: MediaCodec? = null
                        try {
                            c = MediaCodec.createByCodecName(info.name)
                            val f = format(caps, size[0], size[1], fps, extra)
                            val base = f.getInteger(MediaFormat.KEY_BIT_RATE)
                            f.setInteger(MediaFormat.KEY_BIT_RATE, v.bitrateRange.clamp((base.toLong() * rate / 1000).toInt()))
                            f.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                            f.setFloat(MediaFormat.KEY_MAX_FPS_TO_ENCODER, fps.toFloat())
                            c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                            val s = c.createInputSurface()
                            c.start()
                            Log.i("mcast", "encoder ${info.name} ${size[0]}x${size[1]} fps=$fps")
                            return Encoder(c, s, size[0], size[1], base, v.bitrateRange, streaming)
                        } catch (e: Exception) {
                            last = e
                            c?.release()
                        }
                    }
                }
                throw last ?: IllegalStateException("no hardware H.264 encoder")
            }

            private fun chooseSize(v: MediaCodecInfo.VideoCapabilities, sw: Int, sh: Int, maxShort: Int): IntArray? {
                val aw = maxOf(2, v.widthAlignment)
                val ah = maxOf(2, v.heightAlignment)
                val shortSide = minOf(sw, sh)
                var s = if (maxShort > 0 && shortSide > maxShort) maxShort.toDouble() / shortSide else 1.0
                while (s >= 0.3) {
                    val w = (Math.round(sw * s).toInt() / aw) * aw
                    val h = (Math.round(sh * s).toInt() / ah) * ah
                    if (w > 0 && h > 0 && v.areSizeAndRateSupported(w, h, FPS.toDouble())) {
                        return intArrayOf(w, h)
                    }
                    s -= 0.05
                }
                return null
            }

            private fun format(caps: MediaCodecInfo.CodecCapabilities, w: Int, h: Int, fps: Int, extra: Boolean): MediaFormat {
                val f = MediaFormat.createVideoFormat(MIME, w, h)
                f.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                val px = w.toDouble() * h / (1368.0 * 3192.0)
                val bitrate = caps.videoCapabilities.bitrateRange.clamp(maxOf(2_000_000, (16_000_000 * px).toInt()))
                f.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                f.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 15)
                f.setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
                f.setInteger(MediaFormat.KEY_PRIORITY, 0)
                f.setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 50_000)
                f.setFloat(MediaFormat.KEY_MAX_FPS_TO_ENCODER, fps.toFloat())
                val e = caps.encoderCapabilities
                if (e.isBitrateModeSupported(MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_VBR)) {
                    f.setInteger(MediaFormat.KEY_BITRATE_MODE, MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_VBR)
                }
                if (extra) {
                    f.setInteger(MediaFormat.KEY_VIDEO_QP_I_MIN, 22)
                    f.setInteger(MediaFormat.KEY_VIDEO_QP_P_MIN, 22)
                    f.setInteger(MediaFormat.KEY_LATENCY, 1)
                    f.setInteger(MediaFormat.KEY_OPERATING_RATE, fps)
                    if (caps.isFeatureSupported(MediaCodecInfo.CodecCapabilities.FEATURE_LowLatency)) {
                        f.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
                    }
                }
                return f
            }
        }

        private val bits = java.util.concurrent.atomic.AtomicLong()
        @Volatile private var running = true
        private val reader = Thread(::loop, "mcast-encoder").apply { start() }

        fun takeBits(): Long = bits.getAndSet(0)

        fun setRate(permille: Int) {
            try {
                val bps = range.clamp((base.toLong() * permille / 1000).toInt())
                codec.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, bps) })
            } catch (_: Throwable) {}
        }

        fun requestKey() {
            try {
                codec.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) })
            } catch (_: Throwable) {}
        }

        private fun loop() {
            val bi = MediaCodec.BufferInfo()
            var cfg: ByteArray? = null
            try {
                while (running) {
                    val idx = codec.dequeueOutputBuffer(bi, 50_000)
                    if (idx < 0) continue
                    val b = codec.getOutputBuffer(idx)
                    var d = ByteArray(bi.size)
                    if (b != null) {
                        b.position(bi.offset)
                        b.get(d)
                    }
                    codec.releaseOutputBuffer(idx, false)
                    if ((bi.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                        cfg = d
                        continue
                    }
                    if (d.isEmpty() || !streaming.get()) continue
                    val key = (bi.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0
                    val c = cfg
                    if (key && c != null) {
                        d = c + d
                    }
                    bits.addAndGet(d.size * 8L)
                    Core.video(d, key, w, h)
                }
            } catch (t: Throwable) {
                if (running) Log.e("mcast", "encoder loop", t)
            }
        }

        fun close() {
            running = false
            try { reader.join(1000) } catch (_: InterruptedException) {}
            try { codec.stop() } catch (_: Throwable) {}
            codec.release()
            surface.release()
        }
    }
}
