package app.money.money_app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Only the exact timing line formats reach logcat (PERF-1). */
class PerfLogTest {

    private val frame =
        "screen=activity/sheet frames=120 build_p50=2.1 build_p90=4.0 build_max=18.0 " +
            "raster_p50=3.0 raster_p90=5.2 raster_max=9.9 total_p90=11.3 jank8=4 jank16=3 jank33=1"

    @Test
    fun acceptsTheTimingLines() {
        assertTrue(PerfLog.isTimingLine(frame))
        assertTrue(PerfLog.isTimingLine("startup mark=first_frame main_ms=420 process_ms=na"))
        assertTrue(PerfLog.isTimingLine("startup mark=snapshot main_ms=420 process_ms=910"))
        assertTrue(PerfLog.isTimingLine("snapshot load_ms=230 txns=2000 worker=1"))
        assertTrue(PerfLog.isTimingLine("snapshot worker=0 fallback=1"))
        assertTrue(PerfLog.isTimingLine("statement phase=decide rows=5000 ms=2100"))
        assertTrue(PerfLog.isTimingLine("statement phase=stage rows=12 ms=40"))
    }

    @Test
    fun refusesAnythingElse() {
        assertFalse(PerfLog.isTimingLine(null))
        assertFalse(PerfLog.isTimingLine(""))
        // Lower-case words and numbers are not enough: only the formats.
        assertFalse(PerfLog.isTimingLine("screen=acme stores 460"))
        assertFalse(PerfLog.isTimingLine(frame.replace("activity", "acme")))
        assertFalse(PerfLog.isTimingLine(frame + " payee=ramesh"))
        assertFalse(PerfLog.isTimingLine("startup mark=ramesh main_ms=1 process_ms=na"))
        assertFalse(PerfLog.isTimingLine("snapshot load_ms=230 txns=2000 worker=1 amount=460"))
        assertFalse(PerfLog.isTimingLine("amount=₹460"))
        assertFalse(PerfLog.isTimingLine("statement phase=decide rows=5000 ms=2100 file=acme.csv"))
        assertFalse(PerfLog.isTimingLine("statement phase=acme rows=1 ms=1"))
    }
}
