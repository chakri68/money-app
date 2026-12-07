package app.money.money_app.capture

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The statement calls that carry a file's bytes (F4e): registered on a
 * background task queue (`makeBackgroundTaskQueue`), so up to 20 MB is read
 * and answered off the main thread. The password of a protected workbook
 * never comes here: Dart decrypts in memory. Nothing read here is logged
 * (error types only, through [ReceiptsChannel.answer]).
 */
class StatementsChannel(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "money/statements"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        ReceiptsChannel.answer(result) {
            when (call.method) {
                "statementRead" -> fixedErrors {
                    Statements.read(
                        context,
                        call.argument<String>("uri") ?: throw IllegalArgumentException("uri"),
                        call.argument<Number>("size")?.toLong(),
                    )
                }
                else -> throw UnsupportedOperationException()
            }
        }
    }
}

/**
 * [block] with only fixed error messages (F4e review M3): ours ("bad uri",
 * "gone", "too large") pass; any other failure (a provider's own exception,
 * whose message may quote the uri, a path or a file name) becomes "gone".
 */
internal fun <T> fixedErrors(block: () -> T): T = try {
    block()
} catch (e: IllegalArgumentException) {
    if (e.message in Statements.MESSAGES) throw e
    throw IllegalArgumentException("gone")
} catch (e: SecurityException) {
    throw IllegalArgumentException("gone")
} catch (e: java.io.IOException) {
    throw IllegalArgumentException("gone")
} catch (e: IllegalStateException) {
    throw IllegalArgumentException("gone")
}
