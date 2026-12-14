package org.mihrab.mihrab_native

import android.util.Base64
import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.SecureRandom
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.X509EncodedKeySpec
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Encrypts the location attached to a bug report so only the Mihrab team can read it.
 * ECDH on P-256 with a fresh key each time, HKDF-SHA256, then AES-256-GCM. Only the public key is here;
 * the private key never leaves the team's computer (tools/report-decrypt.py reads this format).
 * Output: base64url( compressed ephemeral point (33) | nonce (12) | ciphertext + tag ).
 */
object MihrabReportCrypto {
    private const val PUBLIC_KEY =
        "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEmbwdfVOJ0GtqU22amiEzi2p3qBUpG/6A4cv/LBKfa81Ee1nNy2XLxKH3zz/cLpy5Sp1t7rhtcFhEbPhShbyCpg=="
    private val INFO = "mihrab-report-v1".toByteArray()

    fun encrypt(text: String): String {
        val kf = KeyFactory.getInstance("EC")
        val team = kf.generatePublic(X509EncodedKeySpec(Base64.decode(PUBLIC_KEY, Base64.DEFAULT)))
        val gen = KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }
        val eph = gen.generateKeyPair()
        val secret = KeyAgreement.getInstance("ECDH").run {
            init(eph.private)
            doPhase(team, true)
            generateSecret()
        }
        val key = hkdf(secret)
        val nonce = ByteArray(12).also { SecureRandom().nextBytes(it) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, nonce))
        val sealed = cipher.doFinal(text.toByteArray(Charsets.UTF_8))
        val blob = compressed(eph.public as ECPublicKey) + nonce + sealed
        return Base64.encodeToString(blob, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
    }

    /** HKDF-SHA256 with an empty salt, 32 bytes out. */
    private fun hkdf(ikm: ByteArray): ByteArray {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(ByteArray(32), "HmacSHA256"))
        val prk = mac.doFinal(ikm)
        mac.init(SecretKeySpec(prk, "HmacSHA256"))
        mac.update(INFO)
        mac.update(1)
        return mac.doFinal()
    }

    private fun compressed(pub: ECPublicKey): ByteArray {
        fun fixed(n: BigInteger): ByteArray {
            val b = n.toByteArray()
            return when {
                b.size == 32 -> b
                b.size > 32 -> b.copyOfRange(b.size - 32, b.size)
                else -> ByteArray(32 - b.size) + b
            }
        }
        val prefix = if (pub.w.affineY.testBit(0)) 3 else 2
        return byteArrayOf(prefix.toByte()) + fixed(pub.w.affineX)
    }
}
