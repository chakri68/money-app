package app.money.money_app

import android.content.Intent

/**
 * `money://` links (F4, ADR-005): what reaches the app from a notification,
 * a widget, a tile or a shortcut. Kotlin only checks that a link is one of
 * ours and hands its text to Dart (`AppRoute.parse`), which decides what it
 * opens and ignores anything it does not know. Both flavors.
 */
object Links {
    const val CHANNEL = "money/links"
    const val SCHEME = "money"
    const val MAX_LENGTH = 512

    /** [link] when it is one of ours: `money://…`, not overlong. */
    fun isAppLink(link: String?): Boolean =
        link != null && link.length <= MAX_LENGTH && link.startsWith("$SCHEME://")

    /**
     * The link an intent carries, or null. A task brought back from Recents
     * re-delivers the intent that started it: that is not a new link.
     */
    fun accept(action: String?, link: String?, flags: Int): String? {
        if (action != Intent.ACTION_VIEW) return null
        if (flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        return link?.takeIf(::isAppLink)
    }

    fun from(intent: Intent?): String? =
        intent?.let { accept(it.action, it.dataString, it.flags) }
}
