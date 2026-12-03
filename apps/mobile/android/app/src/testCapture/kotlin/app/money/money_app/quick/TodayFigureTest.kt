package app.money.money_app.quick

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/** The widget's figure: today's text, hidden, or "—" (never another day's). Synthetic amounts. */
class TodayFigureTest {

    private val today = TodayFigure("2026-12-03", "₹1,250")

    @Test
    fun showsTodaysFigureAsSaved() {
        assertEquals("₹1,250", TodayFigure.shown(today, "2026-12-03"))
        assertFalse(TodayFigure.stale(today, "2026-12-03"))
    }

    @Test
    fun afterMidnightShowsADashNotYesterdays() {
        assertEquals(TodayFigure.NONE, TodayFigure.shown(today, "2026-12-04"))
        assertTrue(TodayFigure.stale(today, "2026-12-04"))
        assertEquals(TodayFigure.NONE, TodayFigure.shown(null, "2026-12-03"))
        assertTrue(TodayFigure.stale(null, "2026-12-03"))
    }

    @Test
    fun hiddenShowsNoAmount() {
        assertEquals(TodayFigure.HIDDEN, TodayFigure.shown(TodayFigure("2026-12-03", null), "2026-12-03"))
        // A hidden figure from yesterday is still just stale.
        assertEquals(TodayFigure.NONE, TodayFigure.shown(TodayFigure("2026-12-02", null), "2026-12-03"))
    }

    @Test
    fun readsOnlyTheShapeDartWrites() {
        // Dart: {"v":1,"day":"2026-12-03","text":"₹1,250"} (home_widget_test.dart).
        assertEquals(today, TodayFigure.of(1, "2026-12-03", "₹1,250"))
        assertEquals(TodayFigure("2026-12-03", null), TodayFigure.of(1, "2026-12-03", null))
        assertNull(TodayFigure.of(2, "2026-12-03", "₹1"))
        assertNull(TodayFigure.of(1, "3 Dec", "₹1"))
        assertNull(TodayFigure.of(1, null, "₹1"))
        assertNull(TodayFigure.of(1, "2026-12-03", ""))
        assertNull(TodayFigure.of(1, "2026-12-03", "₹" + "9".repeat(40)))
    }

    private fun at(zone: TimeZone, y: Int, m: Int, d: Int, h: Int, min: Int = 0): Long =
        Calendar.getInstance(zone).apply {
            clear()
            set(y, m - 1, d, h, min)
        }.timeInMillis

    @Test
    fun dayKeyIsTheLocalDateAsDartWritesIt() {
        val ist = TimeZone.getTimeZone("Asia/Kolkata")
        assertEquals("2026-12-03", TodayFigure.dayKey(at(ist, 2026, 12, 3, 0, 5), ist))
        assertEquals("2026-12-03", TodayFigure.dayKey(at(ist, 2026, 12, 3, 23, 59), ist))
        // 00:30 IST is still the 2nd in UTC: the local day counts.
        assertEquals("2026-12-02", TodayFigure.dayKey(at(ist, 2026, 12, 3, 0, 30), TimeZone.getTimeZone("UTC")))
    }

    @Test
    fun dayKeyHasAsciiDigitsInEveryLanguage() {
        val ist = TimeZone.getTimeZone("Asia/Kolkata")
        val before = Locale.getDefault()
        try {
            for (tag in listOf("mr-IN", "bn-IN", "ar-EG", "hi-IN")) {
                Locale.setDefault(Locale.forLanguageTag(tag))
                assertEquals(tag, "2026-12-03", TodayFigure.dayKey(at(ist, 2026, 12, 3, 9), ist))
            }
        } finally {
            Locale.setDefault(before)
        }
    }

    @Test
    fun nextMidnightIsTheNextLocalDayStartAcrossDst() {
        val ist = TimeZone.getTimeZone("Asia/Kolkata")
        assertEquals(at(ist, 2026, 12, 4, 0), TodayFigure.nextMidnight(at(ist, 2026, 12, 3, 21, 15), ist))
        assertEquals(at(ist, 2027, 1, 1, 0), TodayFigure.nextMidnight(at(ist, 2026, 12, 31, 23, 59), ist))
        // A 23-hour day (spring forward): still the next calendar day's start.
        val ny = TimeZone.getTimeZone("America/New_York")
        val next = TodayFigure.nextMidnight(at(ny, 2026, 3, 8, 12), ny)
        assertEquals("2026-03-09", TodayFigure.dayKey(next, ny))
        assertEquals("2026-03-08", TodayFigure.dayKey(next - 1, ny))
    }
}
