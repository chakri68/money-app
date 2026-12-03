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
                // Sharing a reminder (Share.kt) shares the channel.
                else -> if (!Share.handle(activity, call, result)) result.notImplemented()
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
                resolver.query(
                    uri,
                    arrayOf(Phone.DISPLAY_NAME, Phone.NUMBER, Phone.NORMALIZED_NUMBER),
                    null,
                    null,
                    null,
                )?.use { c ->
                    if (!c.moveToFirst()) return@use null
                    row(c.getString(0), c.getString(1), c.getString(2))
                }
            }.getOrNull()
            main.post {
                // A row that cannot be read (the grant refused, no number)
                // says so: the user can type the name instead.
                if (picked == null) r.error("NO_NUMBER", "No number to read", null) else r.success(picked)
            }
        }.start()
        return true
    }

    /**
     * What Dart gets of the picked row: the name, the number as written and
     * the contacts app's E.164 form (Dart's fallback when the written one
     * does not read as a number); null without any number.
     */
    fun row(name: String?, number: String?, normalized: String?): Map<String, String>? {
        val written = number?.takeIf { it.isNotBlank() }
        val e164 = normalized?.takeIf { it.isNotBlank() }
        if (written == null && e164 == null) return null
        return buildMap {
            put("name", name ?: "")
            put("phone", written ?: e164!!)
            if (e164 != null) put("normalized", e164)
        }
    }

    /** The activity went away with the picker open: the pick is cancelled. */
    fun onDestroy() {
        pending?.success(null)
        pending = null
    }
}
