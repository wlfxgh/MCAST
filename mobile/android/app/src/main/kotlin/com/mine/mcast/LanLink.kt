package com.mine.mcast

import android.content.Context
import android.net.ConnectivityManager
import android.os.Build
import android.util.Log
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.SocketTimeoutException
import java.nio.charset.StandardCharsets
import java.util.Collections

/** Stateless UDP LAN discovery and connection-setup client matching `core/src/lan.rs`. */
internal object LanLink {
    const val DISCOVERY_PORT = 27301
    const val SESSION_PORT = 27300

    private val MAGIC = byteArrayOf('M'.code.toByte(), 'C'.code.toByte(), 'L'.code.toByte(), '1'.code.toByte())
    private const val T_DISCOVER_REQ = 0x01
    private const val T_DISCOVER_RESP = 0x02
    private const val T_CONNECT_REQ = 0x03
    private const val T_CONNECT_ACK = 0x04
    private const val T_PC_ANNOUNCE = 0x05
    private const val MAX_NAME_BYTES = 64

    private val SKIP_IFACE_PREFIXES = listOf("rmnet", "ccmni", "tun", "dummy", "p2p-", "lo")

    fun isValidIpv4(raw: String): Boolean {
        val s = raw.trim()
        val parts = s.split('.')
        if (parts.size != 4) return false
        val octets = IntArray(4)
        for (i in 0 until 4) {
            val p = parts[i]
            if (p.isEmpty() || p.length > 3 || !p.all { it in '0'..'9' }) return false
            val v = p.toIntOrNull() ?: return false
            if (v !in 0..255) return false
            octets[i] = v
        }
        if (octets.all { it == 0 } || octets.all { it == 255 }) return false
        return true
    }

    private fun truncateUtf8(s: String, maxBytes: Int): ByteArray {
        val raw = s.toByteArray(StandardCharsets.UTF_8)
        if (raw.size <= maxBytes) return raw
        var end = maxBytes
        while (end > 0 && (raw[end].toInt() and 0xC0) == 0x80) {
            end--
        }
        return raw.copyOf(end)
    }

    private fun deviceName(): String {
        val m = Build.MODEL?.trim().orEmpty()
        return if (m.isNotEmpty()) m else "Android"
    }

    private fun hasMagic(b: ByteArray, len: Int): Boolean {
        return len >= 6 && b[0] == MAGIC[0] && b[1] == MAGIC[1] && b[2] == MAGIC[2] && b[3] == MAGIC[3]
    }

    private fun readName(b: ByteArray, len: Int, offset: Int): String? {
        if (offset >= len) return null
        val n = b[offset].toInt() and 0xFF
        if (n > MAX_NAME_BYTES || offset + 1 + n > len) return null
        return String(b, offset + 1, n, StandardCharsets.UTF_8)
    }

    private fun encodeDiscoverReq(mode: Int, hint: ByteArray, name: String): ByteArray {
        val nb = truncateUtf8(name, MAX_NAME_BYTES)
        val out = ByteArray(13 + nb.size)
        System.arraycopy(MAGIC, 0, out, 0, 4)
        out[4] = T_DISCOVER_REQ.toByte()
        out[5] = mode.toByte()
        System.arraycopy(hint, 0, out, 6, 6)
        out[12] = nb.size.toByte()
        System.arraycopy(nb, 0, out, 13, nb.size)
        return out
    }

    private fun encodeConnectReq(mode: Int, hint: ByteArray, port: Int, name: String): ByteArray {
        val nb = truncateUtf8(name, MAX_NAME_BYTES)
        val out = ByteArray(15 + nb.size)
        System.arraycopy(MAGIC, 0, out, 0, 4)
        out[4] = T_CONNECT_REQ.toByte()
        out[5] = mode.toByte()
        System.arraycopy(hint, 0, out, 6, 6)
        out[12] = (port shr 8).toByte()
        out[13] = port.toByte()
        out[14] = nb.size.toByte()
        System.arraycopy(nb, 0, out, 15, nb.size)
        return out
    }

