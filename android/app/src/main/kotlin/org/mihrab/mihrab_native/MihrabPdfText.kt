package org.mihrab.mihrab_native

import android.content.Context
import com.googlecode.tesseract.android.TessBaseAPI
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.text.TextPosition
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.text.Normalizer

/**
 * Text of a region of a PDF page: first the PDF's own text layer (PDFBox), then on-device OCR
 * (Tesseract, Arabic) when the page is a scan. Region = fractions of the full page (left, top, right, bottom).
 */
class MihrabPdfText(private val context: Context, private val renderer: MihrabPdfRenderer) {
    private val lock = Any()
    private var docPath: String? = null
    private var doc: PDDocument? = null
    private var tess: TessBaseAPI? = null

    private fun document(path: String): PDDocument {
        if (docPath != path || doc == null) {
            runCatching { doc?.close() }
            PDFBoxResourceLoader.init(context)
            doc = PDDocument.load(File(path))
            docPath = path
        }
        return doc!!
    }

    /** Converts a region of the displayed (auto-cropped) page to fractions of the full page. */
    fun toFullPage(path: String, l: Float, t: Float, r: Float, b: Float): FloatArray {
        val c = renderer.cropFor(path) ?: return floatArrayOf(l, t, r, b)
        val w = c[2] - c[0]
        val h = c[3] - c[1]
        return floatArrayOf(c[0] + l * w, c[1] + t * h, c[0] + r * w, c[1] + b * h)
    }

    private class G(t: TextPosition) {
        var u: String = t.unicode ?: ""
        val l = t.xDirAdj.toDouble()
        val r = l + t.widthDirAdj
        val y = t.yDirAdj.toDouble()
        val h = t.heightDir.toDouble().coerceAtLeast(t.fontSizeInPt * 0.6)
        val fs = t.fontSizeInPt.toDouble().coerceAtLeast(4.0)
    }

    private fun isMark(u: String) = u.isNotEmpty() && u.all { it in 'ً'..'ٟ' || it == 'ٰ' }

    /**
     * Rebuilds RTL text from glyph positions. PDFBox's own bidi pass reverses multi-letter ligature glyphs
     * (لا → ال, الله → هللا, مح → حم) that Word-made PDFs use, so the glyphs are ordered by position instead,
     * keeping each glyph's text as the PDF maps it. Floating harakat are attached to the letter beneath them.
     */
    private fun buildLines(ps: List<TextPosition>): List<List<Word>> {
        val base = ArrayList<G>()
        val marks = ArrayList<G>()
        for (t in ps) {
            val g = G(t)
            if (g.u.isBlank()) continue
            if (isMark(g.u)) marks.add(g) else base.add(g)
        }
        base.sortBy { it.y }
        val lines = ArrayList<ArrayList<G>>()
        val ys = ArrayList<Double>()
        for (g in base) {
            val k = lines.size - 1
            if (k >= 0 && Math.abs(g.y - ys[k]) < g.fs * 0.55) lines[k].add(g) else {
                lines.add(arrayListOf(g)); ys.add(g.y)
            }
        }
        for (m in marks) {
            val cx = (m.l + m.r) / 2
            var best: G? = null
            var bd = 1e9
            for (k in lines.indices) {
                if (Math.abs(m.y - ys[k]) > m.fs * 1.2) continue
                for (g in lines[k]) {
                    var d = if (cx < g.l) g.l - cx else if (cx > g.r) cx - g.r else 0.0
                    d += Math.abs(m.y - g.y) * 0.05
                    if (d < bd) { bd = d; best = g }
                }
            }
            if (best != null && bd < m.fs * 0.6) best.u += m.u
        }
        val ltr = Regex("[0-9A-Za-z][0-9A-Za-z.,:/%-]*[0-9A-Za-z]|[0-9A-Za-z]")
        val result = ArrayList<List<Word>>()
        for (l in lines) {
            l.sortByDescending { it.r }
            val words = ArrayList<Word>()
            var cur: Word? = null
            var prevLeft: Double? = null
            for (g in l) {
                val pl = prevLeft
                val gap = pl != null && pl - g.r > g.fs * 0.07
                if (cur == null || gap) {
                    cur?.let { words.add(it) }
                    cur = Word(g.u, g.l, g.y - g.h, g.r, g.y)
                } else {
                    cur.t += g.u
                    cur.l = Math.min(cur.l, g.l); cur.r = Math.max(cur.r, g.r)
                    cur.top = Math.min(cur.top, g.y - g.h); cur.bottom = Math.max(cur.bottom, g.y)
                }
                prevLeft = if (pl == null) g.l else Math.min(pl, g.l)
            }
            cur?.let { words.add(it) }
            for (w in words) {
                w.t = Normalizer.normalize(ltr.replace(w.t) { it.value.reversed() }, Normalizer.Form.NFKC).trim()
            }
            words.removeAll { it.t.isEmpty() }
            if (words.isNotEmpty()) result.add(words)
        }
        return result
    }

