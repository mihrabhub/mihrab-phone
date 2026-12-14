package org.mihrab.mihrab_native

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.URI
import java.net.URL
import java.security.KeyStore
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicReference
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.net.ssl.HttpsURLConnection
import android.os.Handler
import android.os.Looper

/**
 * Nabra BYOK key vault + HTTPS-only transport — port of Capacitor MihrabAssistantVaultPlugin.java (same rules):
 * - Persistent keys: AndroidKeyStore AES-256-GCM, AAD = providerId|origin, private prefs excluded from backup.
 * - Session keys: process memory only.
 * - Plaintext keys never go back to Dart; the Bearer header is added here. Redirects off, private hosts blocked.
 * Channel 'org.mihrab/nabra' (names in lib/nabra/contracts.dart NabraChannel). Errors use the same codes as Capacitor.
 */
class NabraVault(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val STORE = "mihrab.assistant.vault.v1"
        private const val KEY_ALIAS = "mihrab.assistant.vault.v1"
        private const val MAX_KEY_LEN = 8192
        private const val MAX_BODY_LEN = 512 * 1024
        private const val MAX_RESPONSE_LEN = 2 * 1024 * 1024
        val ALLOWED_PROVIDERS = setOf("openai", "openrouter", "gemini", "groq", "deepseek", "custom")
    }

    private class Fail(val code: String) : Exception(code)
    private data class SessionEntry(val origin: String, val apiKey: String)

    private val sessionKeys = ConcurrentHashMap<String, SessionEntry>()
    private val executor = Executors.newCachedThreadPool()
    private val active = AtomicReference<HttpsURLConnection?>(null)
    private val main = Handler(Looper.getMainLooper())

    fun dispose() {
        sessionKeys.clear()
        active.getAndSet(null)?.let { runCatching { it.disconnect() } }
        executor.shutdownNow()
    }

    private fun prefs(): SharedPreferences = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)

    private fun vaultKey(create: Boolean): SecretKey? {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!store.containsAlias(KEY_ALIAS)) {
            if (!create) return null
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                init(KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256).build())
                generateKey()
            }
        }
        return store.getKey(KEY_ALIAS, null) as SecretKey?
    }

    private fun aad(providerId: String, origin: String) = "$providerId|$origin".toByteArray(Charsets.UTF_8)

    private fun seal(plain: String, providerId: String, origin: String): String {
        val key = vaultKey(true) ?: throw IllegalStateException("ENCRYPTION_UNAVAILABLE")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        cipher.updateAAD(aad(providerId, origin))
        val packed = cipher.iv + cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(packed, Base64.NO_WRAP)
    }

    private fun unseal(encoded: String?, providerId: String, origin: String): String? {
        if (encoded.isNullOrEmpty()) return null
        val key = vaultKey(false) ?: return null
        return try {
            val packed = Base64.decode(encoded, Base64.NO_WRAP)
            if (packed.size < 28) return null
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, packed, 0, 12))
            cipher.updateAAD(aad(providerId, origin))
            String(cipher.doFinal(packed, 12, packed.size - 12), Charsets.UTF_8)
        } catch (_: AEADBadTagException) { null } catch (_: IllegalArgumentException) { null }
    }

    private fun keyHint(k: String?): String = when {
        k.isNullOrEmpty() -> ""
        k.length > 8 -> k.substring(0, 3) + "••••••••" + k.substring(k.length - 3)
        else -> k.substring(0, 1) + "••••••••••••" + k.substring(k.length - 1)
    }

    private fun provider(id: String?): String = if (id != null && id in ALLOWED_PROVIDERS) id else throw Fail("UNKNOWN_PROVIDER")

    private fun normalizeOrigin(raw: String?): String {
        if (raw.isNullOrBlank()) throw Fail("INVALID_ENDPOINT")
        val uri = try { URI(raw.trim()) } catch (_: Exception) { throw Fail("INVALID_ENDPOINT") }
        if (!"https".equals(uri.scheme, ignoreCase = true)) throw Fail("HTTPS_REQUIRED")
        if (uri.userInfo != null || uri.rawQuery != null || uri.rawFragment != null) throw Fail("INVALID_ENDPOINT")
        val host = uri.host?.takeIf { it.isNotEmpty() } ?: throw Fail("INVALID_ENDPOINT")
        val lower = host.lowercase(Locale.ROOT)
        if (disallowedHost(lower)) throw Fail("PRIVATE_HOST_BLOCKED")
        val port = uri.port
        return "https://" + lower + if (port > 0 && port != 443) ":$port" else ""
    }

    private fun disallowedHost(host: String): Boolean {
        val h = if (host.startsWith("[") && host.endsWith("]")) host.substring(1, host.length - 1) else host
        if (h == "localhost" || h.endsWith(".localhost") || h.endsWith(".local") || h == "::1" || h == "0.0.0.0") return true
        if (Regex("(?:[0-9]{1,3}\\.){3}[0-9]{1,3}").matches(h)) {
            val p = h.split('.'); val b0 = p[0].toInt(); val b1 = p[1].toInt()
            if (b0 == 0 || b0 == 10 || b0 == 127) return true
            if (b0 == 169 && b1 == 254) return true
            if (b0 == 172 && b1 in 16..31) return true
            if (b0 == 192 && b1 == 168) return true
            if (b0 == 100 && b1 in 64..127) return true
        }
        return false
    }

    private fun verifyPublic(host: String) {
        val addrs = InetAddress.getAllByName(host)
        if (addrs.isEmpty()) throw Fail("PROVIDER_CONNECTION_FAILED")
        for (a in addrs) {
            if (a.isAnyLocalAddress || a.isLoopbackAddress || a.isLinkLocalAddress || a.isSiteLocalAddress || a.isMulticastAddress)
                throw Fail("PRIVATE_HOST_BLOCKED")
            val b = a.address
            if (b.size == 4) { val b0 = b[0].toInt() and 0xFF; val b1 = b[1].toInt() and 0xFF; if (b0 == 100 && b1 in 64..127) throw Fail("PRIVATE_HOST_BLOCKED") }
            else if (b.size == 16 && ((b[0].toInt() and 0xFF) and 0xFE) == 0xFC) throw Fail("PRIVATE_HOST_BLOCKED")
        }
    }

    private fun storedKey(providerId: String, expectedOrigin: String): String? {
        sessionKeys[providerId]?.let { if (it.origin != expectedOrigin) throw Fail("REENTER_KEY_FOR_NEW_HOST"); return it.apiKey }
        val p = prefs()
        val savedOrigin = p.getString("origin.$providerId", null)
        val sealed = p.getString("sealed.$providerId", null)
        if (sealed == null || savedOrigin == null) return null
        if (savedOrigin != expectedOrigin) throw Fail("REENTER_KEY_FOR_NEW_HOST")
        return unseal(sealed, providerId, savedOrigin) ?: run {
            p.edit().remove("sealed.$providerId").remove("origin.$providerId").remove("hint.$providerId").apply(); null
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "vaultSet" -> guard(result) { setKey(call) }
            "vaultList" -> guard(result) { listMeta() }
            "vaultHas" -> guard(result) { (listMeta()[provider(call.argument("providerId"))] as Map<*, *>)["hasKey"] }
            "vaultDelete" -> guard(result) { clearKey(call) }
            "providerCancel" -> { active.getAndSet(null)?.let { c -> executor.execute { runCatching { c.disconnect() } } }; result.success(null) }
            "vaultRequest" -> executor.execute {
                val out = runCatching { request(call) }
                main.post {
                    out.fold({ result.success(it) }, { e ->
                        val code = (e as? Fail)?.code ?: "PROVIDER_CONNECTION_FAILED"
                        result.error(code, code, null)
                    })
                }
            }
            else -> result.notImplemented()
        }
    }

    private inline fun guard(result: MethodChannel.Result, body: () -> Any?) {
        try { result.success(body()) }
        catch (e: Fail) { result.error(e.code, e.code, null) }
        catch (_: Exception) { result.error("ENCRYPTION_UNAVAILABLE", "ENCRYPTION_UNAVAILABLE", null) }
    }

    private fun setKey(call: MethodCall): Map<String, Any> {
        val id = provider(call.argument("providerId"))
        val origin = normalizeOrigin(call.argument("origin"))
        val storage = call.argument<String>("storage") ?: "session"
        if (storage != "session" && storage != "persistent") throw Fail("INVALID_KEY_STORAGE")
        val apiKey = call.argument<String>("apiKey") ?: ""
        if (apiKey.isEmpty() || apiKey.length > MAX_KEY_LEN) throw Fail("API_KEY_REQUIRED")
        val ed = prefs().edit()
        if (storage == "persistent") {
            val sealed = seal(apiKey, id, origin)
            sessionKeys.remove(id)
            ed.putString("sealed.$id", sealed).putString("origin.$id", origin).putString("hint.$id", keyHint(apiKey))
            if (!ed.commit()) throw IllegalStateException("ENCRYPTION_UNAVAILABLE")
        } else {
            sessionKeys[id] = SessionEntry(origin, apiKey)
            ed.remove("sealed.$id").remove("origin.$id").remove("hint.$id").apply()
        }
        return mapOf("hasKey" to true, "keyHint" to keyHint(apiKey), "storage" to storage, "origin" to origin)
    }

    private fun listMeta(): Map<String, Any> {
        val p = prefs()
        return ALLOWED_PROVIDERS.associateWith { id ->
            val s = sessionKeys[id]
            when {
                s != null -> mapOf("hasKey" to true, "keyHint" to keyHint(s.apiKey), "storage" to "session", "origin" to s.origin)
                p.contains("sealed.$id") && p.contains("origin.$id") -> mapOf("hasKey" to true,
                    "keyHint" to (p.getString("hint.$id", "••••••••") ?: ""), "storage" to "persistent", "origin" to (p.getString("origin.$id", "") ?: ""))
                else -> mapOf("hasKey" to false, "keyHint" to "", "storage" to "session", "origin" to "")
            }
        }
    }

    private fun clearKey(call: MethodCall): Any? {
        val id = provider(call.argument("providerId"))
        sessionKeys.remove(id)
        prefs().edit().remove("sealed.$id").remove("origin.$id").remove("hint.$id").commit()
        return null
    }

    /** {providerId, url, method GET|POST, body?, apiKey? (ephemeral)} -> {status, body}. */
    private fun request(call: MethodCall): Map<String, Any> {
        var conn: HttpsURLConnection? = null
        try {
            val id = provider(call.argument("providerId"))
            val rawUrl = call.argument<String>("url") ?: ""
            val method = call.argument<String>("method") ?: "GET"
            if (method != "GET" && method != "POST") throw Fail("INVALID_REQUEST")
            val origin = normalizeOrigin(rawUrl)
            val url = URL(rawUrl.trim())
            verifyPublic(url.host)
            val ephemeral = call.argument<String>("apiKey") ?: ""
            if (ephemeral.length > MAX_KEY_LEN) throw Fail("INVALID_API_KEY")
            val bearer = ephemeral.ifEmpty { storedKey(id, origin) }
            if (bearer.isNullOrEmpty()) throw Fail("API_KEY_REQUIRED")

            conn = url.openConnection() as HttpsURLConnection
            conn.instanceFollowRedirects = false
            conn.useCaches = false
            conn.connectTimeout = 20_000
            conn.readTimeout = 180_000
            conn.requestMethod = method
            conn.setRequestProperty("Authorization", "Bearer $bearer")
            conn.setRequestProperty("Accept", "application/json")
            active.set(conn)
            if (method == "POST") {
                val body = call.argument<String>("body") ?: throw Fail("INVALID_REQUEST")
                if (body.length > MAX_BODY_LEN) throw Fail("INVALID_REQUEST")
                val payload = body.toByteArray(Charsets.UTF_8)
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                conn.setFixedLengthStreamingMode(payload.size)
                conn.outputStream.use { it.write(payload) }
            }
            val status = conn.responseCode
            if (status in 300..399) throw Fail("REDIRECT_BLOCKED")
            val stream = if (status in 200..399) conn.inputStream else conn.errorStream
            val buf = ByteArrayOutputStream()
            stream?.use { s ->
                val chunk = ByteArray(8192); var total = 0
                while (true) {
                    val n = s.read(chunk); if (n <= 0) break
                    val take = minOf(n, MAX_RESPONSE_LEN - total)
                    if (take > 0) { buf.write(chunk, 0, take); total += take }
                    if (total >= MAX_RESPONSE_LEN) break
                }
            }
            return mapOf("status" to status, "body" to buf.toString("UTF-8"))
        } catch (e: Fail) { throw e }
        catch (_: Exception) { throw Fail("PROVIDER_CONNECTION_FAILED") }
        finally {
            conn?.let { active.compareAndSet(it, null); runCatching { it.disconnect() } }
        }
    }
}