    private fun sameNonce(b: ByteArray, offset: Int, hint: ByteArray): Boolean {
        return b[offset] == hint[0] && b[offset + 1] == hint[1] && b[offset + 2] == hint[2] && b[offset + 3] == hint[3]
    }

    private data class TargetSet(val targets: List<InetAddress>, val hasLanIface: Boolean)

    private fun collectTargets(context: Context): TargetSet {
        val out = LinkedHashSet<String>()
        var hasLanIface = false
        try {
            val cm = context.getSystemService(ConnectivityManager::class.java)
            val props = cm?.getLinkProperties(cm.activeNetwork)
            if (props != null) {
                for (route in props.routes) {
                    val gw = route.gateway
                    if (route.isDefaultRoute && gw is Inet4Address && !gw.isAnyLocalAddress && !gw.isLoopbackAddress) {
                        gw.hostAddress?.let {
                            out.add(it)
                            hasLanIface = true
                        }
                    }
                }
            }
        } catch (_: Throwable) {}

        try {
            for (iface in Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!iface.isUp || iface.isLoopback) continue
                val n = iface.name?.lowercase().orEmpty()
                if (SKIP_IFACE_PREFIXES.any { n.startsWith(it) }) continue
                for (ia in iface.interfaceAddresses) {
                    val addr = ia.address
                    if (addr !is Inet4Address || addr.isLoopbackAddress || addr.isLinkLocalAddress) continue
                    hasLanIface = true
                    val bcast = ia.broadcast
                    if (bcast is Inet4Address) {
                        bcast.hostAddress?.let { out.add(it) }
                    }
                }
            }
        } catch (_: Throwable) {}

