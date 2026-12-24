package app.money.money_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.URLEncoder

/**
 * Handing a split reminder to another app (T12), both flavors, on the
 * `money/people` channel: the system share sheet (`ACTION_SEND` text/plain),
 * or WhatsApp's chat with one number (`https://wa.me/<digits>?text=…` in
 * WhatsApp or WhatsApp Business), falling back to the share sheet when
 * neither is installed. The app sends nothing itself: the user sends from
 * the app opened. Also opens a UPI pay link in a UPI app the user picks
 * (`openUpi`, T14: started directly, no UPI app is `NO_APP`), never paying
 * anything itself. F6: WhatsApp's chat picker with a text (`whatsAppChats`,
 * `ACTION_SEND` to WhatsApp: the user picks a group; else the share sheet),
 * and WhatsApp itself (`openWhatsApp`, its launcher activity: Payments →
 * Split). The studio's site, a fixed address (`openStudio`, Settings'
 * footer), and the local model's download, another (`openModelDownload`:
 * the browser downloads it; the app has no internet permission). F6,
 * "Split on WhatsApp": a picture with its text (`whatsAppImage`, through
 * [ShareFiles]; else the share sheet). WhatsApp's two packages are named in
 * the manifest's `<queries>` (package visibility, Android 11+). Nothing is
 * logged; only the picture is stored, in the cache, replaced each time.
 */
object Share {
    /** WhatsApp, then WhatsApp Business. */
    val whatsAppPackages = listOf("com.whatsapp", "com.whatsapp.w4b")

    /**
     * Longest text handed over (a reminder is a few hundred characters; a
     * group's, F6, a line per member).
     */
    const val MAX_TEXT = 4000

