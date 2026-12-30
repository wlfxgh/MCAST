package com.mine.mcast

import android.Manifest
import java.util.Locale

/** Zero-dependency bilingual (Simplified Chinese / English) strings for Android native layer. */
internal object L10n {
    fun isEnglish(setting: Int): Boolean = when (setting) {
        2 -> true
        1 -> false
        else -> !Locale.getDefault().language.equals("zh", ignoreCase = true)
    }

    fun pick(en: Boolean, zhText: String, enText: String): String = if (en) enText else zhText

    fun permLabel(en: Boolean, perm: String): String = when (perm) {
        Manifest.permission.NEARBY_WIFI_DEVICES -> pick(en, "附近设备", "Nearby Devices")
        Manifest.permission.BLUETOOTH_ADVERTISE -> pick(en, "蓝牙广播", "Bluetooth Advertise")
        Manifest.permission.RECORD_AUDIO -> pick(en, "麦克风/声音", "Microphone / Audio")
        Manifest.permission.POST_NOTIFICATIONS -> pick(en, "通知", "Notifications")
        else -> perm
    }

    fun p2pError(en: Boolean, reason: Int, busyCode: Int, unsupportedCode: Int): String = when (reason) {
        busyCode -> pick(en, "系统无线直连繁忙", "Wi-Fi Direct is busy")
        unsupportedCode -> pick(en, "当前设备不支持无线直连", "Wi-Fi Direct is not supported")
        else -> pick(en, "无线直连扫描失败，请确认 Wi-Fi 与定位服务已开启", "Wi-Fi Direct scan failed. Check Wi-Fi and Location.")
    }

    fun connectFail(en: Boolean, reason: Int, busyCode: Int, unsupportedCode: Int): String = when (reason) {
        busyCode -> pick(en, "系统无线直连繁忙", "Wi-Fi Direct is busy")
        unsupportedCode -> pick(en, "当前设备不支持无线直连", "Wi-Fi Direct is not supported")
        else -> pick(en, "发起直连配对失败（错误码 $reason）", "Direct pairing failed (code $reason)")
    }

    fun coreReason(en: Boolean, raw: String): String {
        if (!en) return raw
        return when (raw.trim()) {
            "未连接" -> "Not connected"
            "已断开" -> "Disconnected"
            "对方已断开" -> "Peer disconnected"
            "已取消" -> "Canceled"
            "握手超时" -> "Handshake timed out"
            "握手失败" -> "Handshake failed"
            "连接超时" -> "Connection timed out"
            "配对码错误" -> "Incorrect pairing code"
            "配对码已过期" -> "Pairing code expired"
            "配对失败" -> "Pairing failed"
            "身份验证失败" -> "Identity verification failed"
            "身份数据无效" -> "Invalid identity payload"
            "身份公钥无效" -> "Invalid identity public key"
            "身份签名无效" -> "Invalid identity signature"
            "无法打开网络端口" -> "Failed to open network port"
            "没有找到电脑" -> "No PC found"
            "切换信道失败" -> "Channel switch failed"
            "投屏已结束" -> "Casting ended"
            else -> if (raw.startsWith("网络错误:")) raw.replaceFirst("网络错误:", "Network error:") else raw
        }
    }
}
