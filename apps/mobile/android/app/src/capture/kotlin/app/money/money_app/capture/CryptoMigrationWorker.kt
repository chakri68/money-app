package app.money.money_app.capture

import android.content.Context
import android.util.Log
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters

/** Moves v1 rows to the data-key scheme (see [KeystoreCrypto]); runs until none are left. */
class CryptoMigrationWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    companion object {
        fun schedule(context: Context) {
            WorkManager.getInstance(context).enqueueUniqueWork(
                "money.crypto.migrate",
                ExistingWorkPolicy.KEEP,
                OneTimeWorkRequestBuilder<CryptoMigrationWorker>().build(),
            )
        }
    }

    override fun doWork(): Result = try {
        val t0 = System.currentTimeMillis()
        val n = CaptureQueue.get(applicationContext).migrateToDataKey()
        if (n > 0) Log.i("MoneyCapture", "migrated $n rows in ${System.currentTimeMillis() - t0}ms")
        Result.success()
    } catch (e: Exception) {
        Log.e("MoneyCapture", "migration failed: ${e.javaClass.simpleName}")
        Result.retry()
    }
}
