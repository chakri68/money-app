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
import io.flutter.util.PathUtils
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
    /** Set when this handler serves a local-model job's headless engine. */
    private val job: AiJobWorker? = null,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "money/capture"
        const val PERMISSION_REQUEST = 4201
        private val io = Executors.newSingleThreadExecutor()
        private val llmIo = Executors.newSingleThreadExecutor()
        /**
         * Notifications and the widget (binder calls): off the main thread,
         * where touch events wait (PERF-1), and not behind a long [io] call.
         * One thread, so a post and its cancel keep their order.
         */
        private val quick = Executors.newSingleThreadExecutor()

        /** Receipts (T19): preparing photos and drawing PDF pages, one at a time. */
        private val receiptIo = Executors.newSingleThreadExecutor()
        private const val MAX_RECEIPT_KEEP = 100
        const val PICK_MODEL_REQUEST = 4202
        const val NOTIFY_REQUEST = 4203
        private const val MAX_LIMIT = 5000
        private const val MAX_MESSAGES = 100
        private const val MAX_RESTORE = 500
        private const val MAX_HISTORY_DAYS = 730L
    }

    private val main = Handler(Looper.getMainLooper())

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    private fun granted(p: String) =
        ContextCompat.checkSelfPermission(context, p) == PackageManager.PERMISSION_GRANTED

    private fun background(
        result: MethodChannel.Result,
        executor: java.util.concurrent.Executor = io,
        block: () -> Any?,
    ) {
        executor.execute {
            try {
                val v = block()
                main.post { result.success(v) }
            } catch (e: IllegalArgumentException) {
                main.post { result.error("BAD_ARGS", e.message, null) }
            } catch (e: IllegalStateException) {
                main.post { result.error("STATE", e.message, null) }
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

    /** A ledger file name argument (checked: never a path). */
    private fun MethodCall.ledgerName(): String {
        val n = argument<String>("name")
        require(LedgerFiles.validName(n)) { "bad ledger name" }
        return n!!
    }

    /** Where the ledger files are (as `ledgerDirectory` answers). */
    private fun ledgerDir() = java.io.File(PathUtils.getDataDirectory(context))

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
                // The user's "track from" date (epoch millis), bounded to the
                // last MAX_HISTORY_DAYS.
                val since = call.argument<Number>("since")?.toLong() ?: throw IllegalArgumentException("since")
                val now = System.currentTimeMillis()
                require(since <= now) { "since in the future" }
                require(granted(Manifest.permission.READ_SMS)) { "READ_SMS not granted" }
                importHistory(queue, since.coerceAtLeast(now - MAX_HISTORY_DAYS * 86_400_000L))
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

            // The only way to a notification: NudgeCenter (Dart) decides, this posts.
            "nudgePost" -> {
                val args = call.arguments as? Map<*, *>
                val request = try {
                    if (args == null) throw IllegalArgumentException("args")
                    NudgeRequest.from(args)
                } catch (e: IllegalArgumentException) {
                    result.error("BAD_ARGS", e.message, null)
                    return
                }
                background(result, quick) {
                    Notifier.post(context, request)
                    null
                }
            }

            // The home-screen widget redraws from its saved figure (T5).
            "widgetRefresh" -> background(result, quick) {
                app.money.money_app.quick.MoneyWidget.refresh(context)
                null
            }

            "nudgeCancel" -> {
                val id = (call.argument<Number>("id") ?: run {
                    result.error("BAD_ARGS", "id", null)
                    return
                }).toInt()
                background(result, quick) {
                    Notifier.cancel(context, id)
                    null
                }
            }

            "nudgeActive" -> background(result, quick) { Notifier.active(context) }

            // Asked in context (a Settings toggle, a nudge from a screen), never at start.
            "requestNotifications" -> {
                val act = activity
                if (act == null) {
                    result.error("NO_ACTIVITY", "UI only", null)
                    return
                }
                if (Build.VERSION.SDK_INT < 33 || granted(Manifest.permission.POST_NOTIFICATIONS)) {
                    // No dialog to show: allowed, but turned off in system
                    // settings (or below Android 13). Open them right away.
                    val on = Notifier.canNotify(context)
                    if (!on) act.startActivity(notificationSettings())
                    result.success(on)
                    return
                }
                CaptureBridge.pendingNotifyResult?.success(false)
                CaptureBridge.pendingNotifyResult = result
                act.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFY_REQUEST)
            }

            "openNotificationSettings" -> {
                val act = activity
                if (act == null) {
                    result.error("NO_ACTIVITY", "UI only", null)
                    return
                }
                act.startActivity(notificationSettings())
                result.success(null)
            }

            "backgroundDone" -> {
                result.success(null)
                onBackgroundDone?.invoke()
            }

            "rules" -> background(result) { queue.rules() }

            "saveRule" -> background(result) {
                queue.saveRule(
                    call.argument<String>("id") ?: throw IllegalArgumentException("id"),
                    call.argument<String>("json") ?: throw IllegalArgumentException("json"),
                )
                null
            }

            "deleteRule" -> background(result) {
                queue.deleteRule(call.argument<String>("id") ?: throw IllegalArgumentException("id"))
                null
            }

            "events" -> background(result) { queue.events(call.limit()) }

            "messages" -> background(result) {
                val ids = (call.argument<List<Number>>("ids") ?: throw IllegalArgumentException("ids"))
                    .map { it.toLong() }
                require(ids.size <= MAX_MESSAGES) { "too many ids" }
                queue.messages(ids)
            }

            "llmModels" -> background(result) { LlmEngine.models(context) }

            "llmSelect" -> background(result) {
                LlmEngine.select(context, call.argument<String>("name") ?: throw IllegalArgumentException("name"))
                null
            }

            "llmDelete" -> background(result, llmIo) {
                LlmEngine.delete(context, call.argument<String>("name") ?: throw IllegalArgumentException("name"))
                null
            }

            "llmImport" -> {
                val act = activity
                if (act == null) {
                    result.error("NO_ACTIVITY", "UI only", null)
                    return
                }
                CaptureBridge.pendingImportResult?.error("CANCELLED", "superseded", null)
                CaptureBridge.pendingImportResult = result
                act.startActivityForResult(
                    android.content.Intent(android.content.Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(android.content.Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    },
                    PICK_MODEL_REQUEST,
                )
            }

            "llmPropose" -> background(result, llmIo) {
                val system = call.argument<String>("system") ?: throw IllegalArgumentException("system")
                val message = call.argument<String>("message") ?: throw IllegalArgumentException("message")
                require(system.length < 8_000 && message.length < 4_000) { "input too large" }
                val backend = call.argument<String>("backend") ?: "gpu"
                val t0 = System.currentTimeMillis()
                val raw = LlmEngine.propose(context, system, message, backend)
                mapOf("raw" to raw, "ms" to (System.currentTimeMillis() - t0))
            }

            "aiJobStart" -> background(result) {
                AiJobWorker.start(
                    context,
                    call.argument<String>("kind") ?: throw IllegalArgumentException("kind"),
                    now = call.argument<Boolean>("now") ?: false,
                )
            }

            "aiJobCancel" -> background(result) {
                AiJobWorker.cancel(context, call.argument<String>("kind") ?: throw IllegalArgumentException("kind"))
                null
            }

            "aiJobStatus" -> background(result) { AiJobWorker.status(context) }

            // Light jobs (F6): scheduled by Dart's JobScheduler, never run by a screen.
            "jobSchedule" -> background(result) {
                AiJobWorker.schedule(
                    context,
                    call.argument<String>("kind") ?: throw IllegalArgumentException("kind"),
                    call.argument<Number>("at")?.toLong(),
                )
                null
            }

            "jobUnschedule" -> background(result) {
                AiJobWorker.unschedule(context, call.argument<String>("kind") ?: throw IllegalArgumentException("kind"))
                null
            }

            // Only meaningful inside a job's engine.
            "jobProgress" -> {
                job?.reportProgress(call.argument<Int>("done") ?: 0, call.argument<Int>("total") ?: 0)
                result.success(null)
            }

            "jobCancelled" -> result.success(job?.isStopped ?: false)

            "jobDefer" -> {
                job?.defer()
                result.success(null)
            }

            "deviceState" -> result.success(
                mapOf("screenOn" to AiJobWorker.screenOn(context), "charging" to AiJobWorker.charging(context)),
            )

            "aiPut" -> background(result) {
                queue.aiPut(
                    call.argument<String>("key") ?: throw IllegalArgumentException("key"),
                    call.argument<String>("json") ?: throw IllegalArgumentException("json"),
                )
                null
            }

            "aiUpdate" -> background(result) {
                queue.aiUpdate(
                    call.argument<String>("key") ?: throw IllegalArgumentException("key"),
                    call.argument<String>("expected"),
                    call.argument<String>("json") ?: throw IllegalArgumentException("json"),
                )
            }

            "aiDelete" -> background(result) {
                queue.aiDelete(call.argument<String>("key") ?: throw IllegalArgumentException("key"))
                null
            }

            "aiGet" -> background(result) { queue.aiGet(call.argument<String>("prefix") ?: "") }

            // Key of the Dart-side ledger database (ADR-004). Never logged.
            "ledgerKey" -> background(result) { KeystoreCrypto.ledgerKeyHex() }
            // Where the ledger file lives: the app documents directory, as
            // path_provider names it, without needing a plugin in headless engines.
            "ledgerDirectory" -> background(result) { PathUtils.getDataDirectory(context) }

            // --- Backup and restore (T16) -----------------------------------

            // The ledger to open: key, file name, and a replaced file to delete.
            "ledgerTarget" -> background(result) { KeystoreCrypto.ledgerTarget() }
            "ledgerKeyNext" -> background(result) {
                val replacing = call.argument<String>("replacing")
                require(replacing == null || LedgerFiles.validName(replacing)) { "bad ledger name" }
                KeystoreCrypto.ledgerKeyNext(call.ledgerName(), replacing)
            }
            "ledgerCommit" -> background(result) {
                KeystoreCrypto.ledgerCommit(ledgerDir(), call.ledgerName())
                null
            }
            "ledgerDiscardNext" -> background(result) {
                KeystoreCrypto.ledgerDiscardNext(call.ledgerName())
                null
            }
            "ledgerDrop" -> background(result) { KeystoreCrypto.ledgerDrop(ledgerDir(), call.ledgerName()) }
            "ledgerDropPrevious" -> background(result) {
                KeystoreCrypto.ledgerDropPrevious(ledgerDir(), call.ledgerName())
            }
            "ledgerRevert" -> background(result) { KeystoreCrypto.ledgerRevert(ledgerDir(), call.ledgerName()) }

            // Backup passphrases, wrapped by the Keystore. Never logged.
            "secretPut" -> background(result) {
                KeystoreCrypto.secretPut(
                    call.argument<String>("slot") ?: throw IllegalArgumentException("slot"),
                    call.argument<String>("value") ?: throw IllegalArgumentException("value"),
                )
                null
            }
            "secretGet" -> background(result) {
                KeystoreCrypto.secretGet(call.argument<String>("slot") ?: throw IllegalArgumentException("slot"))
            }
            "secretDelete" -> background(result) {
                KeystoreCrypto.secretDelete(call.argument<String>("slot") ?: throw IllegalArgumentException("slot"))
                null
            }

            // The file picker (UI only) and writing a backup to the picked place (jobs).
            "docCreate" -> {
                val act = activity
                if (act == null) {
                    result.error("NO_ACTIVITY", "UI only", null)
                    return
                }
                val name = try {
                    Documents.suggestedName(call.argument<String>("name"))
                } catch (e: IllegalArgumentException) {
                    result.error("BAD_ARGS", e.message, null)
                    return
                }
                Documents.create(act, name, result)
            }
            "docOpen" -> {
                val act = activity
                if (act == null) {
                    result.error("NO_ACTIVITY", "UI only", null)
                    return
                }
                Documents.open(act, result)
            }
            "docWrite" -> background(result) {
                Documents.write(
                    context,
                    call.argument<String>("path") ?: throw IllegalArgumentException("path"),
                    call.argument<String>("uri") ?: throw IllegalArgumentException("uri"),
                )
            }
            "docForget" -> background(result) {
                Documents.forget(context, call.argument<String>("uri") ?: throw IllegalArgumentException("uri"))
                null
            }

            // The capture queue after a restore: its ids, and the messages a backup carried.
            "queueReserve" -> background(result) {
                queue.reserveIds((call.argument<Number>("atLeast") ?: throw IllegalArgumentException("atLeast")).toLong())
                null
            }
            "queueRestore" -> background(result) {
                val rows = (call.argument<List<Map<*, *>>>("messages") ?: throw IllegalArgumentException("messages"))
                require(rows.size <= MAX_RESTORE) { "too many messages" }
                // A row that fails a check is skipped; the others go in.
                queue.restoreEvents(rows.map(CaptureQueue.RestoredEvent::orNull))
            }
            "queueReserveBlock" -> background(result) {
                queue.reserveBlock((call.argument<Number>("count") ?: throw IllegalArgumentException("count")).toLong())
            }
            "queueExport" -> background(result) {
                queue.exportEvents(
                    (call.argument<Number>("after") ?: throw IllegalArgumentException("after")).toLong(),
                    call.limit(),
                )
            }
            // Unicode NFC of a passphrase (java.text.Normalizer; Dart has none).
            "textNfc" -> background(result) {
                SecretSlots.normalise(call.argument<String>("text") ?: throw IllegalArgumentException("text"))
            }

            // --- Receipts (T19) ---------------------------------------------

            // UI only: the camera, the photo picker or the document picker.
            "receiptPick" -> {
                val act = activity
                if (act == null) {
                    result.error("NO_ACTIVITY", "UI only", null)
                    return
                }
                Receipts.pick(act, call.argument<String>("source") ?: "", result)
            }
            // Jobs: the bytes to store (a photo prepared, a PDF as it is).
            "receiptPrepare" -> background(result, receiptIo) {
                Receipts.prepare(
                    context,
                    call.argument<String>("uri") ?: throw IllegalArgumentException("uri"),
                    call.argument<String>("mime"),
                )
            }
            "receiptRelease" -> background(result) {
                Receipts.release(context, call.argument<String>("uri") ?: throw IllegalArgumentException("uri"))
                null
            }
            "receiptSweep" -> background(result) {
                val keep = call.argument<List<String>>("keep") ?: emptyList()
                require(keep.size <= MAX_RECEIPT_KEEP) { "too many" }
                Receipts.sweep(context, keep)
                null
            }
            // The in-app PDF viewer: decrypted bytes in, pages out as PNG.
            "receiptPdfOpen" -> background(result, receiptIo) {
                Receipts.viewerOpen(context, call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("bytes"))
            }
            "receiptPdfPage" -> background(result, receiptIo) {
                Receipts.viewerPage(
                    call.argument<Int>("page") ?: throw IllegalArgumentException("page"),
                    call.argument<Int>("width") ?: throw IllegalArgumentException("width"),
                )
            }
            "receiptPdfClose" -> background(result, receiptIo) {
                Receipts.viewerClose()
                null
            }
            // UI only, on the owner's tap: share one receipt.
            "receiptShare" -> {
                val act = activity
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

            "appVersion" -> background(result) {
                context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: ""
            }

            else -> result.notImplemented()
        }
    }

    /** The app's notification settings (app details below Android 8). */
    private fun notificationSettings(): android.content.Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            android.content.Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, context.packageName)
        } else {
            android.content.Intent(
                android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                android.net.Uri.fromParts("package", context.packageName, null),
            )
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

/** Copies a picked model on a background thread and completes the Dart call. */
fun importPickedModel(context: Context, uri: android.net.Uri, result: MethodChannel.Result) {
    val main = Handler(Looper.getMainLooper())
    Thread {
        try {
            val name = LlmEngine.import(context, uri)
            main.post { result.success(name) }
        } catch (e: IllegalArgumentException) {
            main.post { result.error("BAD_MODEL", e.message, null) }
        } catch (e: Exception) {
            Log.e("MoneyLlm", "import failed: ${e.javaClass.simpleName}")
            main.post { result.error("FAILED", e.javaClass.simpleName, null) }
        }
    }.start()
}
