package org.mihrab.mihrab_native;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.io.ByteArrayOutputStream;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.Arrays;
import java.util.Map;
import javax.crypto.AEADBadTagException;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLContext;
import javax.net.ssl.X509TrustManager;
import org.json.JSONObject;

/**
 * Local sync transport for the Flutter app, ported from mihrab-phone's MihrabLocalSyncPlugin: the link state
 * sealed with an Android Keystore AES-GCM key, and the TLS 1.3 exchange with the desktop pinned to the SHA-256
 * of its certificate, on a private address and port 17777 only. The sync logic itself is the Rust core's.
 */
final class MihrabLocalSync {
    interface Done {
        void ok(JSONObject result);
        void fail(String code, String message);
    }

    private static final String KEY = "mihrab.local-sync.v1";
    private static final int MAX = 256 * 1024;

    private static String arg(Map<String, Object> args, String key, String fallback) {
        Object value = args == null ? null : args.get(key);
        return value == null ? fallback : String.valueOf(value);
    }

    private static SecretKey storageKey(boolean create) throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        if (!store.containsAlias(KEY)) {
            if (!create) return null;
            KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
            generator.init(new KeyGenParameterSpec.Builder(KEY,
                    KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256).build());
            generator.generateKey();
        }
        return (SecretKey) store.getKey(KEY, null);
    }

    static void loadState(Context context, Done call) {
        try {
            android.content.SharedPreferences preferences =
                    context.getSharedPreferences(KEY, Context.MODE_PRIVATE);
            String encoded = preferences.getString("sealed", null);
            JSONObject result = new JSONObject();
            if (encoded != null) {
                SecretKey key = storageKey(false);
                String state = key == null ? null : unseal(encoded, key);
                if (state == null) {
                    if (!preferences.edit().remove("sealed").commit()) throw new IllegalStateException();
                    result.put("recovered", true);
                } else {
                    result.put("state", state);
                }
            }
            call.ok(result);
        } catch (Exception error) {
            call.fail("LOCAL_SYNC_STORE_OPEN_FAILED", "تعذر فتح مخزن الربط المحلي.");
        }
    }

    private static String unseal(String encoded, SecretKey key) throws Exception {
        try {
            byte[] packed = Base64.decode(encoded, Base64.NO_WRAP);
            if (packed.length < 28) return null;
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, packed, 0, 12));
            return new String(cipher.doFinal(packed, 12, packed.length - 12), StandardCharsets.UTF_8);
        } catch (AEADBadTagException | IllegalArgumentException unreadable) {
            return null;
        }
    }

    static void saveState(Context context, Map<String, Object> args, Done call) {
        try {
            String state = arg(args, "state", "");
            if (state.length() > MAX) throw new IllegalArgumentException();
            android.content.SharedPreferences.Editor editor =
                context.getSharedPreferences(KEY, Context.MODE_PRIVATE).edit();
            if (state.isEmpty()) editor.remove("sealed");
            else {
                Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
                cipher.init(Cipher.ENCRYPT_MODE, storageKey(true));
                ByteArrayOutputStream packed = new ByteArrayOutputStream();
                packed.write(cipher.getIV());
                packed.write(cipher.doFinal(state.getBytes(StandardCharsets.UTF_8)));
                editor.putString("sealed", Base64.encodeToString(packed.toByteArray(), Base64.NO_WRAP));
            }
            if (!editor.commit()) throw new IllegalStateException();
            call.ok(new JSONObject());
        } catch (Exception error) { call.fail("error", "تعذر حفظ بيانات الربط."); }
    }

    private static boolean privateIp(String host) {
        if (host == null || !host.matches("(?:[0-9]{1,3}\\.){3}[0-9]{1,3}")) return false;
        int[] bytes = Arrays.stream(host.split("\\.")).mapToInt(Integer::parseInt).toArray();
        for (int value : bytes) if (value > 255) return false;
        return bytes[0] == 10 || (bytes[0] == 192 && bytes[1] == 168) ||
                (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31);
    }

    static void exchange(Map<String, Object> args, Done call) {
        new Thread(() -> {
            HttpsURLConnection connection = null;
            try {
                String host = arg(args, "host", null);
                String pin = arg(args, "pin", "");
                String route = arg(args, "route", "");
                if (!privateIp(host) || !pin.matches("[0-9a-f]{64}") ||
                        !Arrays.asList("/pair", "/pair-status", "/status", "/exchange", "/unlink", "/drop-location", "/configure").contains(route))
                    throw new IllegalArgumentException("invalid_local_endpoint");
                byte[] expected = new byte[32];
                for (int i = 0; i < expected.length; i++)
                    expected[i] = (byte) Integer.parseInt(pin.substring(i * 2, i * 2 + 2), 16);
                X509TrustManager verifier = new X509TrustManager() {
                    @Override public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
                    @Override public void checkClientTrusted(X509Certificate[] chain, String type) throws CertificateException {
                        throw new CertificateException("client_certificate_not_expected");
                    }
                    @Override public void checkServerTrusted(X509Certificate[] chain, String type) throws CertificateException {
                        if (chain == null || chain.length != 1) throw new CertificateException("unexpected_certificate_chain");
                        chain[0].checkValidity();
                        try {
                            byte[] fingerprint = MessageDigest.getInstance("SHA-256").digest(chain[0].getEncoded());
                            if (!MessageDigest.isEqual(expected, fingerprint)) throw new CertificateException("wrong_device_pin");
                        } catch (java.security.GeneralSecurityException error) { throw new CertificateException(error); }
                    }
                };
                SSLContext tls = SSLContext.getInstance("TLSv1.3");
                tls.init(null, new X509TrustManager[]{verifier}, new SecureRandom());
                javax.net.ssl.SSLSocketFactory baseFactory = tls.getSocketFactory();
                javax.net.ssl.SSLSocketFactory tls13Only = new javax.net.ssl.SSLSocketFactory() {
                    private java.net.Socket tighten(java.net.Socket socket) {
                        if (socket instanceof javax.net.ssl.SSLSocket) {
                            ((javax.net.ssl.SSLSocket) socket).setEnabledProtocols(new String[]{"TLSv1.3"});
                        }
                        return socket;
                    }
                    @Override public String[] getDefaultCipherSuites() { return baseFactory.getDefaultCipherSuites(); }
                    @Override public String[] getSupportedCipherSuites() { return baseFactory.getSupportedCipherSuites(); }
                    @Override public java.net.Socket createSocket(java.net.Socket s, String h, int p, boolean a) throws java.io.IOException { return tighten(baseFactory.createSocket(s, h, p, a)); }
                    @Override public java.net.Socket createSocket(String h, int p) throws java.io.IOException { return tighten(baseFactory.createSocket(h, p)); }
                    @Override public java.net.Socket createSocket(String h, int p, java.net.InetAddress lh, int lp) throws java.io.IOException { return tighten(baseFactory.createSocket(h, p, lh, lp)); }
                    @Override public java.net.Socket createSocket(java.net.InetAddress h, int p) throws java.io.IOException { return tighten(baseFactory.createSocket(h, p)); }
                    @Override public java.net.Socket createSocket(java.net.InetAddress a, int p, java.net.InetAddress la, int lp) throws java.io.IOException { return tighten(baseFactory.createSocket(a, p, la, lp)); }
                };
                connection = (HttpsURLConnection) new URL("https://" + host + ":17777" + route).openConnection(java.net.Proxy.NO_PROXY);
                connection.setSSLSocketFactory(tls13Only);
                connection.setHostnameVerifier((hostname, session) -> {
                    if (!host.equals(hostname) || !"TLSv1.3".equals(session.getProtocol())) return false;
                    try {
                        java.security.cert.Certificate[] peer = session.getPeerCertificates();
                        if (peer == null || peer.length != 1) return false;
                        byte[] fp = MessageDigest.getInstance("SHA-256").digest(peer[0].getEncoded());
                        return MessageDigest.isEqual(expected, fp);
                    } catch (Exception e) {
                        return false;
                    }
                });
                connection.setInstanceFollowRedirects(false);
                connection.setConnectTimeout(4500);
                connection.setReadTimeout(6500);
                connection.setRequestMethod("POST");
                connection.setRequestProperty("Content-Type", "application/json");
                connection.setRequestProperty("Accept", "application/json");
                connection.setRequestProperty("Cache-Control", "no-store");
                String token = arg(args, "token", "");
                if (!token.isEmpty()) {
                    if (!token.matches("[A-Za-z0-9_-]{43}")) throw new IllegalArgumentException("invalid_token");
                    connection.setRequestProperty("Authorization", "Bearer " + token);
                }
                byte[] body = arg(args, "body", "{}").getBytes(StandardCharsets.UTF_8);
                if (body.length > MAX) throw new IllegalArgumentException("payload_too_large");
                connection.setDoOutput(true);
                connection.setFixedLengthStreamingMode(body.length);
                try (java.io.OutputStream out = connection.getOutputStream()) { out.write(body); }
                int status = connection.getResponseCode();
                JSONObject result = new JSONObject();
                result.put("status", status);
                java.io.InputStream response = status < 400
                        ? connection.getInputStream() : connection.getErrorStream();
                if (response != null) {
                    try (java.io.InputStream input = response) {
                        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                        byte[] chunk = new byte[8192];
                        int n;
                        while ((n = input.read(chunk)) != -1) {
                            if (bytes.size() + n > MAX) throw new IllegalStateException("oversized_response");
                            bytes.write(chunk, 0, n);
                        }
                        result.put("body", bytes.toString("UTF-8"));
                    }
                }
                call.ok(result);
            } catch (Exception error) {
                android.util.Log.w("MihrabLocalSync", error.getClass().getSimpleName());
                if (error instanceof javax.net.ssl.SSLException)
                    call.fail("sync_identity_failed", "تعذر التحقق من هوية الحاسوب. أنشئ رمز ربط جديدًا وتحقق من ضبط الساعة على الجهازين.");
                else if (error instanceof java.net.SocketException || error instanceof java.net.SocketTimeoutException)
                    call.fail("sync_network_unreachable", "تعذر الوصول إلى الحاسوب على TCP 17777. تحقق من الشبكة المحلية وجدار الحماية في الحاسوب.");
                else call.fail("sync_transport_failed", "تعذر الاتصال بالحاسوب عبر الشبكة المحلية الموثّقة.");
            }
            finally { if (connection != null) connection.disconnect(); }
        }, "mihrab-local-sync").start();
    }
}
