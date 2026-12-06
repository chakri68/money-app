package app.money.money_app.capture

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.MlKit
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.io.ByteArrayOutputStream
import java.util.concurrent.Callable
import java.util.concurrent.TimeUnit

/**
 * Reading a stored receipt into items (F2), for the model lane's `receipt`
 * job. The receipt's bytes come decrypted from Dart (on the receipts
 * channel's background task queue) and are only held in memory here:
 * a photo is decoded, a PDF's first pages drawn on white. Then either the
 * local model looks at it (when the active model takes images: parts of at
 * most [ReceiptPrep.MODEL_SIDE] px, a long receipt cut into overlapping
 * parts, on the model's one thread), or ML Kit's on-device text recognition
 * reads its text, rows rebuilt from the lines' positions. Nothing read is
 * logged: error types only.
 */
object ReceiptReader {
    private const val TAG = "MoneyReceipts"

    /** {raw} from the model, or {text} from text recognition; {model}: a model is installed. */
    fun read(context: Context, bytes: ByteArray, mime: String, mode: String, system: String, message: String): Map<String, Any?> {
        require(mode == "auto" || mode == "text") { "mode" }
        require(system.length < 8_000 && message.length < 1_000) { "input too large" }
        val pages = pages(context, bytes, mime)
        try {
            val model = LlmEngine.activeName(context) != null
            if (mode == "auto" && model) {
                val images = modelImages(pages)
                val raw = try {
                    CaptureMethodHandler.llmIo.submit(Callable { LlmEngine.proposeImages(context, system, message, images) }).get()
                } catch (e: Exception) {
                    Log.w(TAG, "model look failed: ${e.javaClass.simpleName}")
                    null
                }
                if (raw != null) return mapOf("raw" to raw, "model" to true)
            }
            return mapOf("text" to recognise(context, pages), "model" to model)
        } finally {
            pages.forEach { it.recycle() }
        }
    }

    /** The receipt as bitmaps on white: a photo, or a PDF's first [ReceiptPrep.MAX_PAGES] pages. */
    private fun pages(context: Context, bytes: ByteArray, mime: String): List<Bitmap> {
        if (mime == "application/pdf" || ReceiptImage.isPdf(bytes)) {
            return Receipts.renderPages(context, bytes, ReceiptPrep.MAX_PAGES, ReceiptPrep.PDF_WIDTH)
        }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0) { "unsupported" }
        val options = BitmapFactory.Options().apply { inSampleSize = ReceiptImage.sampleSize(bounds.outWidth, bounds.outHeight) }
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: throw IllegalArgumentException("unsupported")
        return listOf(decoded)
    }

    /** What the model is shown: each page cut into parts ([ReceiptPrep.parts]), each at most [ReceiptPrep.MODEL_SIDE], JPEG. */
    private fun modelImages(pages: List<Bitmap>): List<ByteArray> {
        val out = ArrayList<ByteArray>()
        for (page in pages) {
            for ((top, bottom) in ReceiptPrep.parts(page.width, page.height, LlmEngine.MAX_IMAGES - out.size)) {
                val (w, h) = ReceiptImage.fit(page.width, bottom - top, ReceiptPrep.MODEL_SIDE)
                val part = Bitmap.createBitmap(page, 0, top, page.width, bottom - top)
                val scaled = Bitmap.createScaledBitmap(part, w, h, true)
                val flat = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                Canvas(flat).apply {
                    drawColor(Color.WHITE)
                    drawBitmap(scaled, 0f, 0f, null)
                }
                val bytes = ByteArrayOutputStream()
                flat.compress(Bitmap.CompressFormat.JPEG, ReceiptPrep.MODEL_QUALITY, bytes)
                out.add(bytes.toByteArray())
                if (scaled !== part) scaled.recycle()
                if (part !== page) part.recycle()
                flat.recycle()
                if (out.size >= LlmEngine.MAX_IMAGES) return out
            }
        }
        return out
    }

    /** ML Kit's text of every page (bundled Latin model, on this phone), rows top to bottom. */
    private fun recognise(context: Context, pages: List<Bitmap>): String {
        try {
            MlKit.initialize(context.applicationContext)
        } catch (e: IllegalStateException) {
            // Already started.
        }
        val client = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        try {
            return pages.joinToString("\n") { page ->
                val text = Tasks.await(client.process(InputImage.fromBitmap(page, 0)), 60, TimeUnit.SECONDS)
                val pieces = text.textBlocks.flatMap { b ->
                    b.lines.mapNotNull { l ->
                        val box = l.boundingBox ?: return@mapNotNull null
                        ReceiptPrep.Piece(l.text, box.left, box.top, box.bottom)
                    }
                }
                ReceiptPrep.rows(pieces).joinToString("\n")
            }
        } finally {
            client.close()
        }
    }
}

/** The pure parts of [ReceiptReader] (unit tested). */
object ReceiptPrep {
    /** The longest side of an image the model is shown. */
    const val MODEL_SIDE = 1024
    const val MODEL_QUALITY = 90

    /** A PDF's pages read, and how wide they are drawn. */
    const val MAX_PAGES = 3
    const val PDF_WIDTH = 1536

    /** A part of a tall receipt is at most this many times as tall as it is wide. */
    const val PART_RATIO = 1.5

    /** Parts overlap by this share of their height, so no line is cut in two without a whole copy. */
    const val OVERLAP = 0.1

    /**
     * A [width] x [height] page in vertical parts (top, bottom), each at most
     * [PART_RATIO] times its width tall (so the model's square input keeps
     * small print legible), overlapping by [OVERLAP], at most [max] parts
     * (then taller ones). A page that is not tall is one part.
     */
    fun parts(width: Int, height: Int, max: Int): List<Pair<Int, Int>> {
        require(width > 0 && height > 0) { "bad size" }
        if (max <= 0) return emptyList()
        val tallest = (width * PART_RATIO).toInt().coerceAtLeast(1)
        if (height <= tallest || max == 1) return listOf(0 to height)
        // n parts of h with overlap o*h cover h + (n-1)(1-o)h.
        var n = Math.ceil((height - tallest * OVERLAP) / (tallest * (1 - OVERLAP))).toInt().coerceAtLeast(2)
        n = n.coerceAtMost(max)
        val h = Math.ceil(height / (1 + (n - 1) * (1 - OVERLAP))).toInt()
        val step = ((1 - OVERLAP) * h).toInt().coerceAtLeast(1)
        return (0 until n).map { i ->
            val top = if (i == n - 1) height - h else i * step
            top.coerceAtLeast(0) to (top + h).coerceAtMost(height)
        }
    }

    /** A recognised line and where it sits. */
    data class Piece(val text: String, val left: Int, val top: Int, val bottom: Int)

    /**
     * Lines into rows: a line whose vertical middle falls within a row's
     * band joins it (a receipt's name and its amount, read as two lines);
     * rows top to bottom, each left to right, joined with two spaces.
     */
    fun rows(pieces: List<Piece>): List<String> {
        val rows = ArrayList<MutableList<Piece>>()
        for (p in pieces.filter { it.text.isNotBlank() }.sortedBy { it.top + it.bottom }) {
            val middle = (p.top + p.bottom) / 2
            val row = rows.lastOrNull { r -> r.any { middle in it.top..it.bottom } }
            if (row != null) row.add(p) else rows.add(mutableListOf(p))
        }
        return rows
            .sortedBy { r -> r.minOf { it.top } }
            .map { r -> r.sortedBy { it.left }.joinToString("  ") { it.text.trim() } }
    }
}
