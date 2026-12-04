package app.money.money_app.quick

import org.json.JSONObject

/**
 * The two settings the privacy tile touches, as Dart's Prefs stores them
 * (contract: `test/contracts/privacy_pref.tsv`, checked by Dart's
 * `privacy_test.dart` and Kotlin's `PrivacyPrefTest`). The store's key is
 * plain text; the value is encrypted (CaptureQueue).
 *
 * - `Prefs.privacyMode` (a `Pref.flag`): [KEY], written `{"v":true}` or
 *   `{"v":false}`; read as Dart reads it (an object whose "v" is a boolean;
 *   anything else is off). The tile writes it (the only Kotlin writer of a
 *   setting) and the widget reads it.
 * - `Prefs.lock`: [LOCK_KEY], read only (`on`): nothing stored is off; a
 *   value that is not `{"on": bool, "timeoutSeconds": int >= 0}` counts as on
 *   (fails closed, as in Dart).
 */
object PrivacyPref {
    const val KEY = "settings:privacyMode"
    const val LOCK_KEY = "settings:lock"

    /** The stored text for [on], byte for byte as Dart's `jsonEncode({'v': on})`. */
    fun encode(on: Boolean): String = "{\"v\":$on}"

    /** Whether [stored] says on; missing or unreadable is off (the default). */
    fun decode(stored: String?): Boolean = objectOf(stored)?.opt("v") == true

    /**
     * [stored] as a JSON object, only if it is strict JSON as Dart's
     * `jsonDecode` reads it: Android's runtime org.json also takes unquoted
     * or single-quoted keys and `=`/`;` separators, which Dart refuses.
     */
    private fun objectOf(stored: String?): JSONObject? {
        if (stored == null || !strict(stored)) return null
        return runCatching { JSONObject(stored) }.getOrNull()
    }

    private val STRINGS = Regex(""""(?:[^"\\]|\\.)*"""")
    private val LENIENT = Regex("""[='#;]|//|/\*""")
    private val BARE_KEY = Regex("""[{,]\s*[^\s"}]""")

    /** No lenient syntax outside strings, and every key quoted. */
    private fun strict(text: String): Boolean {
        val outside = STRINGS.replace(text, "\"\"")
        return !LENIENT.containsMatchIn(outside) && !BARE_KEY.containsMatchIn(outside)
    }

    /** Whether the app lock is on in [stored]. */
    fun lockOn(stored: String?): Boolean {
        if (stored == null) return false
        val o = objectOf(stored) ?: return true
        return runCatching {
            val on = o.opt("on")
            val timeout = o.opt("timeoutSeconds")
            if (on !is Boolean || timeout !is Int || timeout < 0) true else on
        }.getOrDefault(true)
    }
}
