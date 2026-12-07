package app.money.money_app.capture

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.InputStream

/**
 * Bank, card and wallet statements (F4e) on the Android side: the document
 * picker (no permission; no persistable grant: the file is read once, at
 * once) and reading the picked file's bytes, at most [MAX_BYTES], into
 * memory for Dart (nothing is copied to the app's storage). The kind is
 * sniffed from the bytes in Dart, never trusted from the name or type.
 * Nothing picked or read here is logged: no uri, no name, no byte.
 */
object Statements {
    const val PICK_REQUEST = 4209

    /** The largest statement file read (plan §3.1). */
    const val MAX_BYTES = 20 * 1024 * 1024

    /** The only error messages Dart ever sees from here (F4e review M3). */
    val MESSAGES = setOf("bad uri", "gone", "too large", "uri")

    /**
     * What the picker offers: CSV and text, Excel (XLS, XLSX), HTML saved
     * as `.xls`, and `application/octet-stream` (some providers label XLS
     * so). PDF comes with F4i.
     */
    val MIME_TYPES = arrayOf(
        "text/csv",
        "text/comma-separated-values",
        "text/plain",
        "text/tab-separated-values",
        "text/html",
        "application/vnd.ms-excel",
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "application/octet-stream",
    )

    private var pendingPick: MethodChannel.Result? = null

    /** UI only: opens the document picker; answers {uri, name, size} or null (cancelled). */
    fun pick(activity: Activity, result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("BUSY", "A picker is open", null)
            return
        }
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, MIME_TYPES)
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, PICK_REQUEST)
            pendingPick = result
        } catch (e: ActivityNotFoundException) {
            result.error("NO_APP", "No picker", null)
        }
    }

    /** True when [requestCode] was the statement picker's (handled here). */
    fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_REQUEST) return false
        val r = pendingPick ?: return true
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            r.success(null)
            return true
        }
        // The name is for the screen only (never logged or stored); the
        // size, when the provider knows it, lets Dart refuse early.
        var name: String? = null
        var size: Long? = null
        runCatching {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)
                ?.use { c ->
                    if (c.moveToFirst()) {
                        name = c.getString(0)?.take(200)
                        if (!c.isNull(1)) size = c.getLong(1)
                    }
                }
        }
        r.success(mapOf("uri" to uri.toString(), "name" to name, "size" to size))
        return true
    }

    /** The activity went away with the picker open: the pick is cancelled. */
    fun onDestroy() {
        pendingPick?.success(null)
        pendingPick = null
    }

    private fun contentUri(raw: String): Uri {
        require(raw.startsWith("content://") && raw.length <= 2048) { "bad uri" }
        return Uri.parse(raw)
    }

    /**
     * The picked [raw] uri's bytes, at most [MAX_BYTES]: more is
     * `too large`, none or unreadable is `gone` ([IllegalArgumentException]s).
     * Read straight into memory; never copied to a file.
     */
    fun read(context: Context, raw: String, size: Long? = null): ByteArray {
        val input = try {
            context.contentResolver.openInputStream(contentUri(raw))
        } catch (e: SecurityException) {
            null
        } catch (e: java.io.FileNotFoundException) {
            null
        }
        requireNotNull(input) { "gone" }
        return input.use { readCapped(it, MAX_BYTES, size) }
    }

    /**
     * At most [max] bytes of [input]: more is `too large`, none is `gone`.
     * [expected] (the provider's size, when it knows it) sizes the buffer
     * once, so a large file is not copied as the buffer grows (F4e review M1).
     */
    fun readCapped(input: InputStream, max: Int, expected: Long? = null): ByteArray {
        if (expected != null) require(expected <= max) { "too large" }
        val out = ByteArrayOutputStream(
            if (expected != null && expected > 0) (expected + 1).toInt() else 64 * 1024,
        )
        val buf = ByteArray(64 * 1024)
        var total = 0
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            total += n
            require(total <= max) { "too large" }
            out.write(buf, 0, n)
        }
        require(total > 0) { "gone" }
        return out.toByteArray()
    }
}
