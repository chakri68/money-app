package app.money.money_app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Only timing lines reach logcat (PERF-1). */
class PerfLogTest {

    @Test
    fun acceptsTheTimingLines() {
        assertTrue(PerfLog.isTimingLine(
            "screen=activity/sheet frames=120 build_p50=2.1 build_p90=4.0 build_max=18.0 " +
                "raster_p50=3.0 raster_p90=5.2 raster_max=9.9 jank8=4 jank16=3 jank33=1",
        ))
        assertTrue(PerfLog.isTimingLine("startup mark=first_frame main_ms=420 process_ms=na"))
        assertTrue(PerfLog.isTimingLine("snapshot load_ms=230 txns=2000 worker=1"))
    }

    @Test
    fun refusesAnythingElse() {
        assertFalse(PerfLog.isTimingLine(null))
        assertFalse(PerfLog.isTimingLine(""))
        assertFalse(PerfLog.isTimingLine("screen=Acme Stores"))
        assertFalse(PerfLog.isTimingLine("amount=₹460"))
        assertFalse(PerfLog.isTimingLine("payee=ramesh@upi"))
        assertFalse(PerfLog.isTimingLine("a".repeat(301)))
    }
}
