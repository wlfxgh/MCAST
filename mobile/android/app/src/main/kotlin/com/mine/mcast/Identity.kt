package com.mine.mcast

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.math.BigInteger
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec

internal class Identity {
    companion object {
        private const val ALIAS = "mcast-identity"

        private fun prefs(c: Context): SharedPreferences =
            c.getSharedPreferences("peers", Context.MODE_PRIVATE)

        fun trusted(c: Context): ByteArray {
            val out = ByteArrayOutputStream()
            for (s in prefs(c).getStringSet("records", emptySet()).orEmpty()) {
                val b = Base64.decode(s, Base64.NO_WRAP)
                if (b.size == 97) out.write(b, 0, b.size)
            }
            return out.toByteArray()
        }

        fun trust(c: Context, record97: ByteArray) {
            if (record97.size != 97) return
            val set = HashSet(prefs(c).getStringSet("records", emptySet()).orEmpty())
            set.add(Base64.encodeToString(record97, Base64.NO_WRAP))
            val last = Base64.encodeToString(record97.copyOf(32), Base64.NO_WRAP)
            prefs(c).edit().putStringSet("records", set).putString("last_pair_id", last).apply()
        }

        fun markUsed(c: Context, pairId32: ByteArray) {
            if (pairId32.size != 32) return
            prefs(c).edit().putString("last_pair_id", Base64.encodeToString(pairId32, Base64.NO_WRAP)).apply()
        }

        fun lastPairId(c: Context): ByteArray? {
            val s = prefs(c).getString("last_pair_id", null) ?: return null
            val b = Base64.decode(s, Base64.NO_WRAP)
            return if (b.size == 32) b else null
        }

        fun forgetAll(c: Context) {
            prefs(c).edit().clear().apply()
        }

        private fun put(v: BigInteger, out: ByteArray, off: Int) {
            val b = v.toByteArray()
            val n = minOf(32, b.size)
            System.arraycopy(b, b.size - n, out, off + 32 - n, n)
        }
    }

    private val key: PrivateKey
    val pub: ByteArray = ByteArray(65)

    init {
        val ks = KeyStore.getInstance("AndroidKeyStore")
        ks.load(null)
        if (!ks.containsAlias(ALIAS)) {
            val gen = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
            gen.initialize(
                KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                    .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                    .setDigests(KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256)
                    .build()
            )
            gen.generateKeyPair()
        }
        key = ks.getKey(ALIAS, null) as PrivateKey
        val p = ks.getCertificate(ALIAS).publicKey as ECPublicKey
        pub[0] = 4
        put(p.w.affineX, pub, 1)
        put(p.w.affineY, pub, 33)
    }

    fun sign(digest: ByteArray): ByteArray {
        val s = Signature.getInstance("NONEwithECDSA")
        s.initSign(key)
        s.update(digest)
        val der = s.sign()
        var i = 2
        val rl = der[i + 1].toInt()
        val r = BigInteger(1, der.copyOfRange(i + 2, i + 2 + rl))
        i += 2 + rl
        val sl = der[i + 1].toInt()
        val sv = BigInteger(1, der.copyOfRange(i + 2, i + 2 + sl))
        val out = ByteArray(64)
        put(r, out, 0)
        put(sv, out, 32)
        return out
    }
}
