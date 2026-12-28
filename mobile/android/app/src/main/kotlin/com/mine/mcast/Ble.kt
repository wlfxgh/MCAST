package com.mine.mcast

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.content.pm.PackageManager
import android.os.ParcelUuid
import android.util.Log
import java.security.SecureRandom
import java.util.UUID

/** Non-connectable BLE advertiser for discovery and channel-switch abort signaling. */
@SuppressLint("MissingPermission")
internal class Ble private constructor(
    private val advertiser: BluetoothLeAdvertiser,
    pairId: ByteArray?,
    private val service: UUID,
) {
    companion object {
        val SERVICE: UUID = UUID.fromString("6d636173-7400-4d43-8a53-540000000001")
        val ABORT_SERVICE: UUID = UUID.fromString("6d636173-7400-4d43-8a53-540000000002")
        const val COMPANY = 0xFFFF

        fun start(c: Context, lastPairId: ByteArray?): Ble? = start(c, lastPairId, SERVICE)
        fun startAbort(c: Context, pairId: ByteArray?): Ble? = start(c, pairId, ABORT_SERVICE)

        private fun start(c: Context, pairId: ByteArray?, serviceUuid: UUID): Ble? {
            if (c.checkSelfPermission(Manifest.permission.BLUETOOTH_ADVERTISE) != PackageManager.PERMISSION_GRANTED) {
                return null
            }
            val mgr = c.getSystemService(BluetoothManager::class.java) ?: return null
            val adapter = mgr.adapter ?: return null
            if (!adapter.isEnabled) return null
            return try {
                val adv = adapter.bluetoothLeAdvertiser ?: return null
                Ble(adv, pairId, serviceUuid)
            } catch (e: RuntimeException) {
                Log.w("mcast", "ble unavailable", e)
                null
            }
        }
    }

    val id = ByteArray(6)
    @Volatile var failed = false
        private set

    private val callback = object : AdvertiseCallback() {
        override fun onStartSuccess(s: AdvertiseSettings) {
            Log.i("mcast", if (service == ABORT_SERVICE) "ble abort advertising" else "ble advertising")
        }

        override fun onStartFailure(code: Int) {
            Log.w("mcast", "ble advertise failed $code")
            failed = true
        }
    }

    init {
        val payload = try {
            Core.blePayload(pairId ?: ByteArray(0))
        } catch (_: Throwable) {
            ByteArray(0)
        }
        if (payload.size == id.size) {
            System.arraycopy(payload, 0, id, 0, id.size)
        } else {
            SecureRandom().nextBytes(id)
        }
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setConnectable(false)
            .build()
        val data = AdvertiseData.Builder()
            .addServiceUuid(ParcelUuid(service))
            .addManufacturerData(COMPANY, id)
            .build()
        advertiser.startAdvertising(settings, data, callback)
    }

    fun close() {
        try {
            advertiser.stopAdvertising(callback)
        } catch (e: RuntimeException) {
            Log.w("mcast", "ble close", e)
        }
    }
}
