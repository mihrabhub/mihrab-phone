package org.mihrab.mihrab_native

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.cache.Cache
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.CacheEvictor
import androidx.media3.datasource.cache.CacheSpan
import androidx.media3.datasource.cache.ContentMetadata
import androidx.media3.datasource.cache.SimpleCache
import java.io.File
import java.util.TreeSet
import java.util.concurrent.ConcurrentHashMap

/**
 * Temporary cache for lesson audio («كاش الصوتيات»), in the app's cache dir.
 * - Cap 500 MB; when full the least recently used parts go first.
 * - The lesson being played (or being saved) is pinned: it may grow past the cap so a long lesson is
 *   kept whole while it plays. One minute after it stops (and is not resumed) the pin is lifted and
 *   anything over the cap is trimmed.
 * - «تنزيل» copies a lesson out of the cache into app files (only missing parts come from the network),
 *   then drops it from the cache.
 */
@OptIn(UnstableApi::class)
object MihrabAudioCache {
    const val MAX_BYTES = 500L * 1024 * 1024
    private const val UNPIN_DELAY_MS = 60_000L

    @Volatile private var cache: SimpleCache? = null
    private val evictor = PinningEvictor(MAX_BYTES)
    private val main = Handler(Looper.getMainLooper())
    private val unpinTasks = HashMap<String, Runnable>()
    private val exportProgress = ConcurrentHashMap<String, Double>()

    fun dir(context: Context) = File(context.cacheDir, "audio")

    @Synchronized
    fun get(context: Context): SimpleCache {
        cache?.let { return it }
        val c = SimpleCache(dir(context), evictor, StandaloneDatabaseProvider(context.applicationContext))
        cache = c
        return c
    }

    private fun http() = DefaultHttpDataSource.Factory()
        .setUserAgent("Mihrab/1.0")
        .setConnectTimeoutMs(25_000)
        .setReadTimeoutMs(45_000)
        .setAllowCrossProtocolRedirects(true)

    fun dataSourceFactory(context: Context): CacheDataSource.Factory = CacheDataSource.Factory()
        .setCache(get(context))
        .setUpstreamDataSourceFactory(http())
        .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)

    /** Playing (or saving) [key]: never evicted, may exceed the cap. */
    fun pin(key: String) {
        unpinTasks.remove(key)?.let { main.removeCallbacks(it) }
        evictor.pinned.add(key)
    }

    /** Stopped: lift the pin after a minute unless it is pinned again meanwhile. */
    fun unpinLater(context: Context, key: String) {
        unpinTasks.remove(key)?.let { main.removeCallbacks(it) }
        val task = Runnable {
            unpinTasks.remove(key)
            evictor.pinned.remove(key)
            cache?.let { c -> Thread { evictor.trim(c) }.start() }
        }
        unpinTasks[key] = task
        main.postDelayed(task, UNPIN_DELAY_MS)
    }

    fun isPinned(key: String) = evictor.pinned.contains(key)

    fun list(context: Context): List<Map<String, Any>> {
        val c = get(context)
        return c.keys.mapNotNull { key ->
            val bytes = c.getCachedSpans(key).sumOf { it.length }
            if (bytes <= 0) return@mapNotNull null
            val total = ContentMetadata.getContentLength(c.getContentMetadata(key))
            mapOf(
                "key" to key,
                "bytes" to bytes,
                "total" to (if (total == C.LENGTH_UNSET.toLong()) -1L else total),
                "inUse" to isPinned(key),
            )
        }
    }

    fun totalBytes(context: Context): Long = runCatching { get(context).cacheSpace }.getOrDefault(0L)

    fun remove(context: Context, key: String): Boolean {
        if (isPinned(key)) return false
        runCatching { get(context).removeResource(key) }
        return true
    }

    /** Empties the cache except what is in use now. */
    fun clear(context: Context) {
        val c = get(context)
        for (key in c.keys.toList()) if (!isPinned(key)) runCatching { c.removeResource(key) }
    }

    fun progressOf(url: String): Double = exportProgress[url] ?: -1.0

    /** Copies [url] to [target] through the cache (missing parts from the network), then drops it from the cache. */
    fun export(context: Context, url: String, target: File, done: (Long?, String?) -> Unit) {
        Thread {
            // A lesson playing right now keeps its cache and its pin; LRU trims it later.
            val playing = isPinned(url)
            pin(url)
            exportProgress[url] = 0.0
            val tmp = File(target.path + ".part")
            try {
                target.parentFile?.mkdirs()
                val src = dataSourceFactory(context).createDataSource()
                var written = 0L
                try {
                    val length = src.open(DataSpec(Uri.parse(url)))
                    val total = if (length == C.LENGTH_UNSET.toLong()) {
                        ContentMetadata.getContentLength(get(context).getContentMetadata(url))
                    } else length
                    tmp.outputStream().buffered(256 * 1024).use { out ->
                        val buf = ByteArray(128 * 1024)
                        while (true) {
                            val n = src.read(buf, 0, buf.size)
                            if (n == C.RESULT_END_OF_INPUT) break
                            out.write(buf, 0, n)
                            written += n
                            if (total > 0) exportProgress[url] = (written.toDouble() / total).coerceIn(0.0, 0.99)
                        }
                    }
                } finally {
                    runCatching { src.close() }
                }
                if (target.exists()) target.delete()
                if (!tmp.renameTo(target)) throw IllegalStateException("rename failed")
                if (!playing) {
                    evictor.pinned.remove(url)
                    runCatching { get(context).removeResource(url) }
                }
                main.post { done(written, null) }
            } catch (e: Exception) {
                tmp.delete()
                if (!playing) evictor.pinned.remove(url)
                main.post { done(null, e.message ?: "download_error") }
            } finally {
                exportProgress.remove(url)
            }
        }.start()
    }
}

/** Least-recently-used eviction that never touches pinned keys (they may push the cache past [maxBytes]). */
@OptIn(UnstableApi::class)
private class PinningEvictor(private val maxBytes: Long) : CacheEvictor {
    val pinned: MutableSet<String> = ConcurrentHashMap.newKeySet()
    private val spans = TreeSet<CacheSpan> { a, b ->
        val t = a.lastTouchTimestamp.compareTo(b.lastTouchTimestamp)
        if (t != 0) t else a.compareTo(b)
    }
    private var size = 0L

    override fun requiresCacheSpanTouches() = true
    override fun onCacheInitialized() {}

    override fun onStartFile(cache: Cache, key: String, position: Long, length: Long) {
        if (length != C.LENGTH_UNSET.toLong()) evict(cache, length)
    }

    override fun onSpanAdded(cache: Cache, span: CacheSpan) {
        spans.add(span)
        size += span.length
        evict(cache, 0)
    }

    override fun onSpanRemoved(cache: Cache, span: CacheSpan) {
        spans.remove(span)
        size -= span.length
    }

    override fun onSpanTouched(cache: Cache, oldSpan: CacheSpan, newSpan: CacheSpan) {
        onSpanRemoved(cache, oldSpan)
        onSpanAdded(cache, newSpan)
    }

    /** SimpleCache calls the evictor under its own lock; take the same lock from outside. */
    fun trim(cache: Cache) = synchronized(cache) { evict(cache, 0) }

    private fun evict(cache: Cache, required: Long) {
        while (size + required > maxBytes) {
            val victim = spans.firstOrNull { it.key !in pinned } ?: return
            try {
                cache.removeSpan(victim)
            } catch (_: Exception) {
                spans.remove(victim)
                size -= victim.length
            }
        }
    }
}