    class Word(var t: String, var l: Double, var top: Double, var r: Double, var bottom: Double)

    private fun build(ps: List<TextPosition>): String =
        buildLines(ps).joinToString("\n") { line -> line.joinToString(" ") { it.t } }

    fun textLayer(path: String, pageIndex: Int, f: FloatArray): String = synchronized(lock) {
        val d = document(path)
        if (pageIndex < 0 || pageIndex >= d.numberOfPages) return ""
        val page = d.getPage(pageIndex)
        val box = page.cropBox
        val rot = page.rotation
        val pw = (if (rot == 90 || rot == 270) box.height else box.width).toDouble()
        val ph = (if (rot == 90 || rot == 270) box.width else box.height).toDouble()
        val l = f[0] * pw; val t = f[1] * ph; val r = f[2] * pw; val b = f[3] * ph
        val all = ArrayList<TextPosition>()
        val stripper = object : PDFTextStripper() {
            override fun processTextPosition(text: TextPosition) {
                val cx = text.xDirAdj + text.widthDirAdj / 2
                val cy = text.yDirAdj - text.heightDir / 2
                if (cx in l..r && cy in t..b) all.add(text)
            }
        }
        stripper.startPage = pageIndex + 1
        stripper.endPage = pageIndex + 1
        stripper.getText(d)
        clean(build(all))
    }

    /** True when the text looks like real Arabic words, not an empty or garbage layer. */
    fun meaningful(s: String): Boolean {
        val letters = s.count { it in 'ء'..'ي' }
        return letters >= 6 && letters >= s.count { !it.isWhitespace() } * 0.5
    }

    private fun clean(raw: String): String {
        // Presentation forms (ﻻ ﺍ …) → ordinary letters.
        val n = Normalizer.normalize(raw, Normalizer.Form.NFKC)
        return n.lines().map { it.trim() }.filter { it.isNotEmpty() }.joinToString("\n")
    }

    fun ocrReady(): Boolean = File(tessDir(), "tessdata/ara.traineddata").let { it.exists() && it.length() > 100_000 }

    private fun tessDir() = File(context.filesDir, "ocr")

    /** Downloads the Arabic OCR model once (~1.4 MB). */
    fun ensureModel() {
        if (ocrReady()) return
        val dir = File(tessDir(), "tessdata").apply { mkdirs() }
        val tmp = File(dir, "ara.part")
        var url = URL("https://github.com/tesseract-ocr/tessdata_fast/raw/main/ara.traineddata")
        var conn: HttpURLConnection
        var hops = 0
        while (true) {
            conn = url.openConnection() as HttpURLConnection
            conn.instanceFollowRedirects = false
            conn.connectTimeout = 15000
            conn.readTimeout = 30000
            val code = conn.responseCode
            if (code in 300..399 && hops < 5) {
                url = URL(url, conn.getHeaderField("Location"))
                conn.disconnect()
                hops++
                continue
            }
            if (code != 200) throw IllegalStateException("model http $code")
            break
        }
        conn.inputStream.use { inp -> tmp.outputStream().use { inp.copyTo(it) } }
        conn.disconnect()
        if (tmp.length() < 100_000) throw IllegalStateException("model too small")
        tmp.renameTo(File(dir, "ara.traineddata"))
    }

    fun ocr(path: String, pageIndex: Int, f: FloatArray): String = synchronized(lock) {
        ensureModel()
        val bmp = renderer.renderRegion(path, pageIndex, f[0], f[1], f[2], f[3], 1800) ?: return ""
        try {
            val api = tess ?: TessBaseAPI().also {
                if (!it.init(tessDir().absolutePath, "ara")) throw IllegalStateException("ocr init failed")
                tess = it
            }
            api.pageSegMode = TessBaseAPI.PageSegMode.PSM_SINGLE_BLOCK
            api.setImage(bmp)
            val text = api.utF8Text ?: ""
            api.clear()
            clean(text)
        } finally {
            bmp.recycle()
        }
    }

