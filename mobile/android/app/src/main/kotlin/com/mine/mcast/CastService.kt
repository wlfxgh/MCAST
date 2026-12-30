package com.mine.mcast

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.projection.MediaProjectionManager
import android.net.ConnectivityManager
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.net.wifi.WpsInfo
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pGroup
import android.net.wifi.p2p.WifiP2pInfo
import android.net.wifi.p2p.WifiP2pManager
import android.os.Environment
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.provider.MediaStore
import android.util.Base64
import android.util.Log
import android.widget.Toast
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.net.NetworkInterface
import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import java.security.SecureRandom
import java.util.Collections
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

@SuppressLint("MissingPermission")
class CastService : Service() {
    companion object {
        const val IDLE = 0
        const val LINKING = 1
        const val NEED_CODE = 2
        const val READY = 3
        const val CASTING = 4

        @Volatile var state = IDLE
        @Volatile var status = "未连接"
        @Volatile var stats = ""
        @Volatile var fileStatus = ""
        @Volatile var transportMode = 0
        @Volatile var language = 0
        @Volatile var fileOnly = false
        @Volatile var pendingCastRequest = false
        @Volatile var hotspotActive = false
        @Volatile var hotspotSsid = ""
        @Volatile var hotspotPass = ""
        @Volatile var hotspotError = ""
        @Volatile var listener: (() -> Unit)? = null
        private val main = Handler(Looper.getMainLooper())
        private var lastToast: Toast? = null

        fun toast(c: Context, msg: String, long: Boolean = false) {
            val appCtx = c.applicationContext
            main.post {
                try {
                    lastToast?.cancel()
                    val t = Toast.makeText(
                        appCtx,
                        msg,
                        if (long) Toast.LENGTH_LONG else Toast.LENGTH_SHORT,
                    )
                    lastToast = t
                    t.show()
                } catch (_: Throwable) {}
            }
        }

        fun set(s: Int, text: String) {
            state = s
            status = text
            AppLog.i("mcast", "state $s $text")
            notifyUi()
        }

        fun notifyUi() {
            main.post { listener?.invoke() }
        }

        fun start(c: Context, mode: Int = 0, manualIp: String = "", fileOnly: Boolean = false) {
            c.startForegroundService(
                Intent(c, CastService::class.java)
                    .setAction("start")
                    .putExtra("mode", mode)
                    .putExtra("manualIp", manualIp)
                    .putExtra("fileOnly", fileOnly)
            )
        }

        fun startHotspot(c: Context) {
            c.startForegroundService(Intent(c, CastService::class.java).setAction("start_hotspot"))
        }

        fun stopHotspot(c: Context) {
            c.startService(Intent(c, CastService::class.java).setAction("stop_hotspot"))
        }

        fun stop(c: Context) {
            c.startService(Intent(c, CastService::class.java).setAction("stop"))
        }

        fun captureDenied(c: Context) {
            c.startService(Intent(c, CastService::class.java).setAction("capture_denied"))
        }
    }

