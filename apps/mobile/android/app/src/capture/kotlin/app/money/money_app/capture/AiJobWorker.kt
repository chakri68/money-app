package app.money.money_app.capture

import app.money.money_app.PerfLog
import app.money.money_app.R
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.OneTimeWorkRequest
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Long-running local-model job ("formats", "selftest", Ask's "question", a receipt's "receipt", F3's "notesTry") that survives the UI:
 * scrolling, leaving the app, screen off, and process death (WorkManager
 * re-runs it; the Dart side skips work already saved). Runs as a foreground
 * job with a progress notification; WorkManager holds a wake lock meanwhile.
 *
 * The work itself is Dart (`aiJobMain`) in a headless engine, as for SMS.
 *
 * Polite long reads: a read runs in a *mode* (passed to Dart). "auto" (the
 * triggers: app start, after the queue worker, the Read button) has no
 * constraints; Dart reads a few messages at once, but a backlog only while
 * charging with the screen off, and otherwise calls `jobDefer`. The read is
 * then queued again as "backlog": it requires charging (plugged in) and starts
 * after [requeueDelayMinutes]; a screen-off receiver (while the process lives)
 * starts it at once. "now" (Read now) ignores the rules.
 *
 * A backlog run usually starts with the app in the background, where Android
 * 12+ refuses a foreground service: it then runs as a plain job, without a
 * notification, until the system stops it (about 10 minutes); WorkManager
 * runs it again later and saved readings make it resume.
 *
 * Light jobs (F6, [LIGHT]: insights, digest, reminders, nudgeFlush, ask,
 * nudgeAction, widget, backup, restore, receipts, receiptsCleanup, statementImport) run here too, each in its own lane (unique work per kind): seconds of Dart over
 * saved state, no model, no foreground notification, no constraints. They
 * are scheduled with [schedule] (a time, or "soon" for a chained insights
 * run) and never started by a screen.
 */
class AiJobWorker(context: Context, params: WorkerParameters) : Worker(context, params) {

    companion object {
        private const val CHANNEL = "ai_jobs"
        private const val KIND = "kind"
        private const val MODE = "mode"

        const val MODE_AUTO = "auto"
        const val MODE_NOW = "now"
        const val MODE_BACKLOG = "backlog"

        /** A backlog read waiting while the screen is on looks again this often. */
        const val BACKLOG_RECHECK_MINUTES = 10L

        /**
         * Every re-queue waits at least this long, so a read that cannot run
         * (e.g. the system and the job disagree on "charging") never loops.
         */
        const val REQUEUE_MIN_DELAY_MINUTES = 2L

        /** Delay of a re-queued backlog read. The screen-off receiver skips it. */
        fun requeueDelayMinutes(screenOn: Boolean): Long =
            if (screenOn) BACKLOG_RECHECK_MINUTES else REQUEUE_MIN_DELAY_MINUTES

        /** Tag of a read waiting for charging and screen off. */
        const val WAITING_TAG = "mode:backlog"

        /**
         * A light run due within [CHAIN_DELAY_SECONDS] (chained after a change,
         * or due now): listed in [status] while it waits, so the app's job
         * poll keeps going and sees it end (the screens reload after it).
         */
        const val SOON_TAG = "light:soon"

        /**
         * Job kind -> lane. Lanes run independently: applying rules (no model)
         * can run while the model is reading formats. One job per lane.
         */
        private val LANES = mapOf(
            "read" to "model",
            "formats" to "model",
            "selftest" to "model",
            // Ask (T18): the model reads one question; one engine at a time,
            // so a running read makes the sheet's start return busy.
            "question" to "model",
            // F2: a receipt read into items by the model (or text
            // recognition); started by the "Split by items" sheet.
            "receipt" to "model",
            // F3: draft notes for the model tried on recent payments (the
            // notes pass only); started by the "Notes for the model" page.
            "notesTry" to "model",
            "apply" to "rules",
            "applyVerified" to "rules",
            // Light jobs (F6): one lane each, so a scheduled one never
            // blocks another. Names are Dart's `JobKind`.
            "insights" to "insights",
            "digest" to "digest",
            "reminders" to "reminders",
            "nudgeFlush" to "nudgeFlush",
            "ask" to "ask",
            "nudgeAction" to "nudgeAction",
            "unusual" to "unusual",
            "widget" to "widget",
            "backup" to "backup",
            "restore" to "restore",
            "receipts" to "receipts",
            "receiptsCleanup" to "receiptsCleanup",
            // F4e: a statement import's rows decided (or an import undone),
            // in batches; its work is in the ledger, never in input data.
            "statementImport" to "statementImport",
        )
        val KINDS = LANES.keys

        /** Light jobs: no foreground notification, no model, run at a time. */
        val LIGHT = setOf("insights", "digest", "reminders", "nudgeFlush", "ask", "nudgeAction", "unusual", "widget", "backup", "restore", "receipts", "receiptsCleanup", "statementImport")

        /** A chained insights run waits this long, so a burst of passes makes one run. */
        const val CHAIN_DELAY_SECONDS = 10L

        /** A light job's engine gets this long, then the run counts as failed (retried). */
        const val LIGHT_TIMEOUT_MINUTES = 10L

        /** A light job is never scheduled further ahead than this. */
        const val MAX_SCHEDULE_DAYS = 8L

        private fun unique(lane: String) = "money.ai.$lane"

        /**
         * The lane of a job a screen may start or stop ([start], [cancel]):
         * not a light job, which is only scheduled ([schedule]).
         */
        fun screenLane(kind: String): String {
            val lane = LANES[kind] ?: throw IllegalArgumentException("unknown job")
            require(kind !in LIGHT) { "light job" }
            return lane
        }

        /** The unique work name of [kind]'s lane. */
        fun uniqueName(kind: String): String =
            unique(LANES[kind] ?: throw IllegalArgumentException("unknown job"))
        private fun notificationId(lane: String) = if (lane == "model") 7301 else 7302

        /** lane -> (done, total) as last reported by Dart. */
        private val progress = java.util.concurrent.ConcurrentHashMap<String, IntArray>()

        /**
         * The work request for [kind] in [mode]. Only a backlog read waits:
         * it requires charging, and starts after [delayMinutes].
         */
        fun request(kind: String, mode: String = MODE_AUTO, delayMinutes: Long = 0): OneTimeWorkRequest {
            val b = OneTimeWorkRequestBuilder<AiJobWorker>()
                .setInputData(Data.Builder().putString(KIND, kind).putString(MODE, mode).build())
                .addTag("kind:$kind")
            if (kind == "read" && mode == MODE_BACKLOG) {
                b.setConstraints(Constraints.Builder().setRequiresCharging(true).build())
                    .addTag(WAITING_TAG)
                if (delayMinutes > 0) b.setInitialDelay(delayMinutes, TimeUnit.MINUTES)
            }
            return b.build()
        }

        /**
         * Starts a job unless its lane is busy. A read waiting for charging and
         * screen off gives way: a read replaces it (it reads new messages at
         * once, or everything with [now], and waits again if it must); another
         * model job runs first and the read waits again after it.
         * Blocking: call off the main thread.
         */
        fun start(context: Context, kind: String, now: Boolean = false): Boolean {
            val lane = screenLane(kind)
            val wm = WorkManager.getInstance(context)
            val mode = if (kind == "read" && now) MODE_NOW else MODE_AUTO
            val active = active(context, lane)
            if (active != null && !active.waiting) {
                // A message arriving while a receipt or a question holds the
                // model (F2 fix wave I4): its read is chained after that job,
                // so it is not left for the next message or app start.
                val queued = WorkManager.getInstance(context).getWorkInfosForUniqueWork(unique(lane)).get()
                    .filter { it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.BLOCKED }
                    .map { LaneWork(it.id, it.kind, it.state, WAITING_TAG in it.tags) }
                if (chainReadAfter(kind, active.kind, queued)) {
                    wm.enqueueUniqueWork(unique(lane), ExistingWorkPolicy.APPEND_OR_REPLACE, request("read", MODE_AUTO))
                }
                return false
            }
            progress.remove(lane)
            if (active == null) {
                wm.enqueueUniqueWork(unique(lane), ExistingWorkPolicy.KEEP, request(kind, mode))
            } else {
                wm.enqueueUniqueWork(unique(lane), ExistingWorkPolicy.REPLACE, request(kind, mode))
                readAfterReplacingWaitingRead(kind)?.let {
                    wm.enqueueUniqueWork(unique(lane), ExistingWorkPolicy.APPEND_OR_REPLACE, request("read", it))
                }
            }
            return true
        }

        /**
         * Queues the read again, after the running one, to wait for charging
         * and screen off; with the screen on it looks again after
         * [BACKLOG_RECHECK_MINUTES] (or at screen off, see [watchScreenOff]).
         */
        private fun waitAgain(context: Context) {
            val delay = requeueDelayMinutes(screenOn(context))
            WorkManager.getInstance(context).enqueueUniqueWork(
                unique("model"),
                ExistingWorkPolicy.APPEND_OR_REPLACE,
                request("read", MODE_BACKLOG, delay),
            )
            watchScreenOff(context)
        }

        @Volatile private var screenWatch: BroadcastReceiver? = null

        /**
         * While this process lives, the screen going off starts a waiting read
         * without its recheck delay (it still needs charging).
         */
        @Synchronized
        private fun watchScreenOff(context: Context) {
            if (screenWatch != null) return
            val app = context.applicationContext
            val r = object : BroadcastReceiver() {
                override fun onReceive(c: Context, i: Intent) {
                    Thread { runCatching { wakeWaitingRead(app) } }.start()
                }
            }
            ContextCompat.registerReceiver(
                app, r, IntentFilter(Intent.ACTION_SCREEN_OFF), ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            screenWatch = r
        }

        private fun wakeWaitingRead(context: Context) {
            val infos = WorkManager.getInstance(context).getWorkInfosForUniqueWork(unique("model")).get()
            if (infos.any { it.state == WorkInfo.State.RUNNING }) return
            if (infos.none { it.waiting }) return
            WorkManager.getInstance(context).enqueueUniqueWork(
                unique("model"), ExistingWorkPolicy.REPLACE, request("read", MODE_BACKLOG),
            )
        }

        fun screenOn(context: Context): Boolean =
            context.getSystemService(android.os.PowerManager::class.java)?.isInteractive ?: true

        /**
         * Plugged in. Not the battery's "charging" status: the system's charging
         * constraint also counts a plugged phone that holds its charge (Pixel
         * Adaptive Charging, 80% limit), and the two must agree.
         */
        fun charging(context: Context): Boolean {
            val i = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return false
            return i.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0
        }

        /**
         * The read queued after a [kind] job that replaced a read waiting for
         * charging and screen off (F2 fix wave 2, R2): an auto read, which
         * reads messages that came meanwhile at once and waits for charging
         * again by itself for a backlog. A backlog read there would hold
         * every message that arrives during the job until charging, and a
         * read asked for meanwhile could not be put ahead of it: cancelling
         * the queued backlog read and appending (APPEND_OR_REPLACE) makes
         * WorkManager delete the whole chain, the running job's record
         * included, because a leaf of it was cancelled.
         */
        fun readAfterReplacingWaitingRead(kind: String): String? = if (kind != "read") MODE_AUTO else null

        /**
         * Whether a [kind] start refused because [running] holds the lane
         * queues a read after it: a read asked for while another kind of
         * model job runs, unless a read that does not wait for charging is
         * already queued ([queued]; a backlog read queued there would hold a
         * new message until charging).
         */
        fun chainReadAfter(kind: String, running: String?, queued: List<LaneWork>): Boolean =
            kind == "read" && running != null && running != "read" && queued.none { it.kind == "read" && !it.waiting }

        /**
         * Whether a [kind] model job that was stopped (Stop in its
         * notification, the sheet's Stop, the system) queues a read when its
         * call has returned (F2 fix wave 2, R4 and R5): a stop also cancels
         * a read chained after it; queued again here, once the stopped job's
         * own model call is over, as an auto read (never a backlog one,
         * R6). A stopped read queues nothing: the owner stopped reading.
         */
        fun readAfterStop(kind: String, lane: String, stopped: Boolean): Boolean =
            stopped && lane == "model" && kind != "read"

        /** A model-lane work as [cancelPlan] sees it. */
        data class LaneWork(val id: java.util.UUID?, val kind: String?, val state: WorkInfo.State, val waiting: Boolean)
        // waiting: a backlog read (tagged to wait for charging and screen off).

        /**
         * What stopping [kind] does on its lane: the works of that kind
         * still to finish are cancelled, and only those (F2 fix wave I1: a
         * receipt stopped while an SMS read holds the lane never cancels
         * the read). Cancelling a work also cancels the works chained after
         * it: the stopped job queues a read again itself once its model call
         * has returned ([readAfterStop]).
         */
        fun cancelPlan(kind: String, works: List<LaneWork>): List<LaneWork> = works.filter {
            it.kind == kind &&
                (it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.RUNNING || it.state == WorkInfo.State.BLOCKED)
        }

        fun cancel(context: Context, kind: String) {
            val lane = screenLane(kind)
            val wm = WorkManager.getInstance(context)
            val works = wm.getWorkInfosForUniqueWork(unique(lane)).get()
                .map { LaneWork(it.id, it.kind, it.state, WAITING_TAG in it.tags) }
            for (w in cancelPlan(kind, works)) wm.cancelWorkById(w.id!!).result.get()
        }

        /** The work request of light [kind], starting after [delayMillis]. */
        fun lightRequest(kind: String, delayMillis: Long): OneTimeWorkRequest {
            require(kind in LIGHT) { "not a light job" }
            val b = OneTimeWorkRequestBuilder<AiJobWorker>()
                .setInputData(Data.Builder().putString(KIND, kind).putString(MODE, MODE_AUTO).build())
                .addTag("kind:$kind")
            if (delayMillis <= TimeUnit.SECONDS.toMillis(CHAIN_DELAY_SECONDS)) b.addTag(SOON_TAG)
            if (delayMillis > 0) b.setInitialDelay(delayMillis, TimeUnit.MILLISECONDS)
            return b.build()
        }

        /**
         * A light job counts as busy in [status] while it runs, or while one
         * due soon ([SOON_TAG]) waits: one scheduled for tonight is not busy.
         */
        fun lightListed(state: WorkInfo.State, tags: Set<String>): Boolean =
            state == WorkInfo.State.RUNNING ||
                ((state == WorkInfo.State.ENQUEUED || state == WorkInfo.State.BLOCKED) && SOON_TAG in tags)

        /**
         * How to enqueue a light job given the states of its unique work, or
         * null to leave it: while one runs, a new one is queued after it
         * (APPEND_OR_REPLACE: a job scheduling its own next run, or a change
         * during a run, is not lost), unless one is queued after it already
         * (a scheduled job finds nothing due if its time moved, and schedules
         * the right one); a pending one is replaced (its time changed), except
         * that a chained run ([soon]) leaves a pending one, which will see the
         * change.
         */
        fun enqueuePolicy(states: Collection<WorkInfo.State>, soon: Boolean): ExistingWorkPolicy? {
            val running = WorkInfo.State.RUNNING in states
            val pending = WorkInfo.State.ENQUEUED in states || WorkInfo.State.BLOCKED in states
            return when {
                running && pending -> null
                running -> ExistingWorkPolicy.APPEND_OR_REPLACE
                pending && soon -> null
                else -> ExistingWorkPolicy.REPLACE
            }
        }

        /**
         * Schedules light [kind] at [atMillis] (epoch; past: now), or, with
         * null, soon ([CHAIN_DELAY_SECONDS]). WorkManager's timing is
         * inexact (Doze may hold it to a maintenance window); pending work
         * survives a reboot. Blocking: call off the main thread.
         */
        @Synchronized
        fun schedule(context: Context, kind: String, atMillis: Long?) {
            require(kind in LIGHT) { "not a light job" }
            val now = System.currentTimeMillis()
            require(atMillis == null || atMillis <= now + TimeUnit.DAYS.toMillis(MAX_SCHEDULE_DAYS)) { "too far ahead" }
            val delay = atMillis?.let { (it - now).coerceAtLeast(0) } ?: TimeUnit.SECONDS.toMillis(CHAIN_DELAY_SECONDS)
            val wm = WorkManager.getInstance(context)
            val name = uniqueName(kind)
            val states = wm.getWorkInfosForUniqueWork(name).get().map { it.state }
            // Synchronized: every engine lives in this process, so two
            // schedule calls never interleave. A run going from ENQUEUED to
            // RUNNING between the look and the enqueue can still be replaced
            // (it is then cancelled while its Dart finishes, and runs again);
            // harmless: runs are idempotent per period and nudges dedupe.
            val policy = enqueuePolicy(states, soon = atMillis == null) ?: return
            wm.enqueueUniqueWork(name, policy, lightRequest(kind, delay))
        }

        /** Light jobs a screen may stop while they run ([stopLight]). */
        val STOPPABLE = setOf("statementImport")

        /**
         * Stops light [kind] (one of [STOPPABLE]): a pending run is dropped,
         * a running one sees [isStopped] (Dart's `jobCancelled`) and ends
         * after its batch, its progress saved. Blocking: off the main thread.
         */
        @Synchronized
        fun stopLight(context: Context, kind: String) {
            require(kind in STOPPABLE) { "not stoppable" }
            WorkManager.getInstance(context).cancelUniqueWork(uniqueName(kind)).result.get()
        }

        /** Drops a pending run of light [kind]; a running one finishes. */
        @Synchronized
        fun unschedule(context: Context, kind: String) {
            require(kind in LIGHT) { "not a light job" }
            val wm = WorkManager.getInstance(context)
            wm.getWorkInfosForUniqueWork(uniqueName(kind)).get()
                .filter { it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.BLOCKED }
                .forEach { wm.cancelWorkById(it.id) }
        }

        private fun active(context: Context, lane: String): WorkInfo? =
            WorkManager.getInstance(context).getWorkInfosForUniqueWork(unique(lane)).get()
                .firstOrNull { it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.RUNNING }

        private fun listedLight(context: Context, lane: String): WorkInfo? =
            WorkManager.getInstance(context).getWorkInfosForUniqueWork(unique(lane)).get()
                .let { infos -> infos.firstOrNull { it.state == WorkInfo.State.RUNNING } ?: infos.firstOrNull { lightListed(it.state, it.tags) } }

        private val WorkInfo.kind get() = tags.firstOrNull { it.startsWith("kind:") }?.removePrefix("kind:")

        /** A read queued to wait for charging and screen off. */
        private val WorkInfo.waiting get() = state == WorkInfo.State.ENQUEUED && WAITING_TAG in tags

        /**
         * Running/queued jobs: [{kind, done, total, waiting}]. A light job
         * counts while it runs or waits to run soon ([lightListed]).
         */
        fun status(context: Context): List<Map<String, Any?>> =
            LANES.values.toSet().mapNotNull { lane ->
                val w = (if (lane in LIGHT) listedLight(context, lane) else active(context, lane))
                    ?: return@mapNotNull null
                val kind = w.kind ?: return@mapNotNull null
                val p = progress[lane] ?: intArrayOf(0, 0)
                mapOf("kind" to kind, "done" to p[0], "total" to p[1], "waiting" to w.waiting)
            }
    }

    @Volatile private var engine: FlutterEngine? = null

    override fun doWork(): Result {
        val kind = inputData.getString(KIND)?.takeIf { it in KINDS } ?: return Result.failure()
        val mode = inputData.getString(MODE) ?: MODE_AUTO
        this.kind = kind
        // A waiting read that came due with the screen on waits again, cheaply:
        // no engine, no model.
        if (mode == MODE_BACKLOG && screenOn(applicationContext)) {
            waitAgain(applicationContext)
            return Result.success()
        }
        progress[lane] = intArrayOf(0, 0)
        // A light job takes seconds: no notification.
        foreground = kind !in LIGHT && try {
            setForegroundAsync(foregroundInfo(0, 0)).get()
            true
        } catch (e: Exception) {
            // Still runs, as a plain job (e.g. a backlog read started in the
            // background on Android 12+): the system may stop it after ~10 min.
            Log.w("MoneyLlm", "foreground refused: ${e.javaClass.simpleName}")
            false
        }

        val done = CountDownLatch(1)
        val main = Handler(Looper.getMainLooper())
        main.post {
            try {
                val loader = FlutterInjector.instance().flutterLoader()
                loader.startInitialization(applicationContext)
                loader.ensureInitializationComplete(applicationContext, null)
                val e = FlutterEngine(applicationContext)
                engine = e
                CaptureMethodHandler(
                    applicationContext,
                    null,
                    onBackgroundDone = { done.countDown() },
                    job = this,
                ).attach(e.dartExecutor.binaryMessenger)
                // Timing lines from jobs too (a statement import's decide
                // and undo, measured on the phone; PERF-1's filter).
                MethodChannel(e.dartExecutor.binaryMessenger, PerfLog.CHANNEL).setMethodCallHandler { call, result ->
                    when (call.method) {
                        "log" -> result.success(PerfLog.log(call.arguments as? String))
                        "processMs" -> result.success(PerfLog.processMs())
                        else -> result.notImplemented()
                    }
                }
                e.dartExecutor.executeDartEntrypoint(
                    DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "aiJobMain"),
                    listOf(kind, mode),
                )
            } catch (ex: Exception) {
                Log.e("MoneyLlm", "job engine failed: ${ex.javaClass.simpleName}")
                done.countDown()
            }
        }

        // Dart polls isStopped between items, so a cancel (or the system's
        // timeout) ends within one item; that item is saved or read again later.
        // A light job takes seconds: a hung engine must not hold one of
        // WorkManager's few threads (the system stops plain jobs at ~10 min).
        val finished = if (kind in LIGHT) done.await(LIGHT_TIMEOUT_MINUTES, TimeUnit.MINUTES) else done.await(6, TimeUnit.HOURS)
        main.post { engine?.destroy(); engine = null }
        // Free the model's GPU memory and RAM until the next model job.
        if (lane == "model") runCatching { LlmEngine.close() }
        Log.i("MoneyLlm", "job $kind finished=$finished stopped=$isStopped deferred=$deferred")
        if (finished && deferred && !isStopped) runCatching { waitAgain(applicationContext) }
        // A stopped receipt or question: the read its stop cancelled, now
        // that its model call is over (not while it still holds the model).
        if (readAfterStop(kind, lane, isStopped)) {
            runCatching {
                WorkManager.getInstance(applicationContext).enqueueUniqueWork(
                    unique(lane), ExistingWorkPolicy.APPEND_OR_REPLACE, request("read", MODE_AUTO),
                )
            }
        }
        return if (finished) Result.success() else Result.retry()
    }

    private var kind = "formats"
    private val lane get() = LANES.getValue(kind)

    @Volatile private var deferred = false
    @Volatile private var foreground = false

    /** Called from Dart: a backlog read stopped to wait for charging and screen off. */
    fun defer() {
        deferred = true
    }

    /** Called from Dart through the channel. */
    fun reportProgress(done: Int, total: Int) {
        progress[lane] = intArrayOf(done, total)
        if (foreground) setForegroundAsync(foregroundInfo(done, total))
    }

    private fun foregroundInfo(done: Int, total: Int): ForegroundInfo {
        val nm = applicationContext.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Local model", NotificationManager.IMPORTANCE_LOW),
            )
        }
        val title = when (kind) {
            "selftest" -> "Testing local model"
            "question" -> "Reading your question"
            "receipt" -> "Reading a receipt"
            "notesTry" -> "Trying your notes"
            "read" -> "Reading messages with AI"
            "formats" -> "Reading message formats"
            else -> "Applying confirmed formats"
        }
        val launch = applicationContext.packageManager
            .getLaunchIntentForPackage(applicationContext.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val n = NotificationCompat.Builder(applicationContext, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_money)
            .setContentTitle(title)
            .setContentText(if (total > 0) "$done of $total" else "Starting…")
            .setProgress(total, done, total == 0)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(launch?.let {
                PendingIntent.getActivity(applicationContext, 0, it, PendingIntent.FLAG_IMMUTABLE)
            })
            .addAction(
                0,
                "Stop",
                WorkManager.getInstance(applicationContext).createCancelPendingIntent(id),
            )
            .build()
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ForegroundInfo(notificationId(lane), n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            ForegroundInfo(notificationId(lane), n)
        }
    }
}
