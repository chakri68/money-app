package app.money.money_app.capture

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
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
 */
class AiJobWorker(context: Context, params: WorkerParameters) : Worker(context, params) {

    /** Progress as last reported by Dart; read by the UI via [status]. */
    object Progress {
        @Volatile var kind: String? = null
        @Volatile var done = 0
        @Volatile var total = 0
    }

    companion object {
        private const val UNIQUE = "money.ai.job"
        private const val CHANNEL = "ai_jobs"
        private const val NOTIFICATION_ID = 7301
        private const val KIND = "kind"
        val KINDS = setOf("formats", "selftest")

        /** Starts a job unless one is already queued or running. */
        fun start(context: Context, kind: String): Boolean {
            require(kind in KINDS) { "unknown job" }
            if (active(context) != null) return false
            WorkManager.getInstance(context).enqueueUniqueWork(
                UNIQUE,
                ExistingWorkPolicy.KEEP,
                OneTimeWorkRequestBuilder<AiJobWorker>()
                    .setInputData(Data.Builder().putString(KIND, kind).build())
                    .build(),
            )
            return true
        }

        fun cancel(context: Context) {
            WorkManager.getInstance(context).cancelUniqueWork(UNIQUE)
        }

        /** Kind of the queued/running job, or null. Blocking: call off the main thread. */
        fun active(context: Context): String? =
            WorkManager.getInstance(context).getWorkInfosForUniqueWork(UNIQUE).get()
                .firstOrNull { it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.RUNNING }
                ?.let { Progress.kind ?: "starting" }

        fun status(context: Context): Map<String, Any?> {
            val kind = active(context)
            return mapOf(
                "running" to (kind != null),
                "kind" to kind,
                "done" to if (kind != null) Progress.done else 0,
                "total" to if (kind != null) Progress.total else 0,
            )
        }
    }

    @Volatile private var engine: FlutterEngine? = null

    override fun doWork(): Result {
        val kind = inputData.getString(KIND)?.takeIf { it in KINDS } ?: return Result.failure()
        Progress.kind = kind
        Progress.done = 0
        Progress.total = 0
        try {
            setForegroundAsync(foregroundInfo(kind, 0, 0)).get()
        } catch (e: Exception) {
            // Still runs, just without the foreground guarantee.
            Log.w("MoneyLlm", "foreground refused: ${e.javaClass.simpleName}")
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
                    listOf(kind),
                )
            } catch (ex: Exception) {
                Log.e("MoneyLlm", "job engine failed: ${ex.javaClass.simpleName}")
                done.countDown()
            }
        }

        // Dart polls isStopped between items, so a cancel ends within one item.
        val finished = done.await(6, TimeUnit.HOURS)
        main.post { engine?.destroy(); engine = null }
        Progress.kind = null
        Log.i("MoneyLlm", "job $kind finished=$finished stopped=$isStopped")
        return if (finished) Result.success() else Result.retry()
    }

    /** Called from Dart through the channel. */
    fun reportProgress(done: Int, total: Int) {
        Progress.done = done
        Progress.total = total
        setForegroundAsync(foregroundInfo(Progress.kind ?: "formats", done, total))
    }

    private fun foregroundInfo(kind: String, done: Int, total: Int): ForegroundInfo {
        val nm = applicationContext.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Local model", NotificationManager.IMPORTANCE_LOW),
            )
        }
        val title = if (kind == "selftest") "Testing local model" else "Reading message formats"
        val launch = applicationContext.packageManager
            .getLaunchIntentForPackage(applicationContext.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val n = NotificationCompat.Builder(applicationContext, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_popup_sync)
            .setContentTitle(title)
            .setContentText(if (total > 0) "$done of $total" else "Loading model…")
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
            ForegroundInfo(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            ForegroundInfo(NOTIFICATION_ID, n)
        }
    }
}
