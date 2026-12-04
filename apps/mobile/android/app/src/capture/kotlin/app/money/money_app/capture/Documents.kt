package app.money.money_app.capture

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Backup files through Android's own file picker (Storage Access Framework,
 * T16): the owner picks where a backup goes (`ACTION_CREATE_DOCUMENT`: Google
 * Drive, a USB stick, Downloads…) or which one to restore
 * (`ACTION_OPEN_DOCUMENT`). No Drive SDK, no sign-in, no network code: the
 * provider the owner picked moves the bytes. The chosen place is kept with a
 * persistable permission, so a backup job can write it again later without
 * a screen. Paths handed in must be inside the app's own storage; nothing
 * read or written here is logged.
 */
object Documents {
    const val CREATE_REQUEST = 4204
    const val OPEN_REQUEST = 4205
    const val MIME = "application/octet-stream"

    /** A backup bigger than this is not copied in (a ledger is a few MB). */
    const val MAX_BYTES = 512L * 1024 * 1024

    /** Where a picked backup is copied for reading (app cache, replaced each pick). */
    const val INCOMING = "restore/incoming.moneybackup"

    private val NAME = Regex("^[A-Za-z0-9 ._()-]{1,100}$")
    private var pendingCreate: MethodChannel.Result? = null
    private var pendingOpen: MethodChannel.Result? = null

    /** The suggested file name: plain characters only, ends in `.moneybackup`. */
    fun suggestedName(raw: String?): String {
        require(raw != null && NAME.matches(raw) && raw.endsWith(".moneybackup")) { "bad name" }
        return raw
    }

    /** A document URI the picker gave (content://), as Dart stored it. */
    fun documentUri(raw: String?): String {
        require(raw != null && raw.startsWith("content://") && raw.length <= 2048) { "bad uri" }
        return raw
    }

    /** [path] as a file inside one of [roots] (the app's own storage), else refused. */
    fun appFile(path: String?, roots: List<File>): File {
        require(path != null && path.isNotEmpty()) { "no path" }
        val file = File(path).canonicalFile
        val inside = roots.any { root ->
            val r = root.canonicalFile
            file.path.startsWith(r.path + File.separator)
        }
        require(inside) { "not app storage" }
        return file
    }

    fun roots(context: Context): List<File> = listOfNotNull(context.filesDir, context.cacheDir, context.dataDir)

