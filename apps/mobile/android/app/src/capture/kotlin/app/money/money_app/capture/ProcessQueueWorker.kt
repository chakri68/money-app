package app.money.money_app.capture

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Drains the capture queue by running the Dart `backgroundMain` entrypoint in
 * a headless Flutter engine. One parser, in Dart; Kotlin only stores.
 */
class ProcessQueueWorker(context: Context, params: WorkerParameters) :
    Worker(context, params) {

    companion object {
        private const val UNIQUE = "money.capture.process"

        fun schedule(context: Context) {
            // APPEND_OR_REPLACE: an SMS arriving mid-run still gets a follow-up run.
            WorkManager.getInstance(context).enqueueUniqueWork(
                UNIQUE,
                ExistingWorkPolicy.APPEND_OR_REPLACE,
                OneTimeWorkRequestBuilder<ProcessQueueWorker>().build(),
            )
        }
    }

    override fun doWork(): Result {
        val started = System.currentTimeMillis()
        val done = CountDownLatch(1)
        val main = Handler(Looper.getMainLooper())
        var engine: FlutterEngine? = null

        main.post {
            try {
                val loader = FlutterInjector.instance().flutterLoader()
                loader.startInitialization(applicationContext)
                loader.ensureInitializationComplete(applicationContext, null)
                val e = FlutterEngine(applicationContext)
                engine = e
                CaptureMethodHandler(applicationContext, null, onBackgroundDone = { done.countDown() })
                    .attach(e.dartExecutor.binaryMessenger)
                e.dartExecutor.executeDartEntrypoint(
                    DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundMain"),
                )
            } catch (ex: Exception) {
                Log.e("MoneyCapture", "headless engine failed: ${ex.javaClass.simpleName}")
                done.countDown()
            }
        }

        val finished = done.await(60, TimeUnit.SECONDS)
        main.post { engine?.destroy() }
        Log.i("MoneyCapture", "worker ran ${System.currentTimeMillis() - started}ms finished=$finished")
        // New messages get the model's reading (ADR-003). No-op if the model is busy;
        // a running read job picks new messages up before it ends.
        if (finished) runCatching { AiJobWorker.start(applicationContext, "read") }
        return if (finished) Result.success() else Result.retry()
    }
}
