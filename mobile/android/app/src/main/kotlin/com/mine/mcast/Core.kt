package com.mine.mcast

import java.nio.charset.StandardCharsets

internal object Core {
    init {
        System.loadLibrary("mcast_mobile_native")
    }

    const val EV_SIGN = 1
    const val EV_NEED_CODE = 2
    const val EV_PAIRED = 3
    const val EV_READY = 4
    const val EV_CONTROL = 5
    const val EV_NEED_KEY = 6
    const val EV_STATS = 7
    const val EV_CLOSED = 8
    const val EV_CLIPBOARD = 9
    const val EV_OPTIONS = 10
    const val EV_BITRATE = 11
    const val EV_FILE = 12

    const val OPT_CLIPBOARD = 1
    const val OPT_CONTROL = 2
    const val OPT_AUDIO = 64

    @JvmStatic external fun start(local: String, peer: String, identity: ByteArray, trusted: ByteArray, recvDir: String): Boolean
    @JvmStatic external fun stop()
    @JvmStatic external fun video(data: ByteArray, key: Boolean, w: Int, h: Int)
    @JvmStatic external fun audio(pcm: ByteArray)
    @JvmStatic external fun control(data: ByteArray)
    @JvmStatic external fun clipboard(data: ByteArray)
    @JvmStatic external fun baseBitrate(bps: Int)
    @JvmStatic external fun signature(sig: ByteArray)
    @JvmStatic external fun pairCode(code: String)
    @JvmStatic external fun sendFile(path: String, name: String)
    @JvmStatic external fun cancelFile(id: Int)
    @JvmStatic external fun blePayload(pairId: ByteArray): ByteArray
    @JvmStatic external fun poll(ms: Int): ByteArray?

    fun status(text: String) {
        val b = text.toByteArray(StandardCharsets.UTF_8)
        val m = ByteArray(b.size + 1)
        m[0] = 8
        System.arraycopy(b, 0, m, 1, b.size)
        control(m)
    }
}
