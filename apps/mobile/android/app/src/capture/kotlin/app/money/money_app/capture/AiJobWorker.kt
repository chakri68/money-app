package app.money.money_app.capture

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
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Long-running local-model job ("formats" or "selftest") that survives the UI:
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
         * Job kind -> lane. Lanes run independently: applying rules (no model)
         * can run while the model is reading formats. One job per lane.
         */
        private val LANES = mapOf(
            "read" to "model",
            "formats" to "model",
            "selftest" to "model",
            "apply" to "rules",
            "applyVerified" to "rules",
        )
        val KINDS = LANES.keys

        private fun unique(lane: String) = "money.ai.$lane"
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
            val lane = LANES[kind] ?: throw IllegalArgumentException("unknown job")
            val wm = WorkManager.getInstance(context)
            val mode = if (kind == "read" && now) MODE_NOW else MODE_AUTO
            val active = active(context, lane)
            if (active != null && !active.waiting) return false
            progress.remove(lane)
            if (active == null) {
                wm.enqueueUniqueWork(unique(lane), ExistingWorkPolicy.KEEP, request(kind, mode))
            } else {
                wm.enqueueUniqueWork(unique(lane), ExistingWorkPolicy.REPLACE, request(kind, mode))
                if (kind != "read") {
                    wm.enqueueUniqueWork(
                        unique(lane), ExistingWorkPolicy.APPEND_OR_REPLACE, request("read", MODE_BACKLOG),
                    )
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

        fun cancel(context: Context, kind: String) {
            val lane = LANES[kind] ?: throw IllegalArgumentException("unknown job")
            WorkManager.getInstance(context).cancelUniqueWork(unique(lane))
        }

        private fun active(context: Context, lane: String): WorkInfo? =
            WorkManager.getInstance(context).getWorkInfosForUniqueWork(unique(lane)).get()
                .firstOrNull { it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.RUNNING }

        private val WorkInfo.kind get() = tags.firstOrNull { it.startsWith("kind:") }?.removePrefix("kind:")

        /** A read queued to wait for charging and screen off. */
        private val WorkInfo.waiting get() = state == WorkInfo.State.ENQUEUED && WAITING_TAG in tags

        /** Running/queued jobs: [{kind, done, total, waiting}]. */
        fun status(context: Context): List<Map<String, Any?>> =
            LANES.values.toSet().mapNotNull { lane ->
                val w = active(context, lane) ?: return@mapNotNull null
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
        foreground = try {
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
        val finished = done.await(6, TimeUnit.HOURS)
        main.post { engine?.destroy(); engine = null }
        // Free the model's GPU memory and RAM until the next model job.
        if (lane == "model") runCatching { LlmEngine.close() }
        Log.i("MoneyLlm", "job $kind finished=$finished stopped=$isStopped deferred=$deferred")
        if (finished && deferred && !isStopped) runCatching { waitAgain(applicationContext) }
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
            "read" -> "Reading messages with AI"
            "formats" -> "Reading message formats"
            else -> "Applying confirmed formats"
        }
        val launch = applicationContext.packageManager
            .getLaunchIntentForPackage(applicationContext.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val n = NotificationCompat.Builder(applicationContext, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_popup_sync)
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
