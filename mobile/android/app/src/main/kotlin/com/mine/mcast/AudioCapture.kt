package com.mine.mcast

import android.annotation.SuppressLint
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Process
import android.util.Log
import java.util.concurrent.atomic.AtomicBoolean

/** Captures device playback audio via MediaProjection in 5 ms PCM16 stereo frames. */
@SuppressLint("MissingPermission")
internal class AudioCapture(mp: MediaProjection) {
    companion object {
        private const val SAMPLE_RATE = 48_000
        private const val FRAME_BYTES = 240 * 2 * 2 // 5 ms stereo 16-bit LE
    }

    private val record: AudioRecord
    private val streaming = AtomicBoolean(true)
    private val enabled = AtomicBoolean(true)
    @Volatile private var running = true
    private var thread: Thread? = null

    init {
        val cfg = AudioPlaybackCaptureConfiguration.Builder(mp)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
            .build()
        val fmt = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(SAMPLE_RATE)
            .setChannelMask(AudioFormat.CHANNEL_IN_STEREO)
            .build()
        val minBuf = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_STEREO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        record = AudioRecord.Builder()
            .setAudioFormat(fmt)
            .setBufferSizeInBytes(maxOf(minBuf, FRAME_BYTES * 8))
            .setAudioPlaybackCaptureConfig(cfg)
            .build()
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            throw IllegalStateException("AudioRecord init failed")
        }
    }

    fun setStreaming(on: Boolean) = streaming.set(on)
    fun setEnabled(on: Boolean) = enabled.set(on)

    fun start() {
        record.startRecording()
        thread = Thread(::loop, "mcast-audio").apply { start() }
        Log.i("mcast", "audio capture started 48kHz stereo 5ms")
    }

    private fun loop() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
        val buf = ByteArray(FRAME_BYTES)
        try {
            while (running) {
                var off = 0
                while (running && off < FRAME_BYTES) {
                    val n = record.read(buf, off, FRAME_BYTES - off, AudioRecord.READ_BLOCKING)
                    if (n < 0) return
                    off += n
                }
                if (!running || off < FRAME_BYTES) break
                if (streaming.get() && enabled.get()) {
                    Core.audio(buf)
                }
            }
        } catch (t: Throwable) {
            if (running) Log.e("mcast", "audio loop", t)
        }
    }

    fun close() {
        running = false
        try { record.stop() } catch (_: Throwable) {}
        try { thread?.join(500) } catch (_: InterruptedException) {}
        thread = null
        try { record.release() } catch (_: Throwable) {}
    }
}
