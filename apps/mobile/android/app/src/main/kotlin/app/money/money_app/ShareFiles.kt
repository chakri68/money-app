package app.money.money_app

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File

/**
 * Hands the picture "Split on WhatsApp" sends (F6, `Share.whatsAppImage`)
 * to the app the user picks: read-only, one file in the cache's `share/`
 * folder, only to an app the share intent grants it to (not exported;
 * `grantUriPermissions`). No library: androidx's FileProvider is not in the
 * core flavor. Nothing else is served, and the file is replaced each time.
 */
class ShareFiles : ContentProvider() {
    companion object {
        /** The one file name served. */
        const val NAME = "split.png"

        fun dir(context: Context): File = File(context.cacheDir, "share")

        fun uri(context: Context): Uri = Uri.parse("content://${context.packageName}.share/$NAME")
    }

    override fun onCreate(): Boolean = true

    private fun file(uri: Uri): File? {
        val context = context ?: return null
        if (uri.pathSegments != listOf(NAME)) return null
        return File(dir(context), NAME).takeIf { it.isFile }
    }

    override fun getType(uri: Uri): String? = if (uri.pathSegments == listOf(NAME)) "image/png" else null

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor? {
        if (mode != "r") throw SecurityException("read only")
        val f = file(uri) ?: throw java.io.FileNotFoundException()
        return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    /** The name and size (WhatsApp asks before reading). */
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? {
        val f = file(uri) ?: return null
        val cols = projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        val row = cols.map {
            when (it) {
                OpenableColumns.DISPLAY_NAME -> NAME
                OpenableColumns.SIZE -> f.length()
                else -> null
            }
        }
        return MatrixCursor(cols, 1).apply { addRow(row) }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
}
