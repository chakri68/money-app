package app.money.money_app.capture

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.ext.SdkExtensions
import android.provider.MediaStore
import android.system.Os
import android.system.OsConstants
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID

/**
 * Receipt photos and PDFs (T19) on the Android side: picking (the camera
 * into an app-private cache file, the system photo picker, the document
 * picker: no permission at all), preparing what is stored (a photo
 * downscaled to [ReceiptImage.MAX_SIDE], upright, re-encoded as JPEG with
 * no metadata, so no location; a PDF kept as it is, up to 20 MB), drawing
 * PDF pages for the in-app viewer ([PdfRenderer] over a memory file, never
 * a named file from API 30 on), and sharing on an explicit tap (a cache
 * file served by a FileProvider with a read grant for that share, kept
 * [SHARE_KEEP_MS] for the app it went to, then deleted). Dart encrypts and stores (blob store, F8); a
 * plaintext copy is never kept here: the camera's file and a shared file
 * live in the cache only until they are used, and [sweep] removes any left
 * at the next start. Nothing read or written here is logged.
 */
object Receipts {
    const val CAMERA_REQUEST = 4206
    const val PICK_REQUEST = 4207
    const val SHARE_REQUEST = 4208

    private const val IN_DIR = "receipts/in"
    private const val SHARE_DIR = "receipts/share"
    private const val VIEW_DIR = "receipts/view"
    private const val CAMERA = "camera:"
    private val CAMERA_NAME = Regex("^cam-[0-9a-f-]{36}\\.jpg$")

    /** The widest PDF page drawn. */
    const val MAX_PAGE_WIDTH = ReceiptImage.MAX_PAGE_WIDTH

    private var pendingPick: MethodChannel.Result? = null
    private var pendingCamera: File? = null

    /** How long a shared copy is kept for the app it went to (then deleted). */
    const val SHARE_KEEP_MS = ReceiptImage.SHARE_KEEP_MS

    /** A viewer or prepare temp file younger than this is in use: the start-up sweep leaves it. */
    private const val TEMP_IN_USE_MS = 60 * 1000L

    fun authority(context: Context) = context.packageName + ".receipts"

    /** The system photo picker is there (API 33+, or 30+ with its update). */
    private fun photoPicker(): Boolean = Build.VERSION.SDK_INT >= 33 ||
        (Build.VERSION.SDK_INT >= 30 && SdkExtensions.getExtensionVersion(Build.VERSION_CODES.R) >= 2)

