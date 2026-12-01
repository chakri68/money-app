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

    companion object {
        private const val CHANNEL = "ai_jobs"
        private const val KIND = "kind"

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

        /** Starts a job unless its lane is busy. Blocking: call off the main thread. */
        fun start(context: Context, kind: String): Boolean {
            val lane = LANES[kind] ?: throw IllegalArgumentException("unknown job")
            if (activeKind(context, lane) != null) return false
            progress.remove(lane)
            WorkManager.getInstance(context).enqueueUniqueWork(
                unique(lane),
                ExistingWorkPolicy.KEEP,
                OneTimeWorkRequestBuilder<AiJobWorker>()
                    .setInputData(Data.Builder().putString(KIND, kind).build())
                    .addTag("kind:$kind")
                    .build(),
            )
            return true
        }

        fun cancel(context: Context, kind: String) {
            val lane = LANES[kind] ?: throw IllegalArgumentException("unknown job")
            WorkManager.getInstance(context).cancelUniqueWork(unique(lane))
        }

        private fun activeKind(context: Context, lane: String): String? =
            WorkManager.getInstance(context).getWorkInfosForUniqueWork(unique(lane)).get()
                .firstOrNull { it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.RUNNING }
                ?.tags?.firstOrNull { it.startsWith("kind:") }?.removePrefix("kind:")

        /** Running/queued jobs: [{kind, done, total}]. */
        fun status(context: Context): List<Map<String, Any?>> =
            LANES.values.toSet().mapNotNull { lane ->
                val kind = activeKind(context, lane) ?: return@mapNotNull null
                val p = progress[lane] ?: intArrayOf(0, 0)
                mapOf("kind" to kind, "done" to p[0], "total" to p[1])
            }
    }

    @Volatile private var engine: FlutterEngine? = null

    override fun doWork(): Result {
        val kind = inputData.getString(KIND)?.takeIf { it in KINDS } ?: return Result.failure()
        this.kind = kind
        progress[lane] = intArrayOf(0, 0)
        try {
            setForegroundAsync(foregroundInfo(0, 0)).get()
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
        Log.i("MoneyLlm", "job $kind finished=$finished stopped=$isStopped")
        return if (finished) Result.success() else Result.retry()
    }

    private var kind = "formats"
    private val lane get() = LANES.getValue(kind)

    /** Called from Dart through the channel. */
    fun reportProgress(done: Int, total: Int) {
        progress[lane] = intArrayOf(done, total)
        setForegroundAsync(foregroundInfo(done, total))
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
