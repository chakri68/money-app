package app.money.money_app.capture

import android.app.Activity
import android.content.Context
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The receipts calls that carry a receipt's bytes (T19): preparing a pick
 * for the import job, the in-app PDF viewer, and Share. Registered on a
 * background task queue (`makeBackgroundTaskQueue`), so a 20 MB payload is
 * decoded, worked on and answered off the main thread; the queue is serial,
 * one receipt at a time. Nothing read here is logged (error types only).
 */
class ReceiptsChannel(
    private val context: Context,
    private val activity: () -> Activity?,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "money/receipts"

        /** Runs [block] here (the task queue's thread) and answers from here. */
        internal fun answer(result: MethodChannel.Result, block: () -> Any?) {
            try {
                result.success(block())
            } catch (e: UnsupportedOperationException) {
                result.notImplemented()
            } catch (e: IllegalArgumentException) {
                result.error("BAD_ARGS", e.message, null)
            } catch (e: IllegalStateException) {
                result.error("STATE", e.message, null)
            } catch (e: Exception) {
                Log.e("MoneyReceipts", "channel op failed: ${e.javaClass.simpleName}")
                result.error("FAILED", e.javaClass.simpleName, null)
            } catch (e: OutOfMemoryError) {
                // A receipt too large to draw (F2 fix wave M9): an error, not a crash of the app's process.
                runCatching { Log.e("MoneyReceipts", "channel op out of memory") }
                result.error("FAILED", "OutOfMemoryError", null)
            } catch (e: LinkageError) {
                // A native library missing on this phone (ML Kit, LiteRT-LM).
                runCatching { Log.e("MoneyReceipts", "channel op link failed: ${e.javaClass.simpleName}") }
                result.error("FAILED", e.javaClass.simpleName, null)
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // UI only, on the owner's tap: share one receipt.
            "receiptShare" -> {
                val act = activity()
                if (act == null) {
                    result.error("NO_ACTIVITY", "UI only", null)
                    return
                }
                val bytes = call.argument<ByteArray>("bytes")
                val mime = call.argument<String>("mime")
                if (bytes == null || mime == null || bytes.size > ReceiptImage.MAX_PDF_BYTES) {
                    result.error("BAD_ARGS", "bytes", null)
                    return
                }
                Receipts.share(act, bytes, mime, result)
            }
            else -> answer(result) {
                when (call.method) {
                    // Jobs: the bytes to store (a photo prepared, a PDF as it is).
                    "receiptPrepare" -> Receipts.prepare(
                        context,
                        call.argument<String>("uri") ?: throw IllegalArgumentException("uri"),
                        call.argument<String>("mime"),
                    )
                    // The in-app PDF viewer: decrypted bytes in, a handle and pages out.
                    "receiptPdfOpen" -> Receipts.viewerOpen(
                        context,
                        call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("bytes"),
                    )
                    "receiptPdfPage" -> Receipts.viewerPage(
                        call.argument<Int>("id") ?: throw IllegalArgumentException("id"),
                        call.argument<Int>("page") ?: throw IllegalArgumentException("page"),
                        call.argument<Int>("width") ?: throw IllegalArgumentException("width"),
                    )
                    // The receipt-reading job (F2): the model looks at it, or
                    // text recognition reads it. Long: the model and the text
                    // recognition run here, off the main thread.
                    "receiptRead" -> ReceiptReader.read(
                        context,
                        call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("bytes"),
                        call.argument<String>("mime") ?: throw IllegalArgumentException("mime"),
                        call.argument<String>("mode") ?: throw IllegalArgumentException("mode"),
                        call.argument<String>("system") ?: throw IllegalArgumentException("system"),
                        call.argument<String>("message") ?: throw IllegalArgumentException("message"),
                    )
                    "receiptPdfClose" -> {
                        Receipts.viewerClose(call.argument<Int>("id") ?: throw IllegalArgumentException("id"))
                        null
                    }
                    else -> throw UnsupportedOperationException()
                }
            }
        }
    }
}
