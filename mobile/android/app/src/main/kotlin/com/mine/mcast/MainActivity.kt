package com.mine.mcast

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Uri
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
        private const val REQ_PERMISSIONS = 1
        private const val REQ_CAPTURE = 2
        private const val REQ_PICK_FILE = 3
    }

    private var eventSink: EventChannel.EventSink? = null
    private var askedCapture = false
    private var askedOptional = false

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
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(null)
                }
                "requestAudioPermission" -> {
                    requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_PERMISSIONS)
                    result.success(null)
                }
                "forgetPeers" -> {
                    Identity.forgetAll(this)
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
        )
    }

    private fun emitState() {
        val s = CastService.state
        if (s == CastService.READY && !askedCapture) askCapture()
        if (s == CastService.IDLE) askedCapture = false
        eventSink?.success(buildStateMap())
    }

    private fun startConnectFlow() {
        val wifiOk = checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) == PackageManager.PERMISSION_GRANTED
        val btOk = checkSelfPermission(Manifest.permission.BLUETOOTH_ADVERTISE) == PackageManager.PERMISSION_GRANTED
        val micOk = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        if (!wifiOk || ((!btOk || !micOk) && !askedOptional)) {
            askedOptional = true
            requestPermissions(
                arrayOf(
                    Manifest.permission.NEARBY_WIFI_DEVICES,
                    Manifest.permission.BLUETOOTH_ADVERTISE,
                    Manifest.permission.RECORD_AUDIO,
                    Manifest.permission.POST_NOTIFICATIONS,
                ),
                REQ_PERMISSIONS
            )
            return
        }
        askedCapture = false
        CastService.start(this)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        emitState()
        if (requestCode == REQ_PERMISSIONS && CastService.state == CastService.IDLE) {
            if (checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) == PackageManager.PERMISSION_GRANTED) {
                startConnectFlow()
            } else {
                CastService.set(CastService.IDLE, "需要附近设备权限才能连接电脑")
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
        if (requestCode == REQ_CAPTURE && resultCode == RESULT_OK && data != null) {
            startService(
                Intent(this, CastService::class.java)
                    .setAction("capture")
                    .putExtra("code", resultCode)
                    .putExtra("data", data)
            )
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
