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

    val ALL = listOf(ADD, CASH, REVIEW)

    /** A PendingIntent request code per link, so each keeps its own intent. */
    fun requestCode(link: String): Int = 7400 + ALL.indexOf(link).also { require(it >= 0) { "not a quick link" } }
}
