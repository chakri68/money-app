package app.money.money_app.quick

/**
 * The links the quick-add surfaces open (T5): the home-screen widget, the
 * quick-settings tile and the launcher shortcuts. Each is a `money://`
 * route (Dart `AppRoute`) opened through [app.money.money_app.Links.viewIntent],
 * so MainActivity's one route channel and Dart's one handler open the screen;
 * nothing here decides what a link does.
 */
object QuickLinks {
    /** The add sheet ("+", the tile, "Add payment"). */
    const val ADD = "money://add"

    /** The add sheet, money out, on the Cash account ("Cash", "Add cash"). */
    const val CASH = "money://add?dir=out&cash=1"

    /** The Review tab. */
    const val REVIEW = "money://review"

    /**
     * Settings → Security: where the privacy tile sends the owner to turn
     * privacy mode off while the app lock is on (gated by the lock, T15).
     */
    const val SECURITY = "money://settings/security"

    val ALL = listOf(ADD, CASH, REVIEW, SECURITY)

    /** A PendingIntent request code per link, so each keeps its own intent. */
    fun requestCode(link: String): Int = 7400 + ALL.indexOf(link).also { require(it >= 0) { "not a quick link" } }

    /**
     * Opens [link] from a quick-settings tile and collapses the shade: the
     * PendingIntent form on API 34+ (required there), the Intent form before.
     */
    @android.annotation.SuppressLint("StartActivityAndCollapseDeprecated")
    fun openFromTile(tile: android.service.quicksettings.TileService, link: String) {
        val intent = app.money.money_app.Links.viewIntent(tile, link)
        if (android.os.Build.VERSION.SDK_INT >= 34) {
            tile.startActivityAndCollapse(
                android.app.PendingIntent.getActivity(
                    tile,
                    requestCode(link),
                    intent,
                    android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
        } else {
            @Suppress("DEPRECATION")
            tile.startActivityAndCollapse(intent)
        }
    }
}
