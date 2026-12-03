package app.money.money_app

import android.content.Context
import android.content.Intent
import android.net.Uri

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

    /**
     * Flags of every intent that opens a link from outside the app
     * (notification, widget, tile, shortcut): CLEAR_TOP too, so with another
     * activity over the app (a file picker) the running MainActivity still
     * gets onNewIntent (singleTop), not a second copy.
     */
    const val OPEN_FLAGS =
        Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP

    /** The activity every link opens in (its one route channel). */
    val TARGET: String = MainActivity::class.java.name

    /**
     * The one intent that opens [link]: an explicit VIEW to [TARGET] with
     * [OPEN_FLAGS]. MainActivity hands it to Dart (cold: `initialLink`,
     * warm: `open`), whose one route handler opens the screen. Every
     * surface (notifications, the widget, the tile, shortcuts) uses this.
     */
    fun viewIntent(context: Context, link: String): Intent {
        require(isAppLink(link)) { "not an app link" }
        return Intent(Intent.ACTION_VIEW, Uri.parse(link)).setClass(context, MainActivity::class.java).addFlags(OPEN_FLAGS)
    }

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