    @Volatile private var stopping = false
    private var pendingRestart = false
    private var activeMode = 0
    private var activeManualIp = ""
    private var activeFileOnly = false
    private var hotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var worker: Thread? = null
    private var wifi: WifiP2pManager? = null
    private var ch: WifiP2pManager.Channel? = null
    private var p2pThread: HandlerThread? = null
    private var p2p: Handler? = null
    @Volatile private var capture: Capture? = null
    @Volatile private var audioCapture: AudioCapture? = null
    private var identity: Identity? = null
    private var ble: Ble? = null
    private var pcAddress: String? = null
    private var freq = 0
    private var owner = false
    private var options = 127
    @Volatile private var maxShortSide = 0
    private var switchTo = 0
    private var currentPairId: ByteArray? = null
    private var foundDirectPcName: String? = null
    private var lastDirectError: String? = null
    private fun en(): Boolean = L10n.isEnglish(language)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        AppLog.init(this)
        if (intent == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        when (intent.action) {
            "stop" -> {
                shutdown(L10n.pick(en(), "已断开", "Disconnected"))
                return START_NOT_STICKY
            }
            "start_hotspot" -> {
                startForeground(1, note(L10n.pick(en(), "正在开启本地热点", "Starting local hotspot")), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
                enableLocalHotspot()
                return START_NOT_STICKY
            }
            "stop_hotspot" -> {
                disableLocalHotspot()
                if (worker == null && state == IDLE) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
                return START_NOT_STICKY
            }
            "capture_denied" -> {
                pendingCastRequest = false
                if (state == READY && activeFileOnly) {
                    startForeground(
                        1,
                        note(L10n.pick(en(), "文件传输已连接", "Connected for file transfer")),
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                    )
                    Core.status("已连接（文件传输模式）")
                } else if (state == READY) {
                    Core.status("已连接\n未允许录屏，仍可互传文件")
                }
                return START_NOT_STICKY
            }
            "capture" -> {
                pendingCastRequest = false
                val hasAudio = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                var fgsType = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                if (hasAudio) fgsType = fgsType or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                startForeground(1, note(L10n.pick(en(), "正在投屏", "Casting")), fgsType)
                val data = intent.getParcelableExtra("data", Intent::class.java)
                val mp = data?.let {
                    getSystemService(MediaProjectionManager::class.java)
                        .getMediaProjection(intent.getIntExtra("code", 0), it)
                }
                if (mp != null && state == READY) {
                    activeFileOnly = false
                    fileOnly = false
                    val cap = Capture(this, mp, maxShortSide) { main.post { shutdown(L10n.pick(en(), "投屏已结束", "Casting ended")) } }
                    capture = cap
                    cap.start()
                    if (hasAudio) {
                        try {
                            val ac = AudioCapture(mp)
                            ac.setEnabled((options and Core.OPT_AUDIO) != 0)
                            ac.start()
                            audioCapture = ac
                        } catch (t: Throwable) {
                            Log.w("mcast", "audio capture unavailable", t)
                            audioCapture = null
                        }
                    }
                    set(CASTING, L10n.pick(en(), "正在投屏", "Casting"))
                    val missing = mutableListOf<String>()
                    if (!hasAudio) missing.add(L10n.pick(en(), "未授予系统声音权限", "Audio permission missing"))
                    if (ControlService.instance == null) missing.add(L10n.pick(en(), "未开启无障碍操控", "Accessibility control off"))
                    if (missing.isNotEmpty()) {
                        val sep = L10n.pick(en(), "、", ", ")
                        val suffix = L10n.pick(en(), "，部分功能将受限", "; some features limited")
                        toast(this, "${missing.joinToString(sep)}$suffix", long = true)
                    }
                }
                return START_NOT_STICKY
            }
        }
        val reqMode = intent.getIntExtra("mode", 0).coerceIn(0, 2)
        val reqIp = (intent.getStringExtra("manualIp") ?: "").trim()
        val reqFileOnly = intent.getBooleanExtra("fileOnly", false)
        activeMode = reqMode
        activeManualIp = reqIp
        activeFileOnly = reqFileOnly
        fileOnly = reqFileOnly
        pendingCastRequest = false
        transportMode = reqMode
        startForeground(1, note(L10n.pick(en(), "正在连接电脑", "Connecting to PC")), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        if (worker != null) {
            if (stopping) pendingRestart = true
            return START_NOT_STICKY
        }
        stopping = false
        pendingRestart = false
        val initStatus = when {
            reqMode == 0 -> L10n.pick(en(), "正在查找电脑", "Searching for PC")
            reqIp.isNotEmpty() -> L10n.pick(en(), "正在连接 $reqIp", "Connecting to $reqIp")
            reqMode == 2 -> L10n.pick(en(), "正在通过热点查找电脑", "Searching for PC on hotspot")
            else -> L10n.pick(en(), "正在同网查找电脑", "Searching for PC on LAN")
        }
        set(LINKING, initStatus)
        worker = Thread(::runLink, "mcast-link").apply { start() }
        return START_NOT_STICKY
    }

    private fun note(text: String): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("cast", L10n.pick(en(), "投屏", "Casting"), NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 1, Intent(this, CastService::class.java).setAction("stop"), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, "cast")
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle("MCAST")
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, L10n.pick(en(), "断开", "Disconnect"), stop).build())
            .build()
    }

    private fun runLink() {
        var reason = L10n.pick(en(), "已断开", "Disconnected")
        val mode = activeMode
        val manualIp = activeManualIp
        try {
            val id = Identity()
            identity = id
            val initial = if (mode == 0) {
                connect()
            } else {
                LanLink.discoverAndConnect(
                    this,
                    mode,
                    manualIp,
                    Identity.lastPairId(this),
                    en(),
                    { stopping },
                    { msg -> if (!stopping) set(LINKING, msg) },
                )
            } ?: run {
                val e = en()
                val msg = when {
                    stopping -> L10n.pick(e, "已断开", "Disconnected")
                    mode == 0 && foundDirectPcName != null -> L10n.pick(
                        e,
                        "已发现 ${foundDirectPcName}，但直连配对失败（${lastDirectError ?: "请重试或改用同网/热点连接"}）",
                        "Found ${foundDirectPcName}, but Direct pairing failed (${lastDirectError ?: "retry or try LAN/Hotspot"})",
                    )
                    !lastDirectError.isNullOrBlank() -> lastDirectError!!
                    else -> L10n.pick(e, "没有找到电脑", "No PC found")
                }
                throw IllegalStateException(msg)
            }
            var local = initial[0]
            var peer = initial[1]
            Clip.open(this)
            set(LINKING, L10n.pick(en(), "正在建立加密连接", "Establishing encrypted link"))
            val recvDir = File(cacheDir, "mcast_recv").apply { mkdirs() }.absolutePath
            while (!stopping) {
                switchTo = 0
                if (!Core.start(local, peer, id.pub, Identity.trusted(this), recvDir)) {
                    throw IllegalStateException(L10n.pick(en(), "无法打开网络端口", "Failed to open network port"))
                }
                reason = L10n.coreReason(en(), runSession(id))
                Core.stop()
                if (mode != 0 || switchTo == 0 || stopping || ch == null) break
                val next = relink(switchTo)
                if (next == null) {
                    reason = if (stopping) L10n.pick(en(), "已断开", "Disconnected") else L10n.pick(en(), "切换信道失败", "Channel switch failed")
                    break
                }
                local = next[0]
                peer = next[1]
            }
        } catch (t: Throwable) {
            AppLog.e("mcast", "link", t)
            reason = t.message ?: t.toString()
        } finally {
            Clip.close()
            closeBle()
            Core.stop()
            ControlService.instance?.release()
            closeDirect()
            val finalReason = reason
            main.post { finish(finalReason) }
        }
    }

    private fun staFreq(): Int {
        return try {
            val cm = getSystemService(ConnectivityManager::class.java)
            val caps = cm?.getNetworkCapabilities(cm.activeNetwork)
            val info = caps?.transportInfo as? WifiInfo
            val f = info?.frequency ?: 0
            if (f > 0) return f
            @Suppress("DEPRECATION")
            val legacy = getSystemService(WifiManager::class.java)?.connectionInfo?.frequency ?: 0
            if (legacy > 0) legacy else 0
        } catch (_: Throwable) {
            0
        }
    }

    private fun sendLinkInfo(sta: Int) {
        val kind = when (activeMode) {
            2 -> 3
            1 -> 2
            else -> if (owner) 1 else 0
        }
        val f = if (activeMode == 0) freq else 0
        Core.control(
            byteArrayOf(
                9,
                kind.toByte(),
                (f shr 8).toByte(),
                f.toByte(),
                (sta shr 8).toByte(),
                sta.toByte(),
            )
        )
    }

    private fun runSession(id: Identity): String {
        var switchAt = 0L
        var readySent = false
        var lastStaFreq = 0
        var lastStaCheck = 0L
        while (!stopping) {
            if (switchAt != 0L && System.currentTimeMillis() - switchAt > 1500) return "切换信道"
            if (readySent && switchAt == 0L) {
                val nowMs = System.currentTimeMillis()
                if (nowMs - lastStaCheck >= 3000) {
                    lastStaCheck = nowMs
                    val curSta = staFreq()
                    if (curSta != lastStaFreq) {
                        lastStaFreq = curSta
                        sendLinkInfo(curSta)
                    }
                }
            }
            val e = Core.poll(100) ?: continue
            val b = e.copyOfRange(1, e.size)
            when (e[0].toInt()) {
                Core.EV_SIGN -> Core.signature(id.sign(b))
                Core.EV_NEED_CODE -> set(NEED_CODE, L10n.pick(en(), "请输入电脑上显示的配对码", "Enter the code shown on PC"))
                Core.EV_PAIRED -> if (b.size == 97) Identity.trust(this, b)
                Core.EV_READY -> {
                    if (b.size >= 32) {
                        val pid = b.copyOf(32)
                        currentPairId = pid
                        Identity.markUsed(this, pid)
                    }
                    set(if (capture == null) LINKING else CASTING, L10n.pick(en(), "正在检测连接质量", "Probing link quality"))
                    lastStaFreq = staFreq()
                    lastStaCheck = System.currentTimeMillis()
                    readySent = true
                    sendLinkInfo(lastStaFreq)
                    capture?.apply { setStreaming(false); announce(); setRate(1000) }
                    audioCapture?.setStreaming(false)
                }
                Core.EV_CONTROL -> {
                    if (b.isEmpty()) continue
                    when (b[0].toInt()) {
                        10 -> {
                            val cap = capture
                            if (cap == null) {
                                val wasFileOnly = activeFileOnly
                                val pcFileOnly = b.size >= 2 && b[1].toInt() == 1
                                if (pcFileOnly) {
                                    activeFileOnly = true
                                    fileOnly = true
                                }
                                if (activeFileOnly) {
                                    set(READY, L10n.pick(en(), "已连接，可互传文件", "Connected — ready for file transfer"))
                                    Core.status("已连接（文件传输模式）")
                                    startForeground(
                                        1,
                                        note(L10n.pick(en(), "文件传输已连接", "Connected for file transfer")),
                                        ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                                    )
                                    if (!wasFileOnly && pcFileOnly) {
                                        toast(
                                            this,
                                            L10n.pick(en(), "电脑当前为「仅传文件」模式，已跳过录屏", "PC is in File Transfer Only mode — screen capture skipped"),
                                            long = true,
                                        )
                                    }
                                } else {
                                    set(READY, L10n.pick(en(), "已连接，请允许录屏", "Connected — allow screen capture"))
                                    Core.status(
                                        if (ControlService.instance == null) "已连接\n手机尚未开启操控权限"
                                        else "已连接\n请在手机上允许录屏"
                                    )
                                }
                            } else {
                                set(CASTING, L10n.pick(en(), "正在投屏", "Casting"))
                                cap.setStreaming(true)
                                cap.requestKey()
                                audioCapture?.setStreaming(true)
                            }
                        }
                        11 -> if (activeMode == 0 && b.size >= 2) {
                            switchTo = b[1].toInt()
                            switchAt = System.currentTimeMillis()
                            capture?.setStreaming(false)
                            audioCapture?.setStreaming(false)
                            Core.control(byteArrayOf(12))
                            set(if (capture == null) LINKING else CASTING, L10n.pick(en(), "正在切换信道", "Switching channel"))
                        }
                        14 -> Clip.instance?.copied(0)
                        15 -> if (b.size >= 3) {
                            val cap = ((b[1].toInt() and 0xff) shl 8) or (b[2].toInt() and 0xff)
                            maxShortSide = cap
                            capture?.setMaxShortSide(cap)
                        }
                        16 -> if (capture == null && state == READY) {
                            pendingCastRequest = true
                            startForeground(
                                1,
                                note(L10n.pick(en(), "电脑请求开启投屏，点此允许录屏", "PC requested casting — tap to allow")),
                                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                            )
                            toast(
                                this,
                                L10n.pick(en(), "电脑请求开启投屏，请允许录屏", "PC requested casting — allow screen capture"),
                                long = true,
                            )
                            notifyUi()
                        }
                        else -> if ((options and Core.OPT_CONTROL) != 0) {
                            ControlService.instance?.handle(b)
                        }
                    }
                }
                Core.EV_NEED_KEY -> capture?.requestKey()
                Core.EV_STATS -> {
                    stats = String(b, StandardCharsets.UTF_8)
                    notifyUi()
                }
                Core.EV_CLIPBOARD -> Clip.instance?.write(String(b, StandardCharsets.UTF_8))
                Core.EV_OPTIONS -> {
                    options = ByteBuffer.wrap(b).int
                    Clip.instance?.enable((options and Core.OPT_CLIPBOARD) != 0)
                    audioCapture?.setEnabled((options and Core.OPT_AUDIO) != 0)
                    if ((options and Core.OPT_CONTROL) == 0) ControlService.instance?.release()
                }
                Core.EV_BITRATE -> capture?.setRate(ByteBuffer.wrap(b).short.toInt() and 0xffff)
                Core.EV_FILE -> handleFileEvent(String(b, StandardCharsets.UTF_8))
                Core.EV_CLOSED -> return String(b, StandardCharsets.UTF_8)
            }
        }
        return "已断开"
    }

    private fun handleFileEvent(raw: String) {
        try {
            val j = JSONObject(raw)
            val name = j.optString("name", "文件")
            val size = j.optLong("size", 0L)
            val done = j.optLong("done", 0L)
            val incoming = j.optBoolean("incoming", false)
            val st = j.optString("status", "")
            val path = j.optString("path", "")
            val error = j.optString("error", "")
            val e = en()
            when (st) {
                "queued" -> fileStatus = if (incoming) {
                    L10n.pick(e, "等待接收 $name", "Incoming $name")
                } else {
                    L10n.pick(e, "等待发送 $name", "Queued $name")
                }
                "transferring" -> {
                    val pct = if (size > 0) (done * 100 / size).coerceIn(0, 100) else 100
                    fileStatus = if (incoming) {
                        L10n.pick(e, "正在接收 $name ($pct%)", "Receiving $name ($pct%)")
                    } else {
                        L10n.pick(e, "正在发送 $name ($pct%)", "Sending $name ($pct%)")
                    }
                }
                "done" -> {
                    if (incoming && path.isNotEmpty()) {
                        val saved = saveToDownloads(File(path), name)
                        fileStatus = if (saved) {
                            L10n.pick(e, "已接收 $name → Download/MCAST", "Saved $name → Download/MCAST")
                        } else {
                            L10n.pick(e, "保存失败: $name", "Save failed: $name")
                        }
                    } else {
                        deleteIfInSendCache(path)
                        fileStatus = L10n.pick(e, "已发送 $name", "Sent $name")
                    }
                }
                "canceled" -> {
                    if (!incoming) deleteIfInSendCache(path)
                    fileStatus = L10n.pick(e, "已取消 $name", "Canceled $name")
                }
                "failed" -> {
                    if (!incoming) deleteIfInSendCache(path)
                    val localizedErr = L10n.coreReason(e, error)
                    fileStatus = if (localizedErr.isNotEmpty()) {
                        L10n.pick(e, "传输失败: $localizedErr", "Transfer failed: $localizedErr")
                    } else {
                        L10n.pick(e, "传输失败: $name", "Transfer failed: $name")
                    }
                }
            }
            notifyUi()
        } catch (t: Throwable) {
            Log.w("mcast", "file event", t)
        }
    }

    private fun deleteIfInSendCache(path: String) {
        if (path.isEmpty()) return
        try {
            val f = File(path)
            val sendDir = File(cacheDir, "mcast_send").canonicalPath
            if (f.canonicalPath.startsWith(sendDir)) {
                f.delete()
            }
        } catch (_: Throwable) {}
    }

    private fun saveToDownloads(src: File, displayName: String): Boolean {
        if (!src.exists()) return false
        return try {
            val cv = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/MCAST")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv)
                ?: return false
            try {
                contentResolver.openOutputStream(uri)?.use { out ->
                    src.inputStream().use { input -> input.copyTo(out) }
                } ?: throw IllegalStateException("output stream null")
                cv.clear()
                cv.put(MediaStore.MediaColumns.IS_PENDING, 0)
                contentResolver.update(uri, cv, null, null)
                true
            } catch (t: Throwable) {
                contentResolver.delete(uri, null, null)
                throw t
            }
        } catch (t: Throwable) {
            Log.e("mcast", "save download", t)
            false
        } finally {
            try { src.delete() } catch (_: Throwable) {}
        }
    }

    private fun shutdown(why: String) {
        pendingRestart = false
        stopping = true
        Core.stop()
        if (worker == null) finish(why)
    }

    private fun finish(why: String) {
        worker = null
        audioCapture?.close(); audioCapture = null
        capture?.close(); capture = null
        try { File(cacheDir, "mcast_send").deleteRecursively() } catch (_: Throwable) {}
        try { File(cacheDir, "mcast_recv").deleteRecursively() } catch (_: Throwable) {}
        stats = ""
        fileStatus = ""
        if (pendingRestart) {
            pendingRestart = false
            stopping = false
            val restartStatus = when {
                activeMode == 0 -> L10n.pick(en(), "正在查找电脑", "Searching for PC")
                activeManualIp.isNotEmpty() -> L10n.pick(en(), "正在连接 $activeManualIp", "Connecting to $activeManualIp")
                activeMode == 2 -> L10n.pick(en(), "正在通过热点查找电脑", "Searching for PC on hotspot")
                else -> L10n.pick(en(), "正在同网查找电脑", "Searching for PC on LAN")
            }
            set(LINKING, restartStatus)
            worker = Thread(::runLink, "mcast-link").apply { start() }
            return
        }
        stopping = false
        activeFileOnly = false
        fileOnly = false
        pendingCastRequest = false
        set(IDLE, why)
        val idleNormal = why == "已断开" || why == "未连接" || why == "投屏已结束" ||
            why == "Disconnected" || why == "Not connected" || why == "Casting ended"
        if (why.isNotBlank() && !idleNormal) {
            if (why == "握手超时" || why == "Handshake timed out") {
                toast(
                    this,
                    L10n.pick(en(), "加密握手超时，请检查电脑防火墙是否允许 MCAST 访问公用网络", "Handshake timed out. Allow MCAST on Public networks in Windows Firewall."),
                    long = true,
                )
            } else {
                toast(this, why, long = true)
            }
        }
        if (hotspotActive) {
            startForeground(1, note(L10n.pick(en(), "本地热点已开启：$hotspotSsid", "Hotspot on: $hotspotSsid")), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            return
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun enableLocalHotspot() {
        if (hotspotReservation != null) {
            hotspotActive = true
            hotspotError = ""
            notifyUi()
            return
        }
        hotspotError = ""
        val wm = getSystemService(WifiManager::class.java)
        try {
            wm.startLocalOnlyHotspot(
                object : WifiManager.LocalOnlyHotspotCallback() {
                    override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                        hotspotReservation = reservation
                        val cfg = reservation.softApConfiguration
                        val ssidBytes = cfg.wifiSsid?.bytes
                        @Suppress("DEPRECATION")
                        val ssid = if (ssidBytes != null && ssidBytes.isNotEmpty()) {
                            String(ssidBytes, StandardCharsets.UTF_8)
                        } else {
                            cfg.ssid ?: ""
                        }
                        hotspotSsid = ssid
                        hotspotPass = cfg.passphrase ?: ""
                        hotspotActive = true
                        hotspotError = ""
                        if (state == IDLE) {
                            startForeground(1, note(L10n.pick(en(), "本地热点已开启：$hotspotSsid", "Hotspot on: $hotspotSsid")), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
                        }
                        notifyUi()
                    }

                    override fun onStopped() {
                        hotspotReservation = null
                        hotspotActive = false
                        hotspotSsid = ""
                        hotspotPass = ""
                        if (worker == null && state == IDLE) {
                            stopForeground(STOP_FOREGROUND_REMOVE)
                            stopSelf()
                        }
                        notifyUi()
                    }

                    override fun onFailed(reason: Int) {
                        hotspotReservation = null
                        hotspotActive = false
                        hotspotSsid = ""
                        hotspotPass = ""
                        val e = en()
                        hotspotError = when (reason) {
                            WifiManager.LocalOnlyHotspotCallback.ERROR_INCOMPATIBLE_MODE ->
                                L10n.pick(e, "请先关闭系统个人热点，或手动开启系统热点后连接", "Turn off system hotspot first, or connect via system hotspot")
                            WifiManager.LocalOnlyHotspotCallback.ERROR_TETHERING_DISALLOWED ->
                                L10n.pick(e, "系统限制了本地热点，请手动开启系统热点", "Local hotspot blocked by system. Use system hotspot.")
                            WifiManager.LocalOnlyHotspotCallback.ERROR_NO_CHANNEL ->
                                L10n.pick(e, "当前无线信道不可用，请稍后重试", "No Wi-Fi channel available. Retry shortly.")
                            else -> L10n.pick(e, "开启本地热点失败（错误码 $reason）", "Failed to start local hotspot (code $reason)")
                        }
                        if (worker == null && state == IDLE) {
                            stopForeground(STOP_FOREGROUND_REMOVE)
                            stopSelf()
                        }
                        notifyUi()
                    }
                },
                main,
            )
        } catch (t: Throwable) {
            hotspotActive = false
            hotspotError = L10n.pick(en(), "无法开启本地热点：${t.message ?: "权限或系统限制"}", "Cannot start hotspot: ${t.message ?: "permission or system limit"}")
            if (worker == null && state == IDLE) {
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
            notifyUi()
        }
    }

    private fun disableLocalHotspot() {
        try {
            hotspotReservation?.close()
        } catch (_: Throwable) {}
        hotspotReservation = null
        hotspotActive = false
        hotspotSsid = ""
        hotspotPass = ""
        hotspotError = ""
        notifyUi()
    }

    override fun onDestroy() {
        stopping = true
        disableLocalHotspot()
        audioCapture?.close(); audioCapture = null
        capture?.close(); capture = null
        super.onDestroy()
    }

    private fun closeBle() {
        ble?.close()
        ble = null
    }

    private fun connect(): Array<String>? {
        foundDirectPcName = null
        lastDirectError = null
        val wm = getSystemService(WifiManager::class.java)
        if (wm != null && !wm.isWifiEnabled) {
            lastDirectError = L10n.pick(en(), "请先开启手机 Wi-Fi 后再直连", "Turn on Wi-Fi first for Direct mode")
            toast(this, lastDirectError!!, long = true)
            return null
        }
        openDirect()
        ble = Ble.start(this, Identity.lastPairId(this))
        return try {
            connectDirect()
        } finally {
            closeBle()
        }
    }

    private fun act(call: (WifiP2pManager.ActionListener) -> Unit): Int {
        val f = CompletableFuture<Int>()
        p2p?.post {
            try {
                call(object : WifiP2pManager.ActionListener {
                    override fun onSuccess() { f.complete(-1) }
                    override fun onFailure(r: Int) { f.complete(r) }
                })
            } catch (t: Throwable) {
                f.completeExceptionally(t)
            }
        }
        return f.get(5, TimeUnit.SECONDS)
    }

    private fun peers(): List<WifiP2pDevice> {
        val w = wifi ?: return emptyList()
        val c = ch ?: return emptyList()
        val f = CompletableFuture<List<WifiP2pDevice>>()
        p2p?.post { w.requestPeers(c) { l -> f.complete(ArrayList(l.deviceList)) } }
        return f.get(3, TimeUnit.SECONDS)
    }

    private fun group(): WifiP2pGroup? {
        val w = wifi ?: return null
        val c = ch ?: return null
        val f = CompletableFuture<WifiP2pGroup?>()
        p2p?.post { w.requestGroupInfo(c) { g -> f.complete(g) } }
        return f.get(3, TimeUnit.SECONDS)
    }

    private fun info(): WifiP2pInfo? {
        val w = wifi ?: return null
        val c = ch ?: return null
        val f = CompletableFuture<WifiP2pInfo?>()
        p2p?.post { w.requestConnectionInfo(c) { i -> f.complete(i) } }
        return f.get(3, TimeUnit.SECONDS)
    }

    private fun addr(name: String?): String? {
        if (name != null) {
            val n = try { NetworkInterface.getByName(name) } catch (_: Throwable) { null }
            if (n != null) {
                for (a in Collections.list(n.inetAddresses)) {
                    if (a is Inet4Address && !a.isLinkLocalAddress) return a.hostAddress
                }
            }
        }
        return try {
            val ifaces = NetworkInterface.getNetworkInterfaces() ?: return null
            for (n in Collections.list(ifaces)) {
                if (!n.isUp || !n.name.startsWith("p2p", ignoreCase = true)) continue
                for (a in Collections.list(n.inetAddresses)) {
                    if (a is Inet4Address && !a.isLinkLocalAddress) return a.hostAddress
                }
            }
            null
        } catch (_: Throwable) {
            null
        }
    }

    private fun tagged(d: WifiP2pDevice, kind: Char, token: ByteArray?): Boolean {
        val ies = d.vendorElements
        var want = byteArrayOf(0x02, 0x4D, 0x43, 1, 'M'.code.toByte(), 'C'.code.toByte(), 'A'.code.toByte(), 'S'.code.toByte(), kind.code.toByte())
        if (token != null) {
            want = want.copyOf(want.size + token.size)
            want[8] = 'P'.code.toByte()
            System.arraycopy(token, 0, want, 9, token.size)
        }
        for (ie in ies) {
            val bb = ie.bytes.duplicate()
            val b = ByteArray(bb.remaining())
            bb.get(b)
            if (b.size >= want.size && b.copyOf(want.size).contentEquals(want)) return true
        }
        return false
    }

    private fun openDirect() {
        val w = getSystemService(WifiP2pManager::class.java)
        val t = HandlerThread("mcast-p2p").apply { start() }
        wifi = w
        p2pThread = t
        p2p = Handler(t.looper)
        val c = w.initialize(this, t.looper, null)
        ch = c
        if (group() != null) {
            act { w.removeGroup(c, it) }
            Thread.sleep(800)
        }
    }

    private fun find(started: Long): WifiP2pDevice? {
        if (ble?.failed == true) closeBle()
        val fallback = ble == null || System.currentTimeMillis() - started > 5000
        var other: WifiP2pDevice? = null
        for (d in peers()) {
            val curBle = ble
            if (curBle != null && tagged(d, 'T', curBle.id)) return d
            if (fallback && other == null && tagged(d, 'T', null)) other = d
        }
        return other
    }

    private fun p2pErrorText(reason: Int): String =
        L10n.p2pError(en(), reason, WifiP2pManager.BUSY, WifiP2pManager.P2P_UNSUPPORTED)

    private fun connectDirect(): Array<String>? {
        val w = wifi ?: return null
        val c = ch ?: return null
        val started = System.currentTimeMillis()
        for (attempt in 0 until 4) {
            if (stopping) break
            val social = attempt == 0
            val r = act { if (social) w.discoverPeersOnSocialChannels(c, it) else w.discoverPeers(c, it) }
            if (r != -1) {
                lastDirectError = p2pErrorText(r)
                AppLog.w("mcast", "discover failed attempt=$attempt social=$social reason=$r")
                Thread.sleep(1000)
                continue
            }
            var target: WifiP2pDevice? = null
            val until = System.currentTimeMillis() + if (social) 8000 else 15000
            while (!stopping && target == null && System.currentTimeMillis() < until) {
                target = find(started)
                if (target == null) Thread.sleep(150)
            }
            if (target == null) continue
            foundDirectPcName = target.deviceName.ifBlank { target.deviceAddress }
            join(target, attempt)?.let { return it }
        }
        return null
    }

    private fun join(target: WifiP2pDevice, attempt: Int = 0): Array<String>? {
        val w = wifi ?: return null
        val c = ch ?: return null
        val pcName = target.deviceName.ifBlank { target.deviceAddress }
        set(LINKING, L10n.pick(en(), "正在连接 $pcName", "Connecting to $pcName"))
        val cfg = WifiP2pConfig().apply {
            deviceAddress = target.deviceAddress
            groupOwnerIntent = if (attempt < 2) 0 else WifiP2pConfig.GROUP_OWNER_INTENT_AUTO
            wps.setup = WpsInfo.PBC
        }
        var r = act { w.connect(c, cfg, it) }
        if (r == WifiP2pManager.BUSY && !stopping) {
            try { act { w.cancelConnect(c, it) } } catch (_: Throwable) {}
            Thread.sleep(1000)
            r = act { w.connect(c, cfg, it) }
        }
        if (r != -1) {
            lastDirectError = L10n.connectFail(en(), r, WifiP2pManager.BUSY, WifiP2pManager.P2P_UNSUPPORTED)
            AppLog.w("mcast", "connect failed attempt=$attempt reason=$r target=$pcName")
            Thread.sleep(1000)
            return null
        }
        val until = System.currentTimeMillis() + 35000
        var seenInvited = false
        var invitedAt = 0L
        var groupFormedAt = 0L
        while (!stopping && System.currentTimeMillis() < until) {
            val g = group()
            val i = info()
            val goAddr = i?.groupOwnerAddress?.hostAddress
            if (g != null && i != null && i.groupFormed) {
                if (groupFormedAt == 0L) groupFormedAt = System.currentTimeMillis()
                val a = addr(g.`interface`)
                if (!i.isGroupOwner && goAddr != null && a != null) {
                    pcAddress = target.deviceAddress
                    freq = g.frequency
                    owner = false
                    return arrayOf(a, goAddr)
                }
                if (i.isGroupOwner && a != null && (g.clientList.isNotEmpty() || System.currentTimeMillis() - groupFormedAt >= 1500)) {
                    pcAddress = target.deviceAddress
                    freq = g.frequency
                    owner = true
                    return arrayOf(a, "0.0.0.0")
                }
            }
            for (d in peers()) {
                if (!d.deviceAddress.equals(target.deviceAddress, ignoreCase = true)) continue
                if (d.status == WifiP2pDevice.INVITED) {
                    if (!seenInvited) {
                        seenInvited = true
                        invitedAt = System.currentTimeMillis()
                    }
                }
                if (g == null && seenInvited && d.status == WifiP2pDevice.FAILED) {
                    lastDirectError = L10n.pick(en(), "系统协商或配对失败", "System negotiation or pairing failed")
                    AppLog.w("mcast", "p2p peer status FAILED target=$pcName")
                    try { act { w.cancelConnect(c, it) } } catch (_: Throwable) {}
                    Thread.sleep(600)
                    return null
                }
                if (g == null && seenInvited && d.status == WifiP2pDevice.AVAILABLE && System.currentTimeMillis() - invitedAt > 8000) {
                    lastDirectError = L10n.pick(en(), "配对邀请超时或被拒绝", "Pairing invite timed out or rejected")
                    AppLog.w("mcast", "p2p invite reverted to AVAILABLE target=$pcName")
                    try { act { w.cancelConnect(c, it) } } catch (_: Throwable) {}
                    Thread.sleep(600)
                    return null
                }
            }
            Thread.sleep(200)
        }
        if (!stopping) {
            lastDirectError = if (groupFormedAt != 0L) {
                L10n.pick(en(), "已建组但未获取到直连 IP", "Group formed but no Direct IP obtained")
            } else {
                L10n.pick(en(), "直连配对超时", "Direct pairing timed out")
            }
        }
        try { act { w.cancelConnect(c, it) } } catch (_: Throwable) {}
        if (group() != null) act { w.removeGroup(c, it) }
        Thread.sleep(1000)
        return null
    }

    private fun leaveGroup() {
        val w = wifi ?: return
        val c = ch ?: return
        try { act { w.stopPeerDiscovery(c, it) } } catch (_: Throwable) {}
        if (group() != null) act { w.removeGroup(c, it) }
        for (n in 0 until 20) {
            if (group() == null) break
            Thread.sleep(100)
        }
        Thread.sleep(500)
    }

    private fun relink(mode: Int): Array<String>? {
        leaveGroup()
        closeDirect()
        Thread.sleep(if (mode == 2) 3000 else 500)
        openDirect()
        if (mode == 1 || mode == 3) {
            host(mode == 3)?.let { return it }
            leaveGroup()
            set(state, L10n.pick(en(), "未能切换，正在恢复默认信道", "Switch failed, restoring default band"))
            currentPairId?.let { ble = Ble.startAbort(this, it) }
        }
        val w = wifi ?: return null
        val c = ch ?: return null
        try {
            for (attempt in 0 until 4) {
                if (stopping) break
                try { act { w.stopPeerDiscovery(c, it) } } catch (_: Throwable) {}
                val r = act { w.discoverPeers(c, it) }
                if (r != -1) {
                    Thread.sleep(1000)
                    continue
                }
                val until = System.currentTimeMillis() + 10000
                var target: WifiP2pDevice? = null
                while (!stopping && target == null && System.currentTimeMillis() < until) {
                    for (d in peers()) {
                        if (d.deviceAddress.equals(pcAddress, ignoreCase = true) && tagged(d, 'T', null)) {
                            target = d
                        }
                    }
                    if (target == null) Thread.sleep(150)
                }
                if (target == null) continue
                closeBle()
                val was = state
                val l = join(target)
                if (was == CASTING) state = CASTING
                if (l != null) return l
            }
        } finally {
            closeBle()
        }
        return null
    }

    private fun host(band5g: Boolean): Array<String>? {
        val w = wifi ?: return null
        val c = ch ?: return null
        val rnd = ByteArray(12).also { SecureRandom().nextBytes(it) }
        val pass = Base64.encodeToString(rnd, Base64.NO_WRAP or Base64.URL_SAFE)
        val gc = WifiP2pConfig.Builder()
            .setNetworkName("DIRECT-mc-mcast")
            .setPassphrase(pass)
            .setGroupOperatingBand(
                if (band5g) WifiP2pConfig.GROUP_OWNER_BAND_5GHZ
                else WifiP2pConfig.GROUP_OWNER_BAND_2GHZ
            )
            .enablePersistentMode(false)
            .build()
        if (act { w.createGroup(c, gc, it) } != -1) return null
        var g: WifiP2pGroup? = null
        for (n in 0 until 40) {
            if (stopping) break
            Thread.sleep(200)
            g = group()
            if (g != null && addr(g.`interface`) != null) break
        }
        if (g == null || addr(g.`interface`) == null) return null
        set(state, L10n.pick(en(), "请在弹出的连接邀请中点“接受”", "Tap Accept on the system connection prompt"))
        val end = System.currentTimeMillis() + 15000
        while (!stopping && System.currentTimeMillis() < end) {
            act { w.discoverPeers(c, it) }
            var pc: WifiP2pDevice? = null
            var until = minOf(end, System.currentTimeMillis() + 10000)
            while (!stopping && pc == null && System.currentTimeMillis() < until) {
                for (d in peers()) {
                    if (d.deviceAddress.equals(pcAddress, ignoreCase = true) && tagged(d, 'C', null)) {
                        pc = d
                    }
                }
                if (pc == null) Thread.sleep(150)
            }
            val foundPc = pc ?: continue
            val cfg = WifiP2pConfig().apply {
                deviceAddress = foundPc.deviceAddress
                wps.setup = WpsInfo.PBC
            }
            if (act { w.connect(c, cfg, it) } != -1) {
                Thread.sleep(1000)
                continue
            }
            until = System.currentTimeMillis() + 45000
            val regAt = System.currentTimeMillis()
            val dialogDoneAt = AtomicLong(0)
            val rx = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context, intent: Intent) {
                    if (isInitialStickyBroadcast || System.currentTimeMillis() - regAt < 2000) return
                    dialogDoneAt.compareAndSet(0, System.currentTimeMillis())
                }
            }
            registerReceiver(rx, IntentFilter(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION), Context.RECEIVER_EXPORTED)
            try {
                while (!stopping && System.currentTimeMillis() < until) {
                    val done = dialogDoneAt.get()
                    if (done != 0L) until = minOf(until, done + 10000)
                    val cur = group() ?: return null
                    for (client in cur.clientList) {
                        if (!client.deviceAddress.equals(pcAddress, ignoreCase = true)) continue
                        freq = cur.frequency
                        owner = true
                        val a = addr(cur.`interface`) ?: continue
                        try { act { w.stopPeerDiscovery(c, it) } } catch (_: Throwable) {}
                        return arrayOf(a, "0.0.0.0")
                    }
                    Thread.sleep(200)
                }
            } finally {
                try { unregisterReceiver(rx) } catch (_: Throwable) {}
            }
            try { act { w.cancelConnect(c, it) } } catch (_: Throwable) {}
            return null
        }
        return null
    }

    private fun closeDirect() {
        val c = ch ?: return
        val w = wifi
        if (w != null) {
            try { act { w.cancelConnect(c, it) } } catch (_: Throwable) {}
            try { act { w.stopPeerDiscovery(c, it) } } catch (_: Throwable) {}
            try { if (group() != null) act { w.removeGroup(c, it) } } catch (_: Throwable) {}
        }
        c.close()
        ch = null
        p2pThread?.quitSafely()
    }
}