    /** UI only: the picker to create [name]; answers {uri, name} or null (cancelled). */
    fun create(activity: Activity, name: String, result: MethodChannel.Result) {
        if (pendingCreate != null || pendingOpen != null) {
            result.error("BUSY", "A file is being picked", null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = MIME
            putExtra(Intent.EXTRA_TITLE, name)
        }
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, CREATE_REQUEST)
            pendingCreate = result
        } catch (e: ActivityNotFoundException) {
            result.error("NO_PICKER", "No file picker", null)
        }
    }

    /**
     * UI only: the picker to open a backup; the picked file is copied into
     * the app's cache ([INCOMING]) and answered as {path, name, bytes}, or
     * null (cancelled).
     */
    fun open(activity: Activity, result: MethodChannel.Result) {
        if (pendingCreate != null || pendingOpen != null) {
            result.error("BUSY", "A file is being picked", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, OPEN_REQUEST)
            pendingOpen = result
        } catch (e: ActivityNotFoundException) {
            result.error("NO_PICKER", "No file picker", null)
        }
    }

    /** True when [requestCode] was one of these pickers' (handled here). */
    fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != CREATE_REQUEST && requestCode != OPEN_REQUEST) return false
        val r = (if (requestCode == CREATE_REQUEST) pendingCreate else pendingOpen) ?: return true
        if (requestCode == CREATE_REQUEST) pendingCreate = null else pendingOpen = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            r.success(null)
            return true
        }
        val context = activity.applicationContext
        val main = Handler(Looper.getMainLooper())
        Thread {
            try {
                val answer: Map<String, Any?> = if (requestCode == CREATE_REQUEST) {
                    // Kept across restarts, so the backup job can write it again.
                    context.contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                    )
                    mapOf("uri" to uri.toString(), "name" to (displayName(context, uri) ?: "Backup"))
                } else {
                    copyIn(context, uri)
                }
                main.post { r.success(answer) }
            } catch (e: Exception) {
                Log.w("MoneyBackup", "pick failed: ${e.javaClass.simpleName}")
                main.post { r.error("FAILED", e.javaClass.simpleName, null) }
            }
        }.start()
        return true
    }

    /** The activity went away with a picker open: the pick is cancelled. */
    fun onDestroy() {
        pendingCreate?.success(null)
        pendingCreate = null
        pendingOpen?.success(null)
        pendingOpen = null
    }

    /**
     * Modes tried in turn to replace a document's bytes: "wt" (truncate),
     * then "w" for a provider that refuses "wt" (the read-back then shows
     * whether it truncated).
     */
    val WRITE_MODES = listOf("wt", "w")

    /**
     * Copies the app file [path] over the document [uri], then reads the
     * document back: {bytes, sha256} of what the provider now holds (Dart
     * compares them with the file before trusting the backup).
     */
    fun write(context: Context, path: String, uri: String): Map<String, Any> {
        val file = appFile(path, roots(context))
        require(file.isFile) { "no file" }
        val target = Uri.parse(documentUri(uri))
        var refused: Exception? = null
        for (mode in WRITE_MODES) {
            val out = try {
                context.contentResolver.openOutputStream(target, mode)
            } catch (e: IllegalArgumentException) {
                refused = e
                null
            } catch (e: UnsupportedOperationException) {
                refused = e
                null
            } catch (e: java.io.FileNotFoundException) {
                refused = e
                null
            } ?: continue
            out.use { o -> file.inputStream().use { it.copyTo(o) } }
            return readBack(context, target)
        }
        throw refused ?: IllegalStateException("cannot write there")
    }

    /** {bytes, sha256 (hex)} of the document's content as the provider gives it now. */
    fun readBack(context: Context, uri: Uri): Map<String, Any> {
        val digest = java.security.MessageDigest.getInstance("SHA-256")
        var bytes = 0L
        (context.contentResolver.openInputStream(uri) ?: throw IllegalStateException("cannot read")).use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                bytes += n
                check(bytes <= MAX_BYTES) { "too large" }
                digest.update(buf, 0, n)
            }
        }
        return mapOf("bytes" to bytes, "sha256" to digest.digest().joinToString("") { "%02x".format(it) })
    }

    /**
     * Copies the document [uri]'s current content (the backup there now)
     * into the app file [path], so a write that fails can put it back. Its
     * size (0: an empty, new document).
     */
    fun fetch(context: Context, uri: String, path: String): Long {
        val dest = appFile(path, roots(context))
        dest.parentFile?.mkdirs()
        val tmp = File(dest.path + ".part")
        var bytes = 0L
        (context.contentResolver.openInputStream(Uri.parse(documentUri(uri))) ?: throw IllegalStateException("cannot read"))
            .use { input ->
                tmp.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        bytes += n
                        check(bytes <= MAX_BYTES) { "too large" }
                        out.write(buf, 0, n)
                    }
                }
            }
        check(tmp.renameTo(dest)) { "could not keep the copy" }
        return bytes
    }

    /** Drops the kept permission to write [uri] (the owner chose another place). */
    fun forget(context: Context, uri: String) {
        runCatching {
            context.contentResolver.releasePersistableUriPermission(
                Uri.parse(documentUri(uri)),
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        }
    }

    /** The document's name as the provider shows it, or null. */
    fun displayName(context: Context, uri: Uri): String? = runCatching {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        }
    }.getOrNull()

    private fun copyIn(context: Context, uri: Uri): Map<String, Any?> {
        val dest = File(context.cacheDir, INCOMING)
        dest.parentFile?.mkdirs()
        val tmp = File(dest.path + ".part")
        var bytes = 0L
        (context.contentResolver.openInputStream(uri) ?: throw IllegalStateException("cannot read")).use { input ->
            tmp.outputStream().use { out ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    bytes += n
                    check(bytes <= MAX_BYTES) { "too large" }
                    out.write(buf, 0, n)
                }
            }
        }
        check(tmp.renameTo(dest)) { "could not keep the file" }
        return mapOf("path" to dest.path, "name" to (displayName(context, uri) ?: "Backup"), "bytes" to bytes)
    }
}
