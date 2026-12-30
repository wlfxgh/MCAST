package com.mine.mcast

import android.Manifest
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.os.Process
import android.provider.MediaStore
import android.util.Log
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.charset.StandardCharsets
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** Rolling sanitized file logger and Downloads ZIP exporter for Android troubleshooting. */
internal object AppLog {
    private const val MAX_BYTES = 512L * 1024L
    private const val TAIL_BYTES = 256 * 1024
    private val lock = Any()
    @Volatile private var logDir: File? = null

    private val lineFmt = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS'Z'", Locale.US).apply {
        timeZone = TimeZone.getTimeZone("UTC")
    }
    private val zipFmt = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).apply {
        timeZone = TimeZone.getTimeZone("UTC")
    }

    fun init(context: Context) {
        if (logDir != null) return
        synchronized(lock) {
            if (logDir == null) {
                logDir = File(context.applicationContext.filesDir, "logs").apply { mkdirs() }
            }
        }
    }

    fun i(tag: String, msg: String) {
        Log.i(tag, msg)
        append("I", tag, msg, null)
    }

    fun w(tag: String, msg: String, t: Throwable? = null) {
        if (t != null) Log.w(tag, msg, t) else Log.w(tag, msg)
        append("W", tag, msg, t)
    }

    fun e(tag: String, msg: String, t: Throwable? = null) {
        if (t != null) Log.e(tag, msg, t) else Log.e(tag, msg)
        append("E", tag, msg, t)
    }

    private fun append(level: String, tag: String, msg: String, t: Throwable?) {
        val dir = logDir ?: return
        val ts = synchronized(lineFmt) { lineFmt.format(Date()) }
        val clean = msg.replace('\r', ' ').replace('\n', ' ')
        val extra = if (t != null) " | ${t.javaClass.simpleName}: ${t.message ?: ""}" else ""
        val line = "[$ts] [$level/$tag] $clean$extra\n"
        synchronized(lock) {
            try {
                if (!dir.exists()) dir.mkdirs()
                val f = File(dir, "mcast-mobile.log")
                if (f.exists() && f.length() >= MAX_BYTES) {
                    val bak = File(dir, "mcast-mobile.log.1")
                    bak.delete()
                    f.renameTo(bak)
                }
                f.appendText(line, StandardCharsets.UTF_8)
            } catch (_: Throwable) {}
        }
    }

    private fun readTail(f: File): ByteArray? {
        return try {
            if (!f.exists()) return null
            val all = f.readBytes()
            if (all.size <= TAIL_BYTES) all else all.copyOfRange(all.size - TAIL_BYTES, all.size)
        } catch (_: Throwable) {
            null
        }
    }

    private fun collectLogcat(): ByteArray {
        return try {
            val pid = Process.myPid().toString()
            val proc = ProcessBuilder("logcat", "-d", "-t", "500", "-v", "threadtime", "--pid=$pid")
                .redirectErrorStream(true)
                .start()
            val out = ByteArrayOutputStream()
            val reader = Thread {
                try { proc.inputStream.copyTo(out) } catch (_: Throwable) {}
            }.apply { start() }
            val ok = proc.waitFor(2, TimeUnit.SECONDS)
            if (!ok) proc.destroyForcibly()
            reader.join(500)
            val bytes = out.toByteArray()
            if (bytes.isNotEmpty()) bytes else "(empty logcat)\n".toByteArray(StandardCharsets.UTF_8)
        } catch (t: Throwable) {
            "(logcat unavailable: ${t.javaClass.simpleName})\n".toByteArray(StandardCharsets.UTF_8)
        }
    }

    private fun buildSummary(context: Context): String {
        val pkg = try {
            context.packageManager.getPackageInfo(context.packageName, 0)
        } catch (_: Throwable) {
            null
        }
        @Suppress("DEPRECATION")
        val verCode = if (Build.VERSION.SDK_INT >= 28) pkg?.longVersionCode ?: 0L else pkg?.versionCode?.toLong() ?: 0L
        val verName = pkg?.versionName ?: "unknown"
        val hasNearby = context.checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) == PackageManager.PERMISSION_GRANTED
        val hasBt = context.checkSelfPermission(Manifest.permission.BLUETOOTH_ADVERTISE) == PackageManager.PERMISSION_GRANTED
        val hasAudio = context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        val hasNotif = context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        val wifiOn = try {
            context.getSystemService(WifiManager::class.java)?.isWifiEnabled ?: false
        } catch (_: Throwable) { false }
        val locOn = try {
            context.getSystemService(LocationManager::class.java)?.isLocationEnabled ?: false
        } catch (_: Throwable) { false }
        val paired = Identity.lastPairId(context) != null
        val ts = synchronized(lineFmt) { lineFmt.format(Date()) }
        return buildString {
            appendLine("MCAST Android Diagnostic Summary")
            appendLine("App Version: $verName ($verCode)")
            appendLine("Exported (UTC): $ts")
            appendLine("Android: ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT})")
            appendLine("Device: ${Build.MANUFACTURER} / ${Build.BRAND} / ${Build.MODEL} / ${Build.DEVICE}")
            appendLine("ABIs: ${Build.SUPPORTED_ABIS.joinToString(", ")}")
            appendLine("Transport Mode: ${CastService.transportMode}")
            appendLine("State: ${CastService.state}")
            appendLine("Status: ${CastService.status.replace('\n', ' ')}")
            appendLine("FileOnly: ${CastService.fileOnly}")
            appendLine("Hotspot Active: ${CastService.hotspotActive}")
            appendLine("Paired: $paired")
            appendLine("Permissions: nearby=$hasNearby btAdv=$hasBt audio=$hasAudio notif=$hasNotif accessibility=${ControlService.instance != null}")
            appendLine("Radios: wifi=$wifiOn location=$locOn")
        }
    }

    /** Writes a sanitized ZIP archive into `Download/MCAST/` and returns `(fileName, contentUri)`. */
    fun exportRecentLogs(context: Context): Pair<String, Uri>? {
        init(context)
        val stamp = synchronized(zipFmt) { zipFmt.format(Date()) }
        val fileName = "mcast-android-logs-$stamp.zip"
        val summary = buildSummary(context).toByteArray(StandardCharsets.UTF_8)
        val mainBytes: ByteArray?
        val bakBytes: ByteArray?
        synchronized(lock) {
            val dir = logDir
            mainBytes = dir?.let { readTail(File(it, "mcast-mobile.log")) }
            bakBytes = dir?.let { readTail(File(it, "mcast-mobile.log.1")) }
        }
        val logcatBytes = collectLogcat()

        return try {
            val resolver = context.contentResolver
            val cv = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/zip")
                put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/MCAST")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv) ?: return null
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    ZipOutputStream(out).use { zos ->
                        zos.putNextEntry(ZipEntry("summary.txt"))
                        zos.write(summary)
                        zos.closeEntry()

                        zos.putNextEntry(ZipEntry("mcast-mobile.log"))
                        zos.write(mainBytes ?: "(no log entries yet)\n".toByteArray(StandardCharsets.UTF_8))
                        zos.closeEntry()

                        if (bakBytes != null) {
                            zos.putNextEntry(ZipEntry("mcast-mobile.log.1"))
                            zos.write(bakBytes)
                            zos.closeEntry()
                        }

                        zos.putNextEntry(ZipEntry("logcat-recent.txt"))
                        zos.write(logcatBytes)
                        zos.closeEntry()
                    }
                } ?: throw IllegalStateException("output stream null")
                cv.clear()
                cv.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, cv, null, null)
                fileName to uri
            } catch (t: Throwable) {
                resolver.delete(uri, null, null)
                throw t
            }
        } catch (t: Throwable) {
            e("mcast", "export logs failed", t)
            null
        }
    }
}
