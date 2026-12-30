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
        private const val KEY_ASKED_PERMS = "askedPerms"
        private const val REQ_PERMISSIONS = 1
        private const val REQ_CAPTURE = 2
        private const val REQ_PICK_FILE = 3
    }

    private var eventSink: EventChannel.EventSink? = null
    private var askedCapture = false
    private var askedOptional = false
    private var pendingAction: String? = null

    private fun prefs() = getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
    private fun savedMode(): Int = prefs().getInt(KEY_MODE, 0).coerceIn(0, 2)
    private fun savedManualIp(): String = prefs().getString(KEY_MANUAL_IP, "") ?: ""
    private fun savedThemeMode(): Int = prefs().getInt(KEY_THEME_MODE, 0).coerceIn(0, 2)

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

    private fun permLabel(perm: String): String = when (perm) {
        Manifest.permission.NEARBY_WIFI_DEVICES -> "附近设备"
        Manifest.permission.BLUETOOTH_ADVERTISE -> "蓝牙广播"
        Manifest.permission.RECORD_AUDIO -> "麦克风/声音"
        Manifest.permission.POST_NOTIFICATIONS -> "通知"
        else -> perm
    }

    private fun missingOptionalSummary(mode: Int): List<String> {
        val missing = mutableListOf<String>()
        if (mode == 0) {
            if (!hasPerm(Manifest.permission.BLUETOOTH_ADVERTISE)) missing.add("未授予蓝牙广播权限（将使用回退发现）")
            if (!isLocationEnabled()) missing.add("未开启系统定位（部分机型直连需要）")
        }
        if (ControlService.instance == null) missing.add("未开启无障碍操控")
        if (!hasPerm(Manifest.permission.RECORD_AUDIO)) missing.add("未授予系统声音权限")
        return missing
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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
                    startConnectFlow()
                    result.success(null)
                }
                "disconnect" -> {
                    CastService.stop(this)
                    result.success(null)
                }
                "submitPairCode" -> {
                    val code = call.argument<String>("code") ?: ""
                    Core.pairCode(code)
                    CastService.set(CastService.LINKING, "正在验证配对码")
                    result.success(null)
                }
                "startCapture" -> {
                    askCapture()
                    result.success(null)
                }
                "openAccessibilitySettings" -> {
                    if (ControlService.instance != null) {
                        showToast("无障碍操控已开启")
                    } else {
                        showToast("请在无障碍设置中找到并开启 MCAST", long = true)
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    }
                    result.success(null)
                }
                "requestAudioPermission" -> {
                    when {
                        hasPerm(Manifest.permission.RECORD_AUDIO) ->
                            showToast("系统声音权限已授权")
                        isPermanentlyDenied(Manifest.permission.RECORD_AUDIO) ->
                            openAppSettingsWithToast("系统声音权限已被拒绝，请在应用设置中开启麦克风权限")
                        else -> {
                            pendingAction = "audio"
                            markAsked(listOf(Manifest.permission.RECORD_AUDIO))
                            showToast("请授予麦克风权限以同步手机声音")
                            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_PERMISSIONS)
                        }
                    }
                    result.success(null)
                }
                "forgetPeers" -> {
                    Identity.forgetAll(this)
                    showToast("已清除配对记录")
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
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    if (url.startsWith("https://") || url.startsWith("http://")) {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                        } catch (_: Throwable) {}
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        CastService.listener = ::emitState
        emitState()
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
            "transportMode" to savedMode(),
            "manualIp" to savedManualIp(),
            "themeMode" to savedThemeMode(),
            "hotspotActive" to CastService.hotspotActive,
            "hotspotSsid" to CastService.hotspotSsid,
            "hotspotPass" to CastService.hotspotPass,
            "hotspotError" to CastService.hotspotError,
        )
    }

    private fun emitState() {
        val s = CastService.state
        if (s == CastService.READY && !askedCapture) askCapture()
        if (s == CastService.IDLE) askedCapture = false
        eventSink?.success(buildStateMap())
    }

    private fun startHotspotFlow() {
        if (!isWifiEnabled()) {
            showToast("请先开启手机 Wi-Fi 后再开启本地热点", long = true)
            return
        }
        if (!hasPerm(Manifest.permission.NEARBY_WIFI_DEVICES)) {
            if (isPermanentlyDenied(Manifest.permission.NEARBY_WIFI_DEVICES)) {
                openAppSettingsWithToast("附近设备权限已被拒绝，请在应用设置中开启后再开热点")
                return
            }
            pendingAction = "hotspot"
            markAsked(listOf(Manifest.permission.NEARBY_WIFI_DEVICES))
            showToast("请授予附近设备权限以开启本地热点")
            requestPermissions(arrayOf(Manifest.permission.NEARBY_WIFI_DEVICES), REQ_PERMISSIONS)
            return
        }
        if (!isLocationEnabled()) {
            showToast("建议开启系统定位服务，部分机型本地热点依赖定位", long = true)
        }
        pendingAction = null
        CastService.startHotspot(this)
    }

    private fun startConnectFlow() {
        val mode = savedMode()
        if (mode == 0 && !isWifiEnabled()) {
            showToast("请先开启手机 Wi-Fi 后再使用直接连接", long = true)
            return
        }
        if (mode == 0 && isPermanentlyDenied(Manifest.permission.NEARBY_WIFI_DEVICES)) {
            openAppSettingsWithToast("附近设备权限已被拒绝，请在应用设置中开启后再连接")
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
                if (!micOk) toRequest.add(Manifest.permission.RECORD_AUDIO)
                if (!notifOk) toRequest.add(Manifest.permission.POST_NOTIFICATIONS)
            }
        } else if (!askedOptional) {
            if (!hasPerm(Manifest.permission.RECORD_AUDIO)) toRequest.add(Manifest.permission.RECORD_AUDIO)
            if (!hasPerm(Manifest.permission.POST_NOTIFICATIONS)) toRequest.add(Manifest.permission.POST_NOTIFICATIONS)
        }
        if (toRequest.isNotEmpty()) {
            askedOptional = true
            pendingAction = "connect"
            markAsked(toRequest)
            val labels = toRequest.joinToString("、") { permLabel(it) }
            showToast("请授予${labels}权限以正常使用投屏", long = true)
            requestPermissions(toRequest.toTypedArray(), REQ_PERMISSIONS)
            return
        }
        val missing = missingOptionalSummary(mode)
        if (missing.isNotEmpty()) {
            showToast(missing.joinToString("、"), long = true)
        }
        pendingAction = null
        askedCapture = false
        CastService.start(this, mode, savedManualIp())
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        emitState()
        if (requestCode != REQ_PERMISSIONS) return
        val action = pendingAction
        pendingAction = null
        when (action) {
            "audio" -> {
                if (hasPerm(Manifest.permission.RECORD_AUDIO)) {
                    showToast("系统声音权限已授权")
                } else {
                    showToast("未授予系统声音权限，投屏将不会同步手机声音", long = true)
                }
            }
            "hotspot" -> {
                if (hasPerm(Manifest.permission.NEARBY_WIFI_DEVICES)) {
                    CastService.startHotspot(this)
                } else {
                    CastService.hotspotError = "需要附近设备权限才能开启本地热点"
                    CastService.notifyUi()
                    showToast("未授予附近设备权限，无法开启本地热点", long = true)
                }
            }
            "connect" -> {
                if (CastService.state != CastService.IDLE) return
                val mode = savedMode()
                if (mode == 0 && !hasPerm(Manifest.permission.NEARBY_WIFI_DEVICES)) {
                    CastService.set(CastService.IDLE, "需要附近设备权限才能连接电脑")
                    showToast("未授予附近设备权限，无法使用直接连接", long = true)
                    return
                }
                val denied = permissions.indices
                    .filter { grantResults.getOrNull(it) != PackageManager.PERMISSION_GRANTED }
                    .map { permLabel(permissions[it]) }
                if (denied.isNotEmpty()) {
                    showToast("未授予${denied.joinToString("、")}权限，部分功能将受限", long = true)
                }
                askedCapture = false
                CastService.start(this, mode, savedManualIp())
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
                showToast("未授予录屏权限，请点击「开始投屏」重新允许", long = true)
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
                CastService.fileStatus = "无法读取所选文件"
                CastService.notifyUi()
                return
            }
            CastService.fileStatus = "准备发送 $name"
            CastService.notifyUi()
            Core.sendFile(tmp.absolutePath, name)
        } catch (t: Throwable) {
            CastService.fileStatus = "读取文件失败"
            CastService.notifyUi()
        }
    }
}
