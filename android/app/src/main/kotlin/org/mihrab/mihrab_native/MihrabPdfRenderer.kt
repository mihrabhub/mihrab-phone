package org.mihrab.mihrab_native

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Lightweight zero-dependency PDF page renderer backed by Android's built-in PdfRenderer.
 * Keeps one open document at a time to stay memory-safe on mid-range devices.
 */
class MihrabPdfRenderer(private val context: Context) {
    private val lock = Any()
    private var openPath: String? = null
    private var pfd: ParcelFileDescriptor? = null
    private var renderer: PdfRenderer? = null

    /** One crop box for the whole document (fractions of the page: left, top, right, bottom), so every page
     *  is trimmed the same way and the zoom never jumps between pages. Null = no useful margin to trim. */
    private var docCrop: FloatArray? = null
    private val downloadLocks = HashMap<String, Any>()

    private fun cacheTarget(url: String, cacheKey: String?): File {
        val dir = File(context.cacheDir, "books_pdf").apply { mkdirs() }
        val safeName = (cacheKey?.ifBlank { null } ?: url.hashCode().toString())
            .replace(Regex("[^a-zA-Z0-9._-]"), "_") + ".pdf"
        return File(dir, safeName)
    }

    /** Makes sure a remote PDF is in the cache. One download per file: a second caller waits for it. */
    private fun ensureDownloaded(url: String, cacheKey: String?): File {
        val target = cacheTarget(url, cacheKey)
        val fileLock = synchronized(downloadLocks) { downloadLocks.getOrPut(target.absolutePath) { Any() } }
        synchronized(fileLock) {
            if (!target.exists() || target.length() == 0L) downloadToFile(url, target)
        }
        return target
    }

    /** Starts downloading a book while its detail sheet is open, so "Read" opens without waiting. */
    fun prefetch(url: String, cacheKey: String?) {
        if (!(url.startsWith("http://") || url.startsWith("https://"))) return
        ensureDownloaded(url, cacheKey)
    }

    fun open(pathOrUrl: String, cacheKey: String?): Map<String, Any> {
        // Download outside the render lock so another book can still render meanwhile.
        val localFile = if (pathOrUrl.startsWith("http://") || pathOrUrl.startsWith("https://")) {
            ensureDownloaded(pathOrUrl, cacheKey)
        } else {
            File(pathOrUrl)
        }
        return openLocal(localFile)
    }

    private fun openLocal(localFile: File): Map<String, Any> = synchronized(lock) {

        if (!localFile.exists() || localFile.length() == 0L) {
            throw IllegalStateException("PDF file not found: ${localFile.absolutePath}")
        }

        val abs = localFile.absolutePath
        if (openPath != abs || renderer == null) {
            closeLocked()
            val fd = ParcelFileDescriptor.open(localFile, ParcelFileDescriptor.MODE_READ_ONLY)
            val r = PdfRenderer(fd)
            pfd = fd
            renderer = r
            openPath = abs
            docCrop = measureDocumentCrop(r)
        }

        mapOf(
            "path" to abs,
            "pageCount" to (renderer?.pageCount ?: 0),
            "bytes" to localFile.length(),
        )
    }

    fun renderPage(path: String, pageIndex: Int, widthPx: Int): ByteArray? = synchronized(lock) {
        if (openPath != path || renderer == null) {
            openLocal(File(path))
        }
        val r = renderer ?: return null
        if (pageIndex < 0 || pageIndex >= r.pageCount) return null

        val page = r.openPage(pageIndex)
        return try {
            // Render slightly oversampled so auto-cropped text remains razor sharp
            val targetW = (widthPx * 1.25f).toInt().coerceIn(480, 1800)
            val scale = targetW.toFloat() / page.width.coerceAtLeast(1).toFloat()
            val targetH = (page.height * scale).toInt().coerceIn(480, 3200)
            val bitmap = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            var cropped: Bitmap? = null
            try {
                val canvas = Canvas(bitmap)
                canvas.drawColor(Color.WHITE)
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                cropped = docCrop?.let { c ->
                    val l = (c[0] * targetW).toInt().coerceIn(0, targetW - 1)
                    val t = (c[1] * targetH).toInt().coerceIn(0, targetH - 1)
                    val rr = (c[2] * targetW).toInt().coerceIn(l + 1, targetW)
                    val b = (c[3] * targetH).toInt().coerceIn(t + 1, targetH)
                    Bitmap.createBitmap(bitmap, l, t, rr - l, b - t)
                }
                val finalBmp = cropped ?: bitmap
                val out = ByteArrayOutputStream()
                finalBmp.compress(Bitmap.CompressFormat.PNG, 92, out)
                out.toByteArray()
            } finally {
                if (cropped != null && cropped !== bitmap) cropped.recycle()
                bitmap.recycle()
            }
        } finally {
            page.close()
        }
    }

