package app.money.money_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.URLEncoder

/**
 * Handing a split reminder to another app (T12), both flavors, on the
 * `money/people` channel: the system share sheet (`ACTION_SEND` text/plain),
 * or WhatsApp's chat with one number (`https://wa.me/<digits>?text=…` in
 * WhatsApp or WhatsApp Business), falling back to the share sheet when
 * neither is installed. The app sends nothing itself: the user sends from
 * the app opened. No `<queries>` are needed (starting an activity is not
 * limited by package visibility); nothing is logged or stored here.
 */
object Share {
    /** WhatsApp, then WhatsApp Business. */
    val whatsAppPackages = listOf("com.whatsapp", "com.whatsapp.w4b")

    /** Longest text handed over (a reminder is a few hundred characters). */
    const val MAX_TEXT = 2000

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "shareText" -> {
                val text = text(call.argument<String>("text"))
                if (text == null) {
                    result.error("BAD_ARGS", "No text", null)
                } else if (shareSheet(activity, text)) {
                    result.success("share")
                } else {
                    result.error("NO_APP", "Nothing to share with", null)
                }
            }
            "whatsApp" -> {
                val text = text(call.argument<String>("text"))
                val digits = call.argument<String>("phone")?.let(::digits)
                when {
                    text == null || digits == null -> result.error("BAD_ARGS", "No text or number", null)
                    whatsApp(activity, digits, text) -> result.success("whatsapp")
                    shareSheet(activity, text) -> result.success("share")
                    else -> result.error("NO_APP", "Nothing to share with", null)
                }
            }
            else -> return false
        }
        return true
    }

    /** [raw] when it is text to share: not blank, at most [MAX_TEXT]. */
    fun text(raw: String?): String? = raw?.takeIf { it.isNotBlank() && it.length <= MAX_TEXT }

    /**
     * The digits wa.me takes for an E.164 [phone] (`+919876543210` →
     * `919876543210`): country code and number, 8 to 15 digits; else null.
     */
    fun digits(phone: String): String? {
        if (!phone.startsWith("+")) return null
        val d = phone.substring(1)
        return d.takeIf { it.length in 8..15 && it.all { c -> c in '0'..'9' } }
    }

    /** `https://wa.me/<digits>?text=<text>`, the text percent-encoded (`%20` for a space). */
    fun waUrl(digits: String, text: String): String =
        "https://wa.me/$digits?text=" + URLEncoder.encode(text, "UTF-8").replace("+", "%20")

    private fun whatsApp(activity: Activity, digits: String, text: String): Boolean {
        for (pkg in whatsAppPackages) {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(waUrl(digits, text))).setPackage(pkg)
            try {
                activity.startActivity(intent)
                return true
            } catch (e: ActivityNotFoundException) {
                // Not installed: the next, then the share sheet.
            }
        }
        return false
    }

    private fun shareSheet(activity: Activity, text: String): Boolean {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        return try {
            activity.startActivity(Intent.createChooser(send, null))
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }
}