    /**
     * Every word of a page with its box as fractions of the DISPLAYED (auto-cropped) page, in reading order.
     * Text layer first; a scan (or [forceOcr]) goes through OCR. Returns {source, words:[[text,l,t,r,b,line],…]}.
     */
    fun pageWords(path: String, pageIndex: Int, forceOcr: Boolean): Map<String, Any> {
        val c = renderer.cropFor(path) ?: floatArrayOf(0f, 0f, 1f, 1f)
        val cw = (c[2] - c[0]).toDouble().coerceAtLeast(1e-6)
        val ch = (c[3] - c[1]).toDouble().coerceAtLeast(1e-6)
        fun fx(v: Double) = (v - c[0]) / cw
        fun fy(v: Double) = (v - c[1]) / ch
        if (!forceOcr) {
            val layer = runCatching {
                synchronized(lock) {
                    val d = document(path)
                    val page = d.getPage(pageIndex)
                    val box = page.cropBox
                    val rot = page.rotation
                    val pw = (if (rot == 90 || rot == 270) box.height else box.width).toDouble()
                    val ph = (if (rot == 90 || rot == 270) box.width else box.height).toDouble()
                    val all = ArrayList<TextPosition>()
                    val st = object : PDFTextStripper() {
                        override fun processTextPosition(text: TextPosition) { all.add(text) }
                    }
                    st.startPage = pageIndex + 1
                    st.endPage = pageIndex + 1
                    st.getText(d)
                    val lines = buildLines(all)
                    val out = ArrayList<List<Any>>()
                    lines.forEachIndexed { li, line ->
                        for (w in line) out.add(listOf(w.t, fx(w.l / pw), fy(w.top / ph), fx(w.r / pw), fy(w.bottom / ph), li))
                    }
                    out
                }
            }.getOrDefault(ArrayList())
            val text = layer.joinToString(" ") { it[0] as String }
            if (meaningful(text)) return mapOf("source" to "layer", "words" to layer)
        }
        return mapOf("source" to "ocr", "words" to ocrWords(path, pageIndex, c))
    }

    private fun ocrWords(path: String, pageIndex: Int, c: FloatArray): List<List<Any>> = synchronized(lock) {
        ensureModel()
        val bmp = renderer.renderRegion(path, pageIndex, c[0], c[1], c[2], c[3], 1700) ?: return emptyList()
        try {
            val api = tess ?: TessBaseAPI().also {
                if (!it.init(tessDir().absolutePath, "ara")) throw IllegalStateException("ocr init failed")
                tess = it
            }
            api.pageSegMode = TessBaseAPI.PageSegMode.PSM_AUTO
            api.setImage(bmp)
            api.getUTF8Text()
            val out = ArrayList<List<Any>>()
            val it = api.resultIterator
            var line = -1
            if (it != null) {
                it.begin()
                do {
                    if (it.isAtBeginningOf(TessBaseAPI.PageIteratorLevel.RIL_TEXTLINE)) line++
                    val t = it.getUTF8Text(TessBaseAPI.PageIteratorLevel.RIL_WORD)?.trim() ?: ""
                    val r = it.getBoundingRect(TessBaseAPI.PageIteratorLevel.RIL_WORD)
                    if (t.isNotEmpty() && r != null) {
                        out.add(listOf(
                            Normalizer.normalize(t, Normalizer.Form.NFKC),
                            r.left.toDouble() / bmp.width, r.top.toDouble() / bmp.height,
                            r.right.toDouble() / bmp.width, r.bottom.toDouble() / bmp.height,
                            line.coerceAtLeast(0),
                        ))
                    }
                } while (it.next(TessBaseAPI.PageIteratorLevel.RIL_WORD))
                it.delete()
            }
            api.clear()
            out
        } finally {
            bmp.recycle()
        }
    }

    /** Returns {text, source: "layer"|"ocr"}. */
    fun extract(path: String, pageIndex: Int, l: Float, t: Float, r: Float, b: Float, forceOcr: Boolean): Map<String, Any> {
        val f = toFullPage(path, l, t, r, b)
        if (!forceOcr) {
            val layer = runCatching { textLayer(path, pageIndex, f) }.getOrDefault("")
            if (meaningful(layer)) return mapOf("text" to layer, "source" to "layer")
        }
        return mapOf("text" to ocr(path, pageIndex, f), "source" to "ocr")
    }
}
