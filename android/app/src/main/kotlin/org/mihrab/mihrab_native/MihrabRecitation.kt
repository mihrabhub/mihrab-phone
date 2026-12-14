package org.mihrab.mihrab_native

import android.content.Context
import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * Recitation audio for the Flutter reader (recitation.js `audio` element and fetchPackage/verifiedPackage):
 *  - fetch(): downloads one surah package from the project's GitHub release, checks its size, the Ogg/Opus header
 *    and its SHA-256 exactly like verifiedPackage, and keeps it in the app's own recitation cache.
 *  - the player: one ExoPlayer per loaded file (exact Ogg seeking); position in ms, rate with pitch kept, volume.
 * Nothing is downloaded unless the reader asks for a package the user chose.
 */
class MihrabRecitation(private val context: Context) {
    private var player: ExoPlayer? = null
    private var loaded: String? = null
    private var rate = 1f
    private var volume = 1f
    @Volatile private var completed = false

    private val cacheDir: File get() = File(context.filesDir, "recitations").apply { mkdirs() }

    private val allowed = listOf(
        "https://github.com/mihrabhub/mihrab-recitations/releases/download/recitations-opus-v1/" to
            Regex("^(?:fatiha\\.json|(?:hafs|warsh)-\\d{3}\\.opus)$"),
        "https://github.com/mihrabhub/mihrab-recitations/releases/download/husary-hafs-opus-v1/" to
            Regex("^hafs-husary-\\d{3}\\.opus$"),
    )

    fun cached(name: String): String? = File(cacheDir, name).takeIf { it.isFile }?.absolutePath

    fun cacheList(): List<Map<String, Any>> = (cacheDir.listFiles() ?: emptyArray()).filter { it.isFile }.map {
        mapOf("name" to it.name, "bytes" to it.length(), "modified" to it.lastModified())
    }

    fun remove(name: String): Boolean = File(cacheDir, name).let { !it.exists() || it.delete() }

    /** Downloads and verifies one package; returns its path. Runs on a worker thread. */
    fun fetch(base: String, name: String, bytes: Long, sha256: String?): String {
        val rule = allowed.firstOrNull { it.first == base } ?: throw IllegalArgumentException("Recitation source not allowed")
        if (!rule.second.matches(name)) throw IllegalArgumentException("Recitation file not allowed")
        cached(name)?.let { if (File(it).length() == bytes) return it }
        val connection = (URL(base + name).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15000
            readTimeout = 30000
            instanceFollowRedirects = true
        }
        try {
            if (connection.responseCode != 200) throw IllegalStateException("Recitation asset could not be fetched")
            val data = connection.inputStream.use { it.readBytes() }
            val header = String(data.copyOfRange(0, minOf(64, data.size)), Charsets.ISO_8859_1)
            if (data.size.toLong() != bytes || !header.startsWith("OggS") || !header.contains("OpusHead")) {
                throw IllegalStateException("Recitation package failed verification")
            }
            if (!sha256.isNullOrEmpty()) {
                val digest = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
                if (digest != sha256) throw IllegalStateException("Recitation package failed verification")
            }
            val part = File(cacheDir, "$name.part")
            part.writeBytes(data)
            val target = File(cacheDir, name)
            if (!part.renameTo(target)) throw IllegalStateException("Recitation package could not be stored")
            return target.absolutePath
        } finally {
            connection.disconnect()
        }
    }

    // ExoPlayer, not MediaPlayer: MediaPlayer's Ogg/Opus extractor estimates seek targets from the bitrate, so in a
    // long package (al-Baqara, ~2 h) a seek to 27.7 s lands near 46 s and a single ayah stops after one word.
    // Media3's Ogg seeker bisects the file to the exact granule; EXACT seek parameters keep the ayah boundaries.
    fun load(path: String): Boolean {
        if (loaded == path && player != null) return true
        release()
        val p = ExoPlayer.Builder(context).build()
        p.setAudioAttributes(
            androidx.media3.common.AudioAttributes.Builder().setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH).build(),
            false,
        )
        p.setSeekParameters(SeekParameters.EXACT)
        p.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_ENDED) completed = true
            }
        })
        p.setMediaItem(MediaItem.fromUri(Uri.fromFile(File(path))))
        p.volume = volume
        p.playbackParameters = PlaybackParameters(rate, 1f)
        p.prepare()
        player = p
        loaded = path
        completed = false
        return true
    }

    fun play() {
        val p = player ?: return
        completed = false
        p.playbackParameters = PlaybackParameters(rate, 1f)
        p.play()
    }

    fun pause() { player?.pause() }

    fun seek(ms: Int) {
        val p = player ?: return
        completed = false
        p.seekTo(ms.toLong())
    }

    fun setRate(r: Double) {
        rate = r.toFloat()
        player?.playbackParameters = PlaybackParameters(rate, 1f)
    }

    fun setVolume(v: Double) {
        volume = v.toFloat().coerceIn(0f, 1f)
        player?.volume = volume
    }

    fun state(): Map<String, Any> {
        val p = player
        val duration = p?.duration?.takeIf { it != C.TIME_UNSET } ?: 0L
        return mapOf(
            "position" to (p?.currentPosition ?: 0L).toInt(),
            "duration" to duration.toInt(),
            "playing" to (p?.playWhenReady ?: false),
            "completed" to completed,
        )
    }

    fun release() {
        player?.release()
        player = null
        loaded = null
    }
}