    /**
     * Renders up to 10 pages spread through the book at low resolution and takes the union of their ink
     * bounds: the printed text block of the book. Pages that are blank, nearly blank (covers, titles) or
     * full-bleed (background art) are left out of the measurement. Adds a small breathing margin.
     */
    private fun measureDocumentCrop(r: PdfRenderer): FloatArray? {
        val n = r.pageCount
        if (n == 0) return null
        var l = 1f; var t = 1f; var rt = 0f; var b = 0f
        var used = 0
        val picks = (0 until minOf(n, 6)).map { (it * (n - 1).toFloat() / maxOf(1, minOf(n, 6) - 1)).toInt() }.distinct()
        for (i in picks) {
            val page = r.openPage(i)
            try {
                val w = 300
                val h = (page.height * (w.toFloat() / page.width.coerceAtLeast(1))).toInt().coerceIn(200, 900)
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                Canvas(bmp).drawColor(Color.WHITE)
                page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                val box = inkBounds(bmp)
                bmp.recycle()
                if (box != null) {
                    val bw = box[2] - box[0]; val bh = box[3] - box[1]
                    val fullBleed = bw > 0.97f && bh > 0.97f
                    val sparse = bw < 0.3f || bh < 0.2f
                    if (!fullBleed && !sparse) {
                        l = minOf(l, box[0]); t = minOf(t, box[1]); rt = maxOf(rt, box[2]); b = maxOf(b, box[3])
                        used++
                    }
                }
            } finally {
                page.close()
            }
        }
        if (used == 0 || rt <= l || b <= t) return null
        val padX = 0.03f; val padY = 0.025f
        val crop = floatArrayOf((l - padX).coerceAtLeast(0f), (t - padY).coerceAtLeast(0f), (rt + padX).coerceAtMost(1f), (b + padY).coerceAtMost(1f))
        // Only worth it when it trims a real margin.
        return if ((crop[2] - crop[0]) * (crop[3] - crop[1]) > 0.9f) null else crop
    }

    /** Ink bounds of a rendered page as fractions (left, top, right, bottom); light frames are ignored. */
    private fun inkBounds(bmp: Bitmap): FloatArray? {
        val w = bmp.width; val h = bmp.height
        val px = IntArray(w * h)
        bmp.getPixels(px, 0, w, 0, 0, w, h)
        var minX = w; var maxX = -1; var minY = h; var maxY = -1
        for (y in 0 until h) {
            val row = y * w
            for (x in 0 until w) {
                val p = px[row + x]
                if (((p shr 16) and 0xFF) < 185 || ((p shr 8) and 0xFF) < 185 || (p and 0xFF) < 185) {
                    if (x < minX) minX = x; if (x > maxX) maxX = x
                    if (y < minY) minY = y; if (y > maxY) maxY = y
                }
            }
        }
        if (maxX < minX || maxY < minY) return null
        return floatArrayOf(minX / w.toFloat(), minY / h.toFloat(), (maxX + 1) / w.toFloat(), (maxY + 1) / h.toFloat())
    }

