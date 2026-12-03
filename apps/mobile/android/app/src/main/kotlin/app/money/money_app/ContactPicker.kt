package app.money.money_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract.CommonDataKinds.Phone
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * People from contacts (F7, T11b), both flavors: opens the system contact
 * picker on phone numbers (`ACTION_PICK`). No READ_CONTACTS permission: the
 * user picks one number, and the app may read only that one row through the
 * returned URI (a temporary grant). Only its display name and number are
 * read and handed to Dart as raw strings (Dart normalises the number); no
 * contact list is read, nothing is stored or logged here.
 */
object ContactPicker {
    const val CHANNEL = "money/people"
    const val REQUEST = 4711

    /** The pick waiting for the picker to answer (one at a time). */
    private var pending: MethodChannel.Result? = null

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickContact" -> pick(activity, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun pick(activity: Activity, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("BUSY", "A contact is being picked", null)
            return
        }
        val intent = Intent(Intent.ACTION_PICK, Phone.CONTENT_URI)
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST)
            pending = result
        } catch (e: ActivityNotFoundException) {
            result.error("NO_PICKER", "No contacts app", null)
        }
    }

    /** True when [requestCode] was this picker's (handled here). */
    fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val r = pending ?: return true
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            r.success(null)
            return true
        }
        val resolver = activity.applicationContext.contentResolver
        val main = Handler(Looper.getMainLooper())
        Thread {
            val picked = runCatching {
                resolver.query(uri, arrayOf(Phone.DISPLAY_NAME, Phone.NUMBER), null, null, null)?.use { c ->
                    if (!c.moveToFirst()) return@use null
                    val number = c.getString(1)?.takeIf { it.isNotBlank() } ?: return@use null
                    mapOf("name" to (c.getString(0) ?: ""), "phone" to number)
                }
            }
            main.post {
                // A row that cannot be read (the grant refused, no number) is
                // a cancel: the user can type the name instead.
                r.success(picked.getOrNull())
            }
        }.start()
        return true
    }

    /** The activity went away with the picker open: the pick is cancelled. */
    fun onDestroy() {
        pending?.success(null)
        pending = null
    }
}
