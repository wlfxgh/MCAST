package com.mine.mcast

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "mcast/mobile"
        private const val EVENT_CHANNEL = "mcast/mobile_events"
        private const val PREFS_NAME = "mcast_prefs"
        private const val KEY_MODE = "transportMode"
        private const val KEY_MANUAL_IP = "manualIp"
        private const val KEY_THEME_MODE = "themeMode"
        private const val KEY_THEME_STYLE = "themeStyle"
        private const val KEY_LANGUAGE = "language"
        private const val KEY_ASKED_PERMS = "askedPerms"
        private const val REQ_PERMISSIONS = 1
        private const val REQ_CAPTURE = 2
        private const val REQ_PICK_FILE = 3
    }

    private var eventSink: EventChannel.EventSink? = null
    private var askedCapture = false
    private var askedOptional = false
    private var pendingAction: String? = null
    private var pendingFileOnly = false
    private var pendingInstallPath: String? = null

    private fun prefs() = getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
    private fun savedMode(): Int = prefs().getInt(KEY_MODE, 0).coerceIn(0, 2)
    private fun savedManualIp(): String = prefs().getString(KEY_MANUAL_IP, "") ?: ""
    private fun savedThemeMode(): Int = prefs().getInt(KEY_THEME_MODE, 0).coerceIn(0, 2)
    private fun savedThemeStyle(): Int = prefs().getInt(KEY_THEME_STYLE, 0).coerceIn(0, 1)
    private fun savedLanguage(): Int = prefs().getInt(KEY_LANGUAGE, 0).coerceIn(0, 2)
    private fun isEn(): Boolean = L10n.isEnglish(savedLanguage())

    private fun showToast(msg: String, long: Boolean = false) {
        CastService.toast(this, msg, long)
    }

    private fun hasPerm(perm: String): Boolean =
        checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED

    private fun wasAsked(perm: String): Boolean =
        prefs().getStringSet(KEY_ASKED_PERMS, emptySet()).orEmpty().contains(perm)

    private fun markAsked(perms: Collection<String>) {
        if (perms.isEmpty()) return
        val next = HashSet(prefs().getStringSet(KEY_ASKED_PERMS, emptySet()).orEmpty())
        next.addAll(perms)
        prefs().edit().putStringSet(KEY_ASKED_PERMS, next).apply()
    }

    private fun isPermanentlyDenied(perm: String): Boolean =
        !hasPerm(perm) && wasAsked(perm) && !shouldShowRequestPermissionRationale(perm)

    private fun openAppSettingsWithToast(msg: String) {
        showToast(msg, long = true)
        try {
            val i = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null),
            )
            startActivity(i)
        } catch (_: Throwable) {}
    }

    private fun isWifiEnabled(): Boolean =
        getSystemService(WifiManager::class.java)?.isWifiEnabled ?: true

    private fun isLocationEnabled(): Boolean = try {
        getSystemService(LocationManager::class.java)?.isLocationEnabled ?: true
    } catch (_: Throwable) {
        true
    }

    private fun permLabel(perm: String): String = L10n.permLabel(isEn(), perm)

    private fun missingOptionalSummary(mode: Int, fileOnly: Boolean): List<String> {
        val en = isEn()
        val missing = mutableListOf<String>()
        if (mode == 0) {
            if (!hasPerm(Manifest.permission.BLUETOOTH_ADVERTISE)) {
                missing.add(L10n.pick(en, "未授予蓝牙广播权限（将使用回退发现）", "Bluetooth permission missing (fallback discovery)"))
            }
            if (!isLocationEnabled()) {
                missing.add(L10n.pick(en, "未开启系统定位（部分机型直连需要）", "Location is off (needed on some devices)"))
            }
        }
        if (!fileOnly) {
            if (ControlService.instance == null) {
                missing.add(L10n.pick(en, "未开启无障碍操控", "Accessibility control off"))
            }
            if (!hasPerm(Manifest.permission.RECORD_AUDIO)) {
                missing.add(L10n.pick(en, "未授予系统声音权限", "Audio permission not granted"))
            }
        }
        return missing
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppLog.init(this)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    eventSink = events
                    emitState()
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getState" -> result.success(buildStateMap())
                "connect" -> {
                    val fileOnly = call.argument<Boolean>("fileOnly") ?: false
                    startConnectFlow(fileOnly)
                    result.success(null)
                }
                "disconnect" -> {
                    CastService.stop(this)
                    result.success(null)
                }
                "submitPairCode" -> {
                    val code = call.argument<String>("code") ?: ""
                    Core.pairCode(code)
                    CastService.set(CastService.LINKING, L10n.pick(isEn(), "正在验证配对码", "Verifying pairing code"))
                    result.success(null)
                }
                "startCapture" -> {
                    askCapture()
                    result.success(null)
                }
                "openAccessibilitySettings" -> {
                    val en = isEn()
                    if (ControlService.instance != null) {
                        showToast(L10n.pick(en, "无障碍操控已开启", "Accessibility control is already enabled"))
                    } else {
                        showToast(L10n.pick(en, "请在无障碍设置中找到并开启 MCAST", "Find and enable MCAST in Accessibility Settings"), long = true)
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    }
                    result.success(null)
                }
                "requestAudioPermission" -> {
                    val en = isEn()
                    when {
                        hasPerm(Manifest.permission.RECORD_AUDIO) ->
                            showToast(L10n.pick(en, "系统声音权限已授权", "System audio permission granted"))
                        isPermanentlyDenied(Manifest.permission.RECORD_AUDIO) ->
                            openAppSettingsWithToast(L10n.pick(en, "系统声音权限已被拒绝，请在应用设置中开启麦克风权限", "Audio permission denied. Enable Microphone in App Settings."))
                        else -> {
                            pendingAction = "audio"
                            markAsked(listOf(Manifest.permission.RECORD_AUDIO))
                            showToast(L10n.pick(en, "请授予麦克风权限以同步手机声音", "Grant Microphone permission to stream phone audio"))
                            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_PERMISSIONS)
                        }
                    }
                    result.success(null)
                }
                "forgetPeers" -> {
                    Identity.forgetAll(this)
                    showToast(L10n.pick(isEn(), "已清除配对记录", "Cleared paired devices"))
                    result.success(null)
                }
                "setTransportMode" -> {
                    val m = (call.argument<Int>("mode") ?: 0).coerceIn(0, 2)
                    prefs().edit().putInt(KEY_MODE, m).apply()
                    CastService.transportMode = m
                    if (m != 2 && CastService.hotspotActive) {
                        CastService.stopHotspot(this)
                    }
                    emitState()
                    result.success(null)
                }
                "setManualIp" -> {
                    val ip = (call.argument<String>("ip") ?: "").trim()
                    prefs().edit().putString(KEY_MANUAL_IP, ip).apply()
                    emitState()
                    result.success(null)
                }
                "setThemeMode" -> {
                    val tm = (call.argument<Int>("mode") ?: 0).coerceIn(0, 2)
                    prefs().edit().putInt(KEY_THEME_MODE, tm).apply()
                    emitState()
                    result.success(null)
                }
                "setThemeStyle" -> {
                    val ts = (call.argument<Int>("style") ?: 0).coerceIn(0, 1)
                    prefs().edit().putInt(KEY_THEME_STYLE, ts).apply()
                    emitState()
                    result.success(null)
                }
                "setLanguage" -> {
                    val lang = (call.argument<Int>("lang") ?: 0).coerceIn(0, 2)
                    prefs().edit().putInt(KEY_LANGUAGE, lang).apply()
                    CastService.language = lang
                    emitState()
                    result.success(null)
                }
                "startHotspot" -> {
                    startHotspotFlow()
                    result.success(null)
                }
                "stopHotspot" -> {
                    CastService.stopHotspot(this)
                    result.success(null)
                }
                "pickAndSendFile" -> {
                    val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(i, REQ_PICK_FILE)
                    result.success(null)
                }
                "exportLogs" -> {
                    val en = isEn()
                    Thread({
                        val exported = AppLog.exportRecentLogs(this)
                        runOnUiThread {
                            if (exported != null) {
                                val (fileName, uri) = exported
                                showToast(
                                    L10n.pick(en, "已保存至 Download/MCAST/$fileName", "Saved to Download/MCAST/$fileName"),
                                    long = true,
                                )
                                try {
                                    val share = Intent(Intent.ACTION_SEND).apply {
                                        type = "application/zip"
                                        putExtra(Intent.EXTRA_STREAM, uri)
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    }
                                    startActivity(Intent.createChooser(share, L10n.pick(en, "分享日志包", "Share Log Archive")))
                                } catch (_: Throwable) {}
                                result.success(fileName)
                            } else {
                                showToast(L10n.pick(en, "打包日志失败", "Failed to export logs"), long = true)
                                result.success(null)
                            }
                        }
                    }, "mcast-export-logs").start()
                }
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    if (url.startsWith("https://") || url.startsWith("http://")) {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                        } catch (_: Throwable) {}
                    }
                    result.success(null)
                }
                "getUpdateDownloadDir" -> {
                    val dir = File(cacheDir, "updates").apply { mkdirs() }
                    dir.listFiles()?.forEach { f ->
                        if (f.isFile && f.name.endsWith(".part", ignoreCase = true)) {
                            try { f.delete() } catch (_: Throwable) {}
                        }
                    }
                    result.success(dir.absolutePath)
                }
                "installApk" -> {
                    val rawPath = call.argument<String>("path") ?: ""
                    val updatesRoot = File(cacheDir, "updates").canonicalPath + File.separator
                    val file = File(rawPath)
                    val valid = rawPath.isNotEmpty() &&
                        file.exists() &&
                        file.isFile &&
                        file.name.endsWith(".apk", ignoreCase = true) &&
                        try { file.canonicalPath.startsWith(updatesRoot) } catch (_: Throwable) { false }
                    if (!valid) {
                        result.success("error")
                    } else if (!packageManager.canRequestPackageInstalls()) {
                        pendingInstallPath = file.absolutePath
                        showToast(
                            L10n.pick(
                                isEn(),
                                "请允许 MCAST 安装未知应用，授权后返回即可安装",
                                "Allow MCAST to install unknown apps, then return to install",
                            ),
                            long = true,
                        )
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                )
                            )
                        } catch (_: Throwable) {}
                        result.success("needs_permission")
                    } else {
                        result.success(if (launchApkInstaller(file)) "ok" else "error")
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun launchApkInstaller(file: File): Boolean {
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            true
        } catch (t: Throwable) {
            AppLog.e("mcast", "launchApkInstaller failed", t)
            false
        }
    }

    override fun onResume() {
        super.onResume()
        AppLog.init(this)
        CastService.language = savedLanguage()
        CastService.listener = ::emitState
        emitState()
        val p = pendingInstallPath
        if (p != null && packageManager.canRequestPackageInstalls()) {
            pendingInstallPath = null
            val f = File(p)
            if (f.exists() && f.isFile) {
                launchApkInstaller(f)
            }
        }
    }

    override fun onPause() {
        Clip.focused = false
        CastService.listener = null
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        Clip.focused = hasFocus
    }

    private fun buildStateMap(): Map<String, Any> {
        val lastPid = Identity.lastPairId(this)
        val pidHex = lastPid?.take(6)?.joinToString("") { "%02x".format(it) } ?: ""
        return mapOf(
            "state" to CastService.state,
            "status" to CastService.status,
            "stats" to CastService.stats,
            "controlEnabled" to (ControlService.instance != null),
            "audioGranted" to (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED),
            "pairIdShort" to pidHex,
            "fileStatus" to CastService.fileStatus,
            "fileOnly" to CastService.fileOnly,
            "transportMode" to savedMode(),
            "manualIp" to savedManualIp(),
            "themeMode" to savedThemeMode(),
            "themeStyle" to savedThemeStyle(),
            "language" to savedLanguage(),
            "hotspotActive" to CastService.hotspotActive,
            "hotspotSsid" to CastService.hotspotSsid,
            "hotspotPass" to CastService.hotspotPass,
            "hotspotError" to CastService.hotspotError,
        )
    }

    private fun emitState() {
        val s = CastService.state
        if (s == CastService.READY && CastService.pendingCastRequest) {
            CastService.pendingCastRequest = false
            askCapture()
        } else if (s == CastService.READY && !CastService.fileOnly && !askedCapture) {
            askCapture()
        }
        if (s == CastService.IDLE) {
            askedCapture = false
            CastService.pendingCastRequest = false
        }
        eventSink?.success(buildStateMap())
    }

    private fun startHotspotFlow() {
        val en = isEn()
        CastService.language = savedLanguage()
        if (!isWifiEnabled()) {
            showToast(L10n.pick(en, "请先开启手机 Wi-Fi 后再开启本地热点", "Turn on Wi-Fi before starting local hotspot"), long = true)
            return
        }
        if (!hasPerm(Manifest.permission.NEARBY_WIFI_DEVICES)) {
            if (isPermanentlyDenied(Manifest.permission.NEARBY_WIFI_DEVICES)) {
                openAppSettingsWithToast(L10n.pick(en, "附近设备权限已被拒绝，请在应用设置中开启后再开热点", "Nearby Devices denied. Enable it in App Settings for hotspot."))
                return
            }
            pendingAction = "hotspot"
            markAsked(listOf(Manifest.permission.NEARBY_WIFI_DEVICES))
            showToast(L10n.pick(en, "请授予附近设备权限以开启本地热点", "Grant Nearby Devices permission to start hotspot"))
            requestPermissions(arrayOf(Manifest.permission.NEARBY_WIFI_DEVICES), REQ_PERMISSIONS)
            return
        }
        if (!isLocationEnabled()) {
            showToast(L10n.pick(en, "建议开启系统定位服务，部分机型本地热点依赖定位", "Turn on Location if hotspot fails on your device"), long = true)
        }
        pendingAction = null
        CastService.startHotspot(this)
    }

    private fun startConnectFlow(fileOnly: Boolean = false) {
        val en = isEn()
        CastService.language = savedLanguage()
        val mode = savedMode()
        if (mode == 0 && !isWifiEnabled()) {
            showToast(L10n.pick(en, "请先开启手机 Wi-Fi 后再使用直接连接", "Turn on Wi-Fi to use Direct mode"), long = true)
            return
        }
        if (mode == 0 && isPermanentlyDenied(Manifest.permission.NEARBY_WIFI_DEVICES)) {
            openAppSettingsWithToast(L10n.pick(en, "附近设备权限已被拒绝，请在应用设置中开启后再连接", "Nearby Devices denied. Enable it in App Settings to connect."))
            return
        }
        val toRequest = mutableListOf<String>()
        if (mode == 0) {
            val wifiOk = hasPerm(Manifest.permission.NEARBY_WIFI_DEVICES)
            val btOk = hasPerm(Manifest.permission.BLUETOOTH_ADVERTISE)
            val micOk = hasPerm(Manifest.permission.RECORD_AUDIO)
            val notifOk = hasPerm(Manifest.permission.POST_NOTIFICATIONS)
            if (!wifiOk) toRequest.add(Manifest.permission.NEARBY_WIFI_DEVICES)
            if (!wifiOk || !askedOptional) {
                if (!btOk) toRequest.add(Manifest.permission.BLUETOOTH_ADVERTISE)
                if (!fileOnly && !micOk) toRequest.add(Manifest.permission.RECORD_AUDIO)
                if (!notifOk) toRequest.add(Manifest.permission.POST_NOTIFICATIONS)
            }
        } else if (!askedOptional) {
            if (!fileOnly && !hasPerm(Manifest.permission.RECORD_AUDIO)) toRequest.add(Manifest.permission.RECORD_AUDIO)
            if (!hasPerm(Manifest.permission.POST_NOTIFICATIONS)) toRequest.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        if (toRequest.isNotEmpty()) {
            askedOptional = true
            pendingAction = "connect"
            pendingFileOnly = fileOnly
            markAsked(toRequest)
            val labels = toRequest.joinToString(L10n.pick(en, "、", ", ")) { permLabel(it) }
            showToast(L10n.pick(en, "请授予${labels}权限以正常使用投屏", "Grant $labels for full casting features"), long = true)
            requestPermissions(toRequest.toTypedArray(), REQ_PERMISSIONS)
            return
        }
        val missing = missingOptionalSummary(mode, fileOnly)
        if (missing.isNotEmpty()) {
            showToast(missing.joinToString(L10n.pick(en, "、", ", ")), long = true)
        }
        pendingAction = null
        pendingFileOnly = false
        askedCapture = false
        CastService.start(this, mode, savedManualIp(), fileOnly)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        emitState()
        if (requestCode != REQ_PERMISSIONS) return
        val en = isEn()
        val action = pendingAction
        pendingAction = null
        when (action) {
            "audio" -> {
                if (hasPerm(Manifest.permission.RECORD_AUDIO)) {
                    showToast(L10n.pick(en, "系统声音权限已授权", "System audio permission granted"))
                } else {
                    showToast(L10n.pick(en, "未授予系统声音权限，投屏将不会同步手机声音", "Audio permission denied; sound will not stream"), long = true)
                }
            }
            "hotspot" -> {
                if (hasPerm(Manifest.permission.NEARBY_WIFI_DEVICES)) {
                    CastService.startHotspot(this)
                } else {
                    CastService.hotspotError = L10n.pick(en, "需要附近设备权限才能开启本地热点", "Nearby Devices permission required for hotspot")
                    CastService.notifyUi()
                    showToast(L10n.pick(en, "未授予附近设备权限，无法开启本地热点", "Nearby Devices denied; cannot start hotspot"), long = true)
                }
            }
            "connect" -> {
                if (CastService.state != CastService.IDLE) return
                val mode = savedMode()
                if (mode == 0 && !hasPerm(Manifest.permission.NEARBY_WIFI_DEVICES)) {
                    CastService.set(CastService.IDLE, L10n.pick(en, "需要附近设备权限才能连接电脑", "Nearby Devices permission required to connect"))
                    showToast(L10n.pick(en, "未授予附近设备权限，无法使用直接连接", "Nearby Devices denied; Direct mode unavailable"), long = true)
                    return
                }
                val denied = permissions.indices
                    .filter { grantResults.getOrNull(it) != PackageManager.PERMISSION_GRANTED }
                    .map { permLabel(permissions[it]) }
                if (denied.isNotEmpty()) {
                    showToast(L10n.pick(en, "未授予${denied.joinToString("、")}权限，部分功能将受限", "Denied ${denied.joinToString(", ")}; some features limited"), long = true)
                }
                askedCapture = false
                val fOnly = pendingFileOnly
                pendingFileOnly = false
                CastService.start(this, mode, savedManualIp(), fOnly)
            }
        }
    }

    private fun askCapture() {
        askedCapture = true
        val m = getSystemService(MediaProjectionManager::class.java)
        val i = if (Build.VERSION.SDK_INT >= 34) {
            m.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
        } else {
            m.createScreenCaptureIntent()
        }
        @Suppress("DEPRECATION")
        startActivityForResult(i, REQ_CAPTURE)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_CAPTURE) {
            if (resultCode == RESULT_OK && data != null) {
                startService(
                    Intent(this, CastService::class.java)
                        .setAction("capture")
                        .putExtra("code", resultCode)
                        .putExtra("data", data)
                )
            } else {
                CastService.captureDenied(this)
                val msg = if (CastService.fileOnly) {
                    L10n.pick(isEn(), "已取消录屏授权，仍保持文件传输连接", "Capture canceled — staying in file transfer mode")
                } else {
                    L10n.pick(isEn(), "未授予录屏权限，请点击「开始投屏」重新允许", "Screen capture denied. Tap Start Casting to allow.")
                }
                showToast(msg, long = true)
            }
        } else if (requestCode == REQ_PICK_FILE && resultCode == RESULT_OK && data?.data != null) {
            val uri = data.data!!
            Thread({ stageAndSendFile(uri) }, "mcast-file-pick").start()
        }
    }

    private fun stageAndSendFile(uri: Uri) {
        try {
            var name = "file"
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val n = c.getString(idx)
                        if (!n.isNullOrBlank()) name = n
                    }
                }
            }
            val dir = File(cacheDir, "mcast_send").apply { mkdirs() }
            val safe = name.replace(Regex("""[/\\:*?"<>|]"""), "_")
            val tmp = File(dir, "${System.currentTimeMillis()}_$safe")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(tmp).use { out -> input.copyTo(out) }
            } ?: run {
                CastService.fileStatus = L10n.pick(isEn(), "无法读取所选文件", "Cannot read selected file")
                CastService.notifyUi()
                return
            }
            CastService.fileStatus = L10n.pick(isEn(), "准备发送 $name", "Preparing $name")
            CastService.notifyUi()
            Core.sendFile(tmp.absolutePath, name)
        } catch (t: Throwable) {
            CastService.fileStatus = L10n.pick(isEn(), "读取文件失败", "Failed to read file")
            CastService.notifyUi()
        }
    }
}