    /**
     * Scans rendered PDF page for non-white ink bounds and trims excessive print margins,
     * preserving a comfortable ~4% breathing margin so text fills the mobile screen clearly.
     */
    private fun autoCropWhiteMargins(bmp: Bitmap): Bitmap? {
        val w = bmp.width
        val h = bmp.height
        val pixels = IntArray(w * h)
        bmp.getPixels(pixels, 0, w, 0, 0, w, h)

        var minX = w
        var maxX = -1
        var minY = h
        var maxY = -1
        val step = 3

        var y = 0
        while (y < h) {
            val rowOff = y * w
            var x = 0
            while (x < w) {
                val px = pixels[rowOff + x]
                val r = (px shr 16) and 0xFF
                val g = (px shr 8) and 0xFF
                val b = px and 0xFF
                // Require darker text ink (< 185) so light-grey decorative page frames are ignored
                if (r < 185 || g < 185 || b < 185) {
                    if (x < minX) minX = x
                    if (x > maxX) maxX = x
                    if (y < minY) minY = y
                    if (y > maxY) maxY = y
                }
                x += step
            }
            y += step
        }

        if (maxX <= minX || maxY <= minY) return null
        val inkW = maxX - minX
        val inkH = maxY - minY
        // Skip cropping sparse title/cover pages so centered covers stay balanced
        if (inkW < w * 0.25f || inkH < h * 0.15f) return null

        val padX = (w * 0.045f).toInt().coerceAtLeast(16)
        val padY = (h * 0.035f).toInt().coerceAtLeast(16)
        val left = (minX - padX).coerceAtLeast(0)
        val top = (minY - padY).coerceAtLeast(0)
        val right = (maxX + padX).coerceAtMost(w)
        val bottom = (maxY + padY).coerceAtMost(h)
        val cropW = (right - left).coerceAtLeast(1)
        val cropH = (bottom - top).coerceAtLeast(1)

        // Only crop if we actually trim meaningful margin (>= 8%)
        if (cropW > w * 0.94f && cropH > h * 0.94f) return null
        return Bitmap.createBitmap(bmp, left, top, cropW, cropH)
    }

    fun close() = synchronized(lock) { closeLocked() }

    /** The document crop (fractions) applied to rendered pages of [path], or null. */
    fun cropFor(path: String): FloatArray? = synchronized(lock) { if (openPath == path) docCrop?.copyOf() else null }

    /** Renders a region (fractions of the full page) of a page at roughly [targetWidth] px wide, for OCR. */
    fun renderRegion(path: String, pageIndex: Int, l: Float, t: Float, r: Float, b: Float, targetWidth: Int): Bitmap? =
        synchronized(lock) {
            if (openPath != path || renderer == null) openLocal(File(path))
            val rr = renderer ?: return null
            if (pageIndex < 0 || pageIndex >= rr.pageCount) return null
            val page = rr.openPage(pageIndex)
            try {
                val regionWpt = (r - l) * page.width
                val regionHpt = (b - t) * page.height
                if (regionWpt <= 1f || regionHpt <= 1f) return null
                val scale = (targetWidth / regionWpt).coerceIn(1f, 8f)
                val w = (regionWpt * scale).toInt().coerceIn(32, 4000)
                val h = (regionHpt * scale).toInt().coerceIn(32, 6000)
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                Canvas(bmp).drawColor(Color.WHITE)
                val m = android.graphics.Matrix()
                m.postScale(scale, scale)
                m.postTranslate(-l * page.width * scale, -t * page.height * scale)
                page.render(bmp, null, m, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                bmp
            } finally {
                page.close()
            }
        }

    private fun closeLocked() {
        runCatching { renderer?.close() }
        runCatching { pfd?.close() }
        renderer = null
        pfd = null
        openPath = null
    }

    /** The running download: bytes received and the file's size (0 when the server did not say). */
    @Volatile var progressDone = 0L
    @Volatile var progressTotal = 0L

    private fun downloadToFile(urlStr: String, target: File) {
        val tmp = File(target.parentFile, "${target.name}.part")
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15000
            readTimeout = 30000
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "Mihrab/1.0")
        }
        try {
            val code = conn.responseCode
            if (code !in 200..299) {
                throw IllegalStateException("HTTP $code while fetching PDF")
            }
            progressTotal = conn.contentLengthLong.coerceAtLeast(0)
            progressDone = 0
            conn.inputStream.use { input ->
                tmp.outputStream().use { output ->
                    val buf = ByteArray(32 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        output.write(buf, 0, n)
                        progressDone += n
                    }
                }
            }
            if (target.exists()) target.delete()
            if (!tmp.renameTo(target)) {
                tmp.copyTo(target, overwrite = true)
                tmp.delete()
            }
        } catch (e: Exception) {
            runCatching { tmp.delete() }
            throw e
        } finally {
            conn.disconnect()
        }
    }
}
