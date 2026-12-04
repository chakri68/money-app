package app.money.money_app.quick

import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * What the home-screen widget shows: the saved figure (Dart
 * `HomeWidgetFigure`, key [KEY]: `{"v":1,"day":"2026-12-03","text":"₹1,250"}`,
 * no "text" when hidden), written after each insights run. The widget never
 * computes a figure; it only checks that the figure is for today.
 */
data class TodayFigure(val day: String, val text: String?) {
    companion object {
        const val KEY = "widget:today"

        /** No figure for today (none yet, or yesterday's after midnight). */
        const val NONE = "—"

        /** Today's spend is hidden (the setting, or privacy mode). */
        const val HIDDEN = "••••"

        private val DAY = Regex("""^\d{4}-\d{2}-\d{2}$""")

        /** A figure from its decoded fields; null when it is not one this build reads. */
        fun of(version: Int?, day: String?, text: String?): TodayFigure? {
            if (version != 1 || day == null || !DAY.matches(day)) return null
            if (text != null && (text.isEmpty() || text.length > 32)) return null
            return TodayFigure(day, text)
        }

        /** Whether [figure] is not today's: the widget shows [NONE] and asks insights for one. */
        fun stale(figure: TodayFigure?, today: String): Boolean = figure == null || figure.day != today

        /**
         * The amount line: today's text, [HIDDEN], or [NONE] (never another
         * day's figure). [privacy] (privacy mode, read by the widget itself)
         * hides it at once, before Dart has published a hidden figure.
         */
        fun shown(figure: TodayFigure?, today: String, privacy: Boolean = false): String = when {
            figure == null || stale(figure, today) -> NONE
            figure.text == null || privacy -> HIDDEN
            else -> figure.text
        }

        /** The local day of [millis] as Dart's `dayKey` writes it (`2026-12-03`). */
        fun dayKey(millis: Long, zone: TimeZone = TimeZone.getDefault()): String {
            val c = Calendar.getInstance(zone).apply { timeInMillis = millis }
            // ASCII digits whatever the phone's language (Marathi, Bengali and
            // Arabic default to their own digits), as Dart writes it.
            return String.format(
                Locale.ROOT,
                "%04d-%02d-%02d",
                c.get(Calendar.YEAR),
                c.get(Calendar.MONTH) + 1,
                c.get(Calendar.DAY_OF_MONTH),
            )
        }

        /** The next local midnight after [millis] (from date fields: DST-safe). */
        fun nextMidnight(millis: Long, zone: TimeZone = TimeZone.getDefault()): Long {
            val c = Calendar.getInstance(zone).apply {
                timeInMillis = millis
                add(Calendar.DAY_OF_MONTH, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            return c.timeInMillis
        }
    }
}
