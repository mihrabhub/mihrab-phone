package org.mihrab.mihrab_native

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * Two small things, all on the phone:
 * - Files sealed with a password: PBKDF2-HMAC-SHA256 (210 000 rounds) gives an AES-256 key; AES-GCM seals the text.
 * - Secrets kept for the user (the log-file passwords). On Android 9+ with a screen lock, Google's backup of the
 *   phone is end-to-end encrypted with that lock, so they are kept in the app's private storage (PLAIN) and travel to
 *   a new phone with the backup. Otherwise they are sealed by an Android Keystore key (SEALED) and stay on this phone.
 */
object MihrabVault {
    private const val ROUNDS = 210_000
    private const val ALIAS = "mihrab_vault"
    private const val PREFS = "mihrab_vault"
    private const val PLAIN = "mihrab_vault_backup"

    private fun backupSafe(ctx: Context): Boolean =
        android.os.Build.VERSION.SDK_INT >= 28 &&
            (ctx.getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager).isDeviceSecure

    private fun b64(b: ByteArray) = Base64.encodeToString(b, Base64.NO_WRAP)
    private fun unb64(s: String) = Base64.decode(s, Base64.NO_WRAP)

    private fun derive(password: String, salt: ByteArray): SecretKey {
        val spec = PBEKeySpec(password.toCharArray(), salt, ROUNDS, 256)
        val raw = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded
        spec.clearPassword()
        return SecretKeySpec(raw, "AES")
    }

    /** Returns "salt.iv.data" (base64 parts). */
    fun seal(text: String, password: String): String {
        val rnd = SecureRandom()
        val salt = ByteArray(16).also { rnd.nextBytes(it) }
        val iv = ByteArray(12).also { rnd.nextBytes(it) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, derive(password, salt), GCMParameterSpec(128, iv))
        return "${b64(salt)}.${b64(iv)}.${b64(c.doFinal(text.toByteArray(Charsets.UTF_8)))}"
    }

    /** Null for a wrong password or a changed file. */
    fun open(sealed: String, password: String): String? = runCatching {
        val (salt, iv, data) = sealed.split('.').map(::unb64)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, derive(password, salt), GCMParameterSpec(128, iv))
        String(c.doFinal(data), Charsets.UTF_8)
    }.getOrNull()

    private fun deviceKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return g.generateKey()
    }

    fun put(ctx: Context, name: String, value: String?): Boolean {
        val plain = ctx.getSharedPreferences(PLAIN, Context.MODE_PRIVATE)
        if (value != null && backupSafe(ctx)) {
            plain.edit().putString(name, value).apply()
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(name).apply()
            return true
        }
        plain.edit().remove(name).apply()
        return putSealed(ctx, name, value)
    }

    private fun putSealed(ctx: Context, name: String, value: String?): Boolean = runCatching {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        if (value == null) {
            prefs.remove(name)
        } else {
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.ENCRYPT_MODE, deviceKey())
            prefs.putString(name, "${b64(c.iv)}.${b64(c.doFinal(value.toByteArray(Charsets.UTF_8)))}")
        }
        prefs.apply()
        true
    }.getOrDefault(false)

    fun get(ctx: Context, name: String): String? {
        ctx.getSharedPreferences(PLAIN, Context.MODE_PRIVATE).getString(name, null)?.let { return it }
        val sealed = getSealed(ctx, name) ?: return null
        // A lock set since: move it where the backup carries it.
        if (backupSafe(ctx)) put(ctx, name, sealed)
        return sealed
    }

    private fun getSealed(ctx: Context, name: String): String? = runCatching {
        val s = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(name, null) ?: return null
        val (iv, data) = s.split('.').map(::unb64)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, deviceKey(), GCMParameterSpec(128, iv))
        String(c.doFinal(data), Charsets.UTF_8)
    }.getOrNull()
}
