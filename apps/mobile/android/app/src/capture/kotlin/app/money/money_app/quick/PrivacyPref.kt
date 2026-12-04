package app.money.money_app.quick

/**
 * Privacy mode as Dart's Prefs stores it (`Prefs.privacyMode`, a
 * `Pref.flag`): key [KEY], value `{"v":true}` or `{"v":false}`, anything
 * else reads as off. The privacy tile's writer mirrors that format exactly
 * (contract: `test/contracts/privacy_pref.tsv`, checked by Dart's
 * `privacy_test.dart` and Kotlin's `PrivacyPrefTest`), so Dart reads what
 * the tile wrote and the tile shows what Dart wrote. The store's key is
 * plain text; the value is encrypted (CaptureQueue).
 */
object PrivacyPref {
    const val KEY = "settings:privacyMode"

    /** The stored text for [on], byte for byte as Dart's `jsonEncode({'v': on})`. */
    fun encode(on: Boolean): String = "{\"v\":$on}"

    private val FLAG = Regex("""^\s*\{\s*"v"\s*:\s*(true|false)\s*}\s*$""")

    /** Whether [stored] says on; missing or unreadable is off (the default). */
    fun decode(stored: String?): Boolean = stored?.let { FLAG.matchEntire(it)?.groupValues?.get(1) } == "true"
}
