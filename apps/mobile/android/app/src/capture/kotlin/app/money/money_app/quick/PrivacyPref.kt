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
    fun decode(stored: String?): Boolean =
        stored != null && runCatching { JSONObject(stored).opt("v") == true }.getOrDefault(false)

    /** Whether the app lock is on in [stored]. */
    fun lockOn(stored: String?): Boolean {
        if (stored == null) return false
        return runCatching {
            val o = JSONObject(stored)
            val on = o.opt("on")
            val timeout = o.opt("timeoutSeconds")
            if (on !is Boolean || timeout !is Int || timeout < 0) true else on
        }.getOrDefault(true)
    }
}
