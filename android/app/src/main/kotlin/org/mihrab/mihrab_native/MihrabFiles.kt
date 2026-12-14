package org.mihrab.mihrab_native

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Files the user exports (calendar PDF, image, CSV): saved straight into Downloads/Mihrab with no picker, then
 * opened or shared from the app. A share writes a copy in `cacheDir/shared` served by [MihrabShareProvider].
 */
object MihrabFiles {
    fun mimeOf(name: String): String = when (name.substringAfterLast('.', "").lowercase()) {
        "pdf" -> "application/pdf"
        "png" -> "image/png"
        "csv" -> "text/csv"
        "json" -> "application/json"
        "txt" -> "text/plain"
        else -> "application/octet-stream"
    }

    /** Saves into Downloads/Mihrab; returns the file's uri, or null. */
    fun saveDownload(ctx: Context, name: String, bytes: ByteArray): String? = runCatching {
        val mime = mimeOf(name)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Mihrab")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = ctx.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return@runCatching null
            ctx.contentResolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return@runCatching null
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            ctx.contentResolver.update(uri, values, null, null)
            uri.toString()
        } else {
            // Before Android 10 the public folder needs a permission: keep the file in the app's own copy and open it
            // through the share provider.
            shared(ctx, name, bytes).toString()
        }
    }.getOrNull()

    private fun shared(ctx: Context, name: String, bytes: ByteArray): Uri {
        val dir = File(ctx.cacheDir, "shared").apply { mkdirs() }
        File(dir, name).writeBytes(bytes)
        return Uri.parse("content://${ctx.packageName}.share/$name")
    }

    fun open(ctx: Context, uri: String, name: String): Boolean = runCatching {
        val view = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(Uri.parse(uri), mimeOf(name))
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        ctx.startActivity(Intent.createChooser(view, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    }.getOrDefault(false)

    fun share(ctx: Context, name: String, bytes: ByteArray): Boolean = runCatching {
        val uri = shared(ctx, name, bytes)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mimeOf(name)
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        ctx.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    }.getOrDefault(false)

    /** One A4 page per image, each image fitted on its page (the pages are drawn by the app). */
    fun pdfOf(pages: List<ByteArray>): ByteArray {
        val doc = PdfDocument()
        val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
        pages.forEachIndexed { i, png ->
            val bmp = BitmapFactory.decodeByteArray(png, 0, png.size)
            val page = doc.startPage(PdfDocument.PageInfo.Builder(595, 842, i + 1).create())
            val k = minOf(595f / bmp.width, 842f / bmp.height)
            val w = bmp.width * k
            val h = bmp.height * k
            page.canvas.drawBitmap(bmp, null, RectF((595 - w) / 2, (842 - h) / 2, (595 + w) / 2, (842 + h) / 2), paint)
            doc.finishPage(page)
            bmp.recycle()
        }
        val out = ByteArrayOutputStream()
        doc.writeTo(out)
        doc.close()
        return out.toByteArray()
    }
}