    /** Largest picture handed over (a split card is a few hundred KB). */
    const val MAX_IMAGE = 8 * 1024 * 1024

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
            "whatsAppChats" -> {
                val text = text(call.argument<String>("text"))
                when {
                    text == null -> result.error("BAD_ARGS", "No text", null)
                    whatsAppChats(activity, text) -> result.success("whatsapp")
                    shareSheet(activity, text) -> result.success("share")
                    else -> result.error("NO_APP", "Nothing to share with", null)
                }
            }
            "whatsAppImage" -> {
                val text = text(call.argument<String>("text"))
                val png = call.argument<ByteArray>("png")
                when {
                    text == null || png == null || png.isEmpty() || png.size > MAX_IMAGE -> result.error("BAD_ARGS", "No text or picture", null)
                    else -> {
                        val uri = try {
                            savePicture(activity, png)
                        } catch (e: java.io.IOException) {
                            null
                        }
                        when {
                            uri == null -> result.error("NO_FILE", "Picture not saved", null)
                            whatsAppImage(activity, uri, text) -> result.success("whatsapp")
                            imageSheet(activity, uri, text) -> result.success("share")
                            else -> result.error("NO_APP", "Nothing to share with", null)
                        }
                    }
                }
            }
            "openWhatsApp" ->
                if (openWhatsApp(activity)) result.success("whatsapp") else result.error("NO_APP", "No WhatsApp", null)
            "openUpi" -> {
                val link = upiLink(call.argument<String>("link"))
                when {
                    link == null -> result.error("BAD_ARGS", "Not a pay link", null)
                    openUpi(activity, link) -> result.success("upi")
                    else -> result.error("NO_APP", "No UPI app", null)
                }
            }
            "openStudio" ->
                if (openPage(activity, STUDIO_SITE)) result.success("site") else result.error("NO_APP", "No browser", null)
            "openModelDownload" ->
                if (openPage(activity, MODEL_DOWNLOAD)) result.success("site") else result.error("NO_APP", "No browser", null)
            else -> return false
        }
        return true
    }

    /**
     * The studio's site (Settings' footer, "made by things in theory"). One
     * of the two web pages the app opens: fixed addresses, nothing taken
     * from Dart.
     */
    const val STUDIO_SITE = "https://thingsintheory.com/"

    /**
     * The local model's file (Gemma 4 E2B for LiteRT-LM, about 2.5 GB), at
     * its publisher's page on Hugging Face: the browser downloads it, then
     * the owner imports it (tester feedback 2026-12-22).
     */
    const val MODEL_DOWNLOAD =
        "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm?download=true"

    /** Opens [url] (one of the fixed addresses above) in the browser. */
    private fun openPage(activity: Activity, url: String): Boolean {
        val view = Intent(Intent.ACTION_VIEW, Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE)
        return try {
            activity.startActivity(view)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    /** Longest pay link opened (a `UpiLink` is well under this). */
    const val MAX_LINK = 512

    /**
     * [raw] when it is a UPI pay link (`upi://pay?…`, as `UpiLink` builds
     * it, at most [MAX_LINK]); else null. Nothing else is opened.
     */
    fun upiLink(raw: String?): String? =
        raw?.takeIf { it.length <= MAX_LINK && it.startsWith("upi://pay?") && it.none { c -> c.isWhitespace() } }

    /**
     * Opens [link] in a UPI app (T14: paying a friend back), started
     * directly so Android asks which app when there are several, and no
     * UPI app is an error the screen explains (a chooser would open empty
     * instead). The app pays nothing: the user checks and pays in that app.
     */
    private fun openUpi(activity: Activity, link: String): Boolean {
        val view = Intent(Intent.ACTION_VIEW, Uri.parse(link)).addCategory(Intent.CATEGORY_BROWSABLE)
        return try {
            activity.startActivity(view)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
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

    /**
     * An intent to start, as plain data (so unit tests can pin it without
     * Android): [action], an optional [category], [type] and text [extra],
     * for one [pkg].
     */
    data class IntentSpec(
        val action: String,
        val pkg: String,
        val category: String? = null,
        val type: String? = null,
        val extra: String? = null,
    ) {
        fun toIntent(): Intent {
            val i = Intent(action).setPackage(pkg)
            category?.let { i.addCategory(it) }
            type?.let { i.setType(it) }
            extra?.let { i.putExtra(Intent.EXTRA_TEXT, it) }
            return i
        }
    }

    /** [text] sent from WhatsApp, then Business: its chat picker opens (F6). */
    fun whatsAppChatsSpecs(text: String): List<IntentSpec> =
        whatsAppPackages.map { IntentSpec(Intent.ACTION_SEND, it, type = "text/plain", extra = text) }

    /** WhatsApp, then Business, at its start screen (F6). */
    fun openWhatsAppSpecs(): List<IntentSpec> =
        whatsAppPackages.map { IntentSpec(Intent.ACTION_MAIN, it, category = Intent.CATEGORY_LAUNCHER) }

    private fun whatsAppChats(activity: Activity, text: String): Boolean =
        whatsAppChatsSpecs(text).any { start(activity, it.toIntent()) }

    /** Its launcher (seen through the manifest's `<queries>`), else the spec. */
    private fun openWhatsApp(activity: Activity): Boolean =
        whatsAppPackages.any { pkg ->
            activity.packageManager.getLaunchIntentForPackage(pkg)?.let { start(activity, it) } ?: false
        } || openWhatsAppSpecs().any { start(activity, it.toIntent()) }

    /** Starts [intent]; false when no app takes it (not installed). */
    private fun start(activity: Activity, intent: Intent): Boolean =
        try {
            activity.startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }

    /** [png] as [ShareFiles]' one file; its address. */
    private fun savePicture(activity: Activity, png: ByteArray): Uri {
        val dir = ShareFiles.dir(activity).apply { mkdirs() }
        File(dir, ShareFiles.NAME).writeBytes(png)
        return ShareFiles.uri(activity)
    }

    private fun imageIntent(uri: Uri, text: String): Intent =
        Intent(Intent.ACTION_SEND)
            .setType("image/png")
            .putExtra(Intent.EXTRA_STREAM, uri)
            .putExtra(Intent.EXTRA_TEXT, text)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            .apply { clipData = ClipData.newRawUri(null, uri) }

    /** The picture and [text] from WhatsApp, then Business: its chat picker. */
    private fun whatsAppImage(activity: Activity, uri: Uri, text: String): Boolean =
        whatsAppPackages.any { start(activity, imageIntent(uri, text).setPackage(it)) }

    private fun imageSheet(activity: Activity, uri: Uri, text: String): Boolean =
        start(activity, Intent.createChooser(imageIntent(uri, text), null).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))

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