        out.add("255.255.255.255")
        val addrs = out.mapNotNull {
            try { InetAddress.getByName(it) } catch (_: Throwable) { null }
        }
        return TargetSet(addrs, hasLanIface)
    }

    private fun openSocket(bindDiscoveryPort: Boolean): DatagramSocket {
        if (bindDiscoveryPort) {
            try {
                return DatagramSocket(null).apply {
                    reuseAddress = true
                    broadcast = true
                    soTimeout = 250
                    bind(InetSocketAddress(DISCOVERY_PORT))
                }
            } catch (t: Throwable) {
                Log.w("mcast", "lan bind 27301 fallback", t)
            }
        }
        return DatagramSocket().apply {
            broadcast = true
            soTimeout = 250
        }
    }

    private fun handshakeTarget(
        sock: DatagramSocket,
        target: InetAddress,
        mode: Int,
        hint: ByteArray,
        name: String,
        stopping: () -> Boolean,
        attempts: Int,
        waitMs: Long,
    ): Boolean {
        val creq = encodeConnectReq(mode, hint, SESSION_PORT, name)
        val buf = ByteArray(256)
        val dp = DatagramPacket(buf, buf.size)
        val reqPkt = DatagramPacket(creq, creq.size, target, DISCOVERY_PORT)
        for (i in 0 until attempts) {
            if (stopping()) return false
            try { sock.send(reqPkt) } catch (_: Throwable) {}
            val deadline = System.currentTimeMillis() + waitMs
            while (!stopping() && System.currentTimeMillis() < deadline) {
                try {
                    sock.receive(dp)
                    val len = dp.length
                    if (hasMagic(buf, len) &&
                        (buf[4].toInt() and 0xFF) == T_CONNECT_ACK &&
                        len == 12 &&
                        (buf[5].toInt() and 0xFF) == mode &&
                        sameNonce(buf, 6, hint) &&
                        dp.address.hostAddress == target.hostAddress
                    ) {
                        return true
                    }
                } catch (_: SocketTimeoutException) {
                    break
                } catch (_: Throwable) {
                    break
                }
            }
        }
        return false
    }

    fun discoverAndConnect(
        context: Context,
        mode: Int,
        manualIp: String,
        pairId: ByteArray?,
        en: Boolean,
        stopping: () -> Boolean,
        onStatus: (String) -> Unit,
    ): Array<String>? {
        val rawHint = try {
            Core.blePayload(pairId ?: ByteArray(0))
        } catch (_: Throwable) {
            ByteArray(6)
        }
        val hint = if (rawHint.size >= 6) rawHint.copyOf(6) else ByteArray(6)
        val name = deviceName()
        val trimmedIp = manualIp.trim()

        if (trimmedIp.isNotEmpty()) {
            if (!isValidIpv4(trimmedIp)) {
                onStatus(L10n.pick(en, "电脑 IP 格式无效", "Invalid PC IPv4 address"))
                return null
            }
            onStatus(L10n.pick(en, "正在连接 $trimmedIp", "Connecting to $trimmedIp"))
            val target = try { InetAddress.getByName(trimmedIp) } catch (_: Throwable) { return null }
            openSocket(false).use { sock ->
                if (handshakeTarget(sock, target, mode, hint, name, stopping, attempts = 15, waitMs = 500)) {
                    return arrayOf("0.0.0.0", trimmedIp)
                }
            }
            return null
        }

        val initialTargets = collectTargets(context)
        if (!initialTargets.hasLanIface) {
            onStatus(L10n.pick(en, "未检测到局域网，请先连接 Wi-Fi 或开启热点", "No LAN found. Connect to Wi-Fi or enable hotspot"))
            return null
        }

        val req = encodeDiscoverReq(mode, hint, name)
        val buf = ByteArray(256)
        val dp = DatagramPacket(buf, buf.size)
        val searchingText = if (mode == 2) {
            L10n.pick(en, "正在通过热点查找电脑", "Searching for PC on hotspot")
        } else {
            L10n.pick(en, "正在同网查找电脑", "Searching for PC on LAN")
        }
        val failedPeers = HashMap<String, Long>()
        onStatus(searchingText)

        openSocket(bindDiscoveryPort = (mode == 2)).use { sock ->
            val end = System.currentTimeMillis() + 20_000L
            var lastSend = 0L
            while (!stopping() && System.currentTimeMillis() < end) {
                val now = System.currentTimeMillis()
                if (now - lastSend >= 600L) {
                    lastSend = now
                    val cur = collectTargets(context)
                    if (!cur.hasLanIface) {
                        onStatus(L10n.pick(en, "未检测到局域网，请先连接 Wi-Fi 或开启热点", "No LAN found. Connect to Wi-Fi or enable hotspot"))
                        return null
                    }
                    for (t in cur.targets) {
                        try {
                            sock.send(DatagramPacket(req, req.size, t, DISCOVERY_PORT))
                        } catch (_: Throwable) {}
                    }
                }
                try {
                    sock.receive(dp)
                } catch (_: SocketTimeoutException) {
                    continue
                } catch (_: Throwable) {
                    continue
                }
                val len = dp.length
                if (!hasMagic(buf, len)) continue
                val kind = buf[4].toInt() and 0xFF
                val m = buf[5].toInt() and 0xFF
                if (m != mode) continue

                val pcName = when {
                    kind == T_DISCOVER_RESP && len >= 13 && sameNonce(buf, 6, hint) -> readName(buf, len, 12)
                    kind == T_PC_ANNOUNCE && len >= 9 -> readName(buf, len, 8)
                    else -> null
                } ?: continue

                val pcIp = dp.address?.hostAddress ?: continue
                val failedAt = failedPeers[pcIp]
                if (failedAt != null && System.currentTimeMillis() - failedAt < 5_000L) {
                    continue
                }
                onStatus(L10n.pick(en, "正在连接 $pcName ($pcIp)", "Connecting to $pcName ($pcIp)"))
                if (handshakeTarget(sock, dp.address, mode, hint, name, stopping, attempts = 6, waitMs = 400)) {
                    return arrayOf("0.0.0.0", pcIp)
                }
                failedPeers[pcIp] = System.currentTimeMillis()
                onStatus(searchingText)
            }
        }
        return null
    }
}
