package app.money.money_app

import android.os.Process
import android.os.SystemClock
import android.util.Log

/**
 * The `MoneyPerf` logcat lines (PERF-1, read with `adb logcat -s MoneyPerf`).
 * Dart sends them only in profile builds. A line is logged only if it is
 * made of the characters a timing line uses ([isTimingLine]): lower-case
 * keys, digits and a screen name, so no amount, payee or message text can
 * reach logcat through here.
 */
object PerfLog {
    const val CHANNEL = "money/perf"
    const val TAG = "MoneyPerf"
    private val timing = Regex("^[a-z0-9_=. /]{1,300}$")

    fun isTimingLine(line: String?): Boolean = line != null && timing.matches(line)

    /** Logs [line] if it is a timing line; says whether it did. */
    fun log(line: String?): Boolean {
        if (!isTimingLine(line)) return false
        Log.i(TAG, line!!)
        return true
    }

    /** Milliseconds since this process started. */
    fun processMs(): Long = SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime()
}