    /**
     * UI only: picks one receipt from [source] (`camera`, `photos` or
     * `file`); answers {uri, mime} or null (cancelled). The uri is the
     * picker's content URI (its read access kept until the import ends) or
     * `camera:<name>` for a photo just taken.
     */
    fun pick(activity: Activity, source: String, result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("BUSY", "A picker is open", null)
            return
        }
        try {
            when (source) {
                "camera" -> {
                    val dir = File(activity.cacheDir, IN_DIR).apply { mkdirs() }
                    val file = File(dir, "cam-${UUID.randomUUID()}.jpg")
                    val uri = FileProvider.getUriForFile(activity, authority(activity), file)
                    val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                        putExtra(MediaStore.EXTRA_OUTPUT, uri)
                        clipData = ClipData.newRawUri("", uri)
                        addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    @Suppress("DEPRECATION")
                    activity.startActivityForResult(intent, CAMERA_REQUEST)
                    pendingCamera = file
                }
                "photos" -> {
                    val intent = if (photoPicker()) {
                        Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*")
                    } else {
                        Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("image/*")
                    }
                    @Suppress("DEPRECATION")
                    activity.startActivityForResult(intent, PICK_REQUEST)
                }
                "file" -> {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/pdf", "image/*"))
                    }
                    @Suppress("DEPRECATION")
                    activity.startActivityForResult(intent, PICK_REQUEST)
                }
                else -> {
                    result.error("BAD_ARGS", "source", null)
                    return
                }
            }
            pendingPick = result
        } catch (e: ActivityNotFoundException) {
            pendingCamera?.delete()
            pendingCamera = null
            result.error("NO_APP", if (source == "camera") "No camera app" else "No picker", null)
        }
    }

    /** True when [requestCode] was a picker's or the share sheet's (handled here). */
    fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        when (requestCode) {
            SHARE_REQUEST -> {
                // Back from the chooser: the target may still be about to read
                // the file (another task, a trampoline, a later upload), so
                // the file and its grant stay; [shareCleanUp] removes it later.
                return true
            }
            CAMERA_REQUEST -> {
                val r = pendingPick ?: return true
                pendingPick = null
                val file = pendingCamera
                pendingCamera = null
                if (resultCode != Activity.RESULT_OK || file == null || !file.isFile || file.length() == 0L) {
                    file?.delete()
                    r.success(null)
                } else {
                    r.success(mapOf("uri" to CAMERA + file.name, "mime" to "image/jpeg"))
                }
                return true
            }
            PICK_REQUEST -> {
                val r = pendingPick ?: return true
                pendingPick = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    r.success(null)
                    return true
                }
                // Kept readable for the import job, also after the app is gone
                // (refused by some providers: then only while the app runs).
                runCatching {
                    activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                val mime = activity.contentResolver.getType(uri) ?: ""
                r.success(mapOf("uri" to uri.toString(), "mime" to mime))
                return true
            }
        }
        return false
    }

    /** The activity went away with a picker open: the pick is cancelled. */
    fun onDestroy() {
        pendingPick?.success(null)
        pendingPick = null
        pendingCamera?.delete()
        pendingCamera = null
    }

    private fun cameraFile(context: Context, raw: String): File? {
        if (!raw.startsWith(CAMERA)) return null
        val name = raw.removePrefix(CAMERA)
        require(CAMERA_NAME.matches(name)) { "bad uri" }
        return File(File(context.cacheDir, IN_DIR), name)
    }

    private fun contentUri(raw: String): Uri {
        require(raw.startsWith("content://") && raw.length <= 2048) { "bad uri" }
        return Uri.parse(raw)
    }

    /** At most [max] bytes of [raw]'s content; more is "too large", none is "gone". */
    private fun readAll(context: Context, raw: String, max: Int): ByteArray {
        val input = cameraFile(context, raw)?.let { f -> if (f.isFile) f.inputStream() else null }
            ?: if (raw.startsWith(CAMERA)) {
                null
            } else {
                try {
                    context.contentResolver.openInputStream(contentUri(raw))
                } catch (e: SecurityException) {
                    null
                } catch (e: java.io.FileNotFoundException) {
                    null
                }
            }
        requireNotNull(input) { "gone" }
        input.use { s ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(64 * 1024)
            var total = 0
            while (true) {
                val n = s.read(buf)
                if (n < 0) break
                total += n
                require(total <= max) { "too large" }
                out.write(buf, 0, n)
            }
            require(total > 0) { "gone" }
            return out.toByteArray()
        }
    }

    /**
     * Jobs: what is stored for the picked [raw] uri: {bytes, mime, pages?}.
     * A PDF (by type or by its first bytes) as it is, with its page count;
     * anything else decoded as an image, downscaled, upright, re-encoded as
     * JPEG without metadata. Refusals are [IllegalArgumentException]s with
     * the message `gone`, `too large` or `unsupported`.
     */
    fun prepare(context: Context, raw: String, mime: String?): Map<String, Any> {
        val pdf = mime == "application/pdf"
        val bytes = readAll(context, raw, if (pdf) ReceiptImage.MAX_PDF_BYTES else ReceiptImage.MAX_IMAGE_BYTES)
        if (pdf || ReceiptImage.isPdf(bytes)) {
            require(bytes.size <= ReceiptImage.MAX_PDF_BYTES) { "too large" }
            require(ReceiptImage.isPdf(bytes)) { "unsupported" }
            val pages = try {
                // The viewer's lock: PDFium one call at a time across engines
                // (older Android has no lock of its own).
                synchronized(this) { openPdf(context, bytes).use { it.pageCount } }
            } catch (e: Exception) {
                // Password-protected or damaged: not one the viewer can show.
                throw IllegalArgumentException("unsupported")
            }
            require(pages > 0) { "unsupported" }
            return mapOf("bytes" to bytes, "mime" to "application/pdf", "pages" to pages)
        }
        return mapOf("bytes" to toJpeg(bytes), "mime" to "image/jpeg")
    }

    /** [input] as a stored photo: at most [ReceiptImage.MAX_SIDE] on its long side, upright, JPEG, no metadata. */
    fun toJpeg(input: ByteArray): ByteArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(input, 0, input.size, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0) { "unsupported" }
        val options = BitmapFactory.Options().apply {
            inSampleSize = ReceiptImage.sampleSize(bounds.outWidth, bounds.outHeight)
        }
        val decoded = BitmapFactory.decodeByteArray(input, 0, input.size, options)
            ?: throw IllegalArgumentException("unsupported")
        val (w, h) = ReceiptImage.fit(decoded.width, decoded.height)
        val (degrees, mirror) = ReceiptImage.orientation(ReceiptImage.exifOrientation(input))
        val matrix = Matrix().apply {
            setScale(w.toFloat() / decoded.width, h.toFloat() / decoded.height)
            if (degrees != 0) postRotate(degrees.toFloat())
            if (mirror) postScale(-1f, 1f)
        }
        val shaped = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
        // JPEG has no transparency: a transparent picture goes on white.
        val flat = Bitmap.createBitmap(shaped.width, shaped.height, Bitmap.Config.ARGB_8888)
        Canvas(flat).apply {
            drawColor(Color.WHITE)
            drawBitmap(shaped, 0f, 0f, null)
        }
        val out = ByteArrayOutputStream()
        flat.compress(Bitmap.CompressFormat.JPEG, ReceiptImage.QUALITY, out)
        if (shaped !== decoded) shaped.recycle()
        decoded.recycle()
        flat.recycle()
        return ReceiptImage.stripMetadata(out.toByteArray())
    }

    /** The import is done (or given up): the camera's file goes, the picker's read access is let go. */
    fun release(context: Context, raw: String) {
        cameraFile(context, raw)?.let {
            it.delete()
            return
        }
        runCatching {
            context.contentResolver.releasePersistableUriPermission(contentUri(raw), Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    /**
     * At start: cache files no import waits for ([keep]: their uris), shared
     * copies older than [SHARE_KEEP_MS], and viewer temp files no longer in use (one a running
     * import's PDF check made a moment ago is left) go.
     */
    fun sweep(context: Context, keep: List<String>) {
        val kept = keep.filter { it.startsWith(CAMERA) }.map { it.removePrefix(CAMERA) }.toSet()
        File(context.cacheDir, IN_DIR).listFiles()?.forEach { if (it.name !in kept) it.delete() }
        // A shared copy is kept as long as at start as anywhere else: an
        // app it went to a moment ago may still be reading it.
        shareCleanUp(context)
        val now = System.currentTimeMillis()
        File(context.cacheDir, VIEW_DIR).listFiles()?.forEach {
            if (now - it.lastModified() > TEMP_IN_USE_MS) it.delete()
        }
    }

    /** Shared copies older than [SHARE_KEEP_MS] are deleted (the timer, the next share, the start). */
    fun shareCleanUp(context: Context) {
        val now = System.currentTimeMillis()
        File(context.cacheDir, SHARE_DIR).listFiles()?.forEach {
            if (ReceiptImage.shareExpired(it.lastModified(), now)) it.delete()
        }
    }

    // --- The in-app PDF viewer ---------------------------------------------

    /** The PDFs open in viewers, by handle (one renderer per document). */
    private val viewers = LinkedHashMap<Int, PdfRenderer>()
    private var nextViewer = 1

    /** At most this many PDFs open at once; opening one more closes the oldest. */
    private const val MAX_OPEN = 4

    /**
     * A [PdfRenderer] over [bytes] held in memory: a memory file from API 30
     * on; before, a private cache file deleted as soon as it is open (the
     * open descriptor keeps it readable; no name is left on disk).
     */
    private fun openPdf(context: Context, bytes: ByteArray): PdfRenderer {
        val pfd = if (Build.VERSION.SDK_INT >= 30) {
            val fd = Os.memfd_create("receipt", 0)
            try {
                var off = 0
                while (off < bytes.size) off += Os.write(fd, bytes, off, bytes.size - off)
                Os.lseek(fd, 0, OsConstants.SEEK_SET)
                ParcelFileDescriptor.dup(fd)
            } finally {
                Os.close(fd)
            }
        } else {
            val dir = File(context.cacheDir, VIEW_DIR).apply { mkdirs() }
            val f = File.createTempFile("view", ".pdf", dir)
            try {
                f.writeBytes(bytes)
                ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY)
            } finally {
                f.delete()
            }
        }
        return try {
            PdfRenderer(pfd)
        } catch (e: Exception) {
            pfd.close()
            throw e
        }
    }

    /** Opens [bytes] for a viewer: {id, pages}; [viewerPage] and [viewerClose] take the id. */
    @Synchronized
    fun viewerOpen(context: Context, bytes: ByteArray): Map<String, Int> {
        require(ReceiptImage.isPdf(bytes) && bytes.size <= ReceiptImage.MAX_PDF_BYTES) { "unsupported" }
        val r = try {
            openPdf(context, bytes)
        } catch (e: Exception) {
            throw IllegalArgumentException("unsupported")
        }
        while (viewers.size >= MAX_OPEN) {
            val oldest = viewers.keys.first()
            viewers.remove(oldest)?.let { runCatching { it.close() } }
        }
        val id = nextViewer++
        viewers[id] = r
        return mapOf("id" to id, "pages" to r.pageCount)
    }

    /** Page [index] of PDF [id] drawn on white, as PNG, at most [MAX_PAGE_WIDTH] by [MAX_PAGE_HEIGHT]. */
    @Synchronized
    fun viewerPage(id: Int, index: Int, width: Int): ByteArray {
        val r = viewers[id] ?: throw IllegalStateException("no such pdf open")
        require(index in 0 until r.pageCount) { "bad page" }
        r.openPage(index).use { page ->
            val (w, h) = ReceiptImage.pageSize(page.width, page.height, width)
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            bitmap.recycle()
            return out.toByteArray()
        }
    }

    /**
     * The first [maxPages] pages of the PDF [bytes] drawn on white about
     * [width] px wide, for reading it into items (F2). Under the same lock
     * as the viewer (one PDFium user at a time); the document is closed
     * before returning. The caller recycles the bitmaps.
     */
    @Synchronized
    fun renderPages(context: Context, bytes: ByteArray, maxPages: Int, width: Int): List<Bitmap> {
        require(ReceiptImage.isPdf(bytes) && bytes.size <= ReceiptImage.MAX_PDF_BYTES) { "unsupported" }
        val r = try {
            openPdf(context, bytes)
        } catch (e: Exception) {
            throw IllegalArgumentException("unsupported")
        }
        r.use { pdf ->
            return (0 until minOf(maxPages, pdf.pageCount)).map { index ->
                pdf.openPage(index).use { page ->
                    val (w, h) = ReceiptImage.pageSize(page.width, page.height, width)
                    Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).apply {
                        eraseColor(Color.WHITE)
                        page.render(this, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    }
                }
            }
        }
    }

    /** Closes PDF [id] (another viewer's stays open). */
    @Synchronized
    fun viewerClose(id: Int) {
        viewers.remove(id)?.let { runCatching { it.close() } }
    }

    // --- Share ---------------------------------------------------------------

    /**
     * UI only, on the owner's tap: [bytes] (already decrypted by Dart) to
     * another app through the share sheet, from a cache file served by the
     * FileProvider with a read grant for that one share. Not deleted when
     * the chooser returns (the target may read it later): deleted after
     * [SHARE_KEEP_MS], by the timer, the next share or a later start
     * ([sweep]), whichever comes first. Called on the receipts task queue.
     */
    fun share(activity: Activity, bytes: ByteArray, mime: String, result: MethodChannel.Result) {
        val ext = when (mime) {
            "application/pdf" -> "pdf"
            "image/jpeg" -> "jpg"
            else -> {
                result.error("BAD_ARGS", "mime", null)
                return
            }
        }
        val main = Handler(Looper.getMainLooper())
        try {
            // Called on the receipts task queue (off the main thread).
            shareCleanUp(activity)
            val dir = File(activity.cacheDir, SHARE_DIR).apply { mkdirs() }
            val file = File(dir, "receipt-${UUID.randomUUID()}.$ext")
            file.writeBytes(bytes)
            val uri = FileProvider.getUriForFile(activity, authority(activity), file)
            val app = activity.applicationContext
            main.post {
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = mime
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newRawUri("", uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                try {
                    @Suppress("DEPRECATION")
                    activity.startActivityForResult(Intent.createChooser(send, null), SHARE_REQUEST)
                    // Deleted once the app it went to has had time to read it
                    // (and at the next share, and at the next start).
                    main.postDelayed({ Thread { shareCleanUp(app) }.start() }, SHARE_KEEP_MS + 1000L)
                    result.success(true)
                } catch (e: ActivityNotFoundException) {
                    file.delete()
                    result.error("NO_APP", "Nothing to share with", null)
                }
            }
        } catch (e: Exception) {
            Log.w("MoneyReceipts", "share failed: ${e.javaClass.simpleName}")
            main.post { result.error("FAILED", e.javaClass.simpleName, null) }
        }
    }
}
