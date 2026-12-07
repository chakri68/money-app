package app.money.money_app

import android.os.Process
import android.os.SystemClock
import android.util.Log

/**
 * The `MoneyPerf` logcat lines (PERF-1, read with `adb logcat -s MoneyPerf`).
 * Dart sends them only in profile builds. A line is logged only if it is one
 * of the exact line formats Dart writes ([isTimingLine]): fixed keys, numbers,
 * and screen or mark names from a fixed set, so no amount, payee or message
 * text can reach logcat through here.
 */
object PerfLog {
    const val CHANNEL = "money/perf"
    const val TAG = "MoneyPerf"

    private const val NAME = "(?:start|overview|activity|spaces|review|sheet|dialog|page|other)"
    private const val MS = "\\d{1,6}\\.\\d"
    private const val N = "\\d{1,9}"
    private val formats = listOf(
        Regex(
            "^screen=$NAME(?:/$NAME){0,6} frames=$N " +
                "build_p50=$MS build_p90=$MS build_max=$MS " +
                "raster_p50=$MS raster_p90=$MS raster_max=$MS total_p90=$MS " +
                "jank8=$N jank16=$N jank33=$N$",
        ),
        Regex("^startup mark=(?:first_frame|snapshot|other) main_ms=$N process_ms=(?:$N|na)$"),
        Regex("^snapshot load_ms=$N txns=$N worker=[01]$"),
        Regex("^snapshot worker=0 fallback=1$"),
        // Statement import steps (F4e): a phase, a row count, a time.
        Regex("^statement phase=(?:parse|stage|decide|undo|other) rows=$N ms=$N$"),
    )

    fun isTimingLine(line: String?): Boolean =
        line != null && line.length <= 300 && formats.any { it.matches(line) }

    /** Logs [line] if it is a timing line; says whether it did. */
    fun log(line: String?): Boolean {
        if (!isTimingLine(line)) return false
        Log.i(TAG, line!!)
        return true
    }

    /** Milliseconds since this process started. */
    fun processMs(): Long = SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime()
}
