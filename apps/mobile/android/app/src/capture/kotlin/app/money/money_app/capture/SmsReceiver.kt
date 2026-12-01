package app.money.money_app.capture

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.util.Log

/**
 * Runs without the Flutter engine or UI. Filters, encrypts and enqueues, then
 * schedules processing. Must finish quickly; heavy work happens in the worker.
 */
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val pending = goAsync()
        Thread {
            try {
                val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return@Thread
                // Multipart SMS arrive as several PDUs from the same sender.
                val bySender = parts.filterNotNull().groupBy { it.originatingAddress ?: "" }
                val queue = CaptureQueue.get(context)
                var added = 0
                for ((sender, msgs) in bySender) {
                    val body = msgs.joinToString("") { it.messageBody ?: "" }
                    if (!SmsFilter.isCandidate(sender, body)) continue
                    val sentAt = msgs.first().timestampMillis
                    if (queue.enqueueSms(
                            "sms-live",
                            CaptureQueue.Raw(sender, body, sentAt),
                            System.currentTimeMillis(),
                        )
                    ) added++
                }
                if (added > 0) ProcessQueueWorker.schedule(context)
            } catch (e: Exception) {
                // Never log message content.
                Log.e("MoneyCapture", "SMS enqueue failed: ${e.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }.start()
    }
}
