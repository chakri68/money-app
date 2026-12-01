package app.money.money_app.capture

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import android.util.Log
import androidx.core.content.ContextCompat
import app.money.money_app.CaptureBridge
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Typed surface of the "money/capture" channel. Used by the UI engine
 * (activity != null) and the headless worker engine (activity == null).
 * Every argument is validated; nothing here executes caller-supplied code.
 */
class CaptureMethodHandler(
    private val context: Context,
    private val activity: Activity?,
    private val onBackgroundDone: (() -> Unit)? = null,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "money/capture"
        const val PERMISSION_REQUEST = 4201
        private val io = Executors.newSingleThreadExecutor()
        private const val MAX_LIMIT = 500
        private const val MAX_HISTORY_DAYS = 730L
    }

    private val main = Handler(Looper.getMainLooper())

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    private fun granted(p: String) =
        ContextCompat.checkSelfPermission(context, p) == PackageManager.PERMISSION_GRANTED

    private fun background(result: MethodChannel.Result, block: () -> Any?) {
        io.execute {
            try {
                val v = block()
                main.post { result.success(v) }
            } catch (e: IllegalArgumentException) {
                main.post { result.error("BAD_ARGS", e.message, null) }
            } catch (e: Exception) {
                Log.e("MoneyCapture", "channel op failed: ${e.javaClass.simpleName}")
                main.post { result.error("FAILED", e.javaClass.simpleName, null) }
            }
        }
    }

    private fun MethodCall.limit(): Int {
        val l = argument<Int>("limit") ?: 50
        require(l in 1..MAX_LIMIT) { "limit out of range" }
        return l
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val queue = CaptureQueue.get(context)
        when (call.method) {
            "capabilities" -> background(result) {
                mapOf(
                    "supported" to true,
                    "smsGranted" to (granted(Manifest.permission.READ_SMS) &&
                        granted(Manifest.permission.RECEIVE_SMS)),
                    "notificationsGranted" to Notifier.canNotify(context),
                ) + queue.counts()
            }

            "requestPermissions" -> {
                val act = activity
                if (act == null) {
                    result.error("NO_ACTIVITY", "UI only", null)
                    return
                }
                val perms = mutableListOf(
                    Manifest.permission.READ_SMS,
                    Manifest.permission.RECEIVE_SMS,
                )
                if (Build.VERSION.SDK_INT >= 33) perms += Manifest.permission.POST_NOTIFICATIONS
                CaptureBridge.pendingPermissionResult?.success(false)
                CaptureBridge.pendingPermissionResult = result
                act.requestPermissions(perms.toTypedArray(), PERMISSION_REQUEST)
            }

            "importHistory" -> background(result) {
                val days = (call.argument<Int>("days") ?: 90).toLong()
                require(days in 1..MAX_HISTORY_DAYS) { "days out of range" }
                require(granted(Manifest.permission.READ_SMS)) { "READ_SMS not granted" }
                importHistory(queue, System.currentTimeMillis() - days * 86_400_000L)
            }

            "scheduleProcessing" -> {
                ProcessQueueWorker.schedule(context)
                result.success(null)
            }

            "pending" -> background(result) { queue.pending(call.limit()) }

            "complete" -> background(result) {
                val id = (call.argument<Number>("id") ?: throw IllegalArgumentException("id")).toLong()
                val status = call.argument<String>("status") ?: throw IllegalArgumentException("status")
                val json = call.argument<String>("result") ?: throw IllegalArgumentException("result")
                require(json.length < 10_000) { "result too large" }
                queue.complete(id, status, json)
                null
            }

            "processed" -> background(result) { queue.processed(call.limit()) }

            "notify" -> {
                val title = call.argument<String>("title")?.take(80)
                val text = call.argument<String>("text")?.take(200)
                val id = call.argument<Int>("id") ?: 1
                if (title == null || text == null) {
                    result.error("BAD_ARGS", "title/text", null)
                    return
                }
                Notifier.show(context, id, title, text)
                result.success(null)
            }

            "backgroundDone" -> {
                result.success(null)
                onBackgroundDone?.invoke()
            }

            else -> result.notImplemented()
        }
    }

    private fun importHistory(queue: CaptureQueue, since: Long): Map<String, Int> {
        var scanned = 0
        var candidates = 0
        var added = 0
        context.contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(
                Telephony.Sms.ADDRESS,
                Telephony.Sms.BODY,
                Telephony.Sms.DATE,
                Telephony.Sms.DATE_SENT,
            ),
            "${Telephony.Sms.DATE} >= ?",
            arrayOf(since.toString()),
            "${Telephony.Sms.DATE} ASC",
        )?.use { c ->
            while (c.moveToNext()) {
                scanned++
                val address = c.getString(0)
                val body = c.getString(1)
                if (!SmsFilter.isCandidate(address, body)) continue
                candidates++
                val date = c.getLong(2)
                val sent = c.getLong(3).takeIf { it > 0 } ?: date
                if (queue.enqueueSms("sms-history", CaptureQueue.Raw(address, body, sent), date)) {
                    added++
                }
            }
        }
        if (added > 0) ProcessQueueWorker.schedule(context)
        return mapOf("scanned" to scanned, "candidates" to candidates, "added" to added)
    }
}
