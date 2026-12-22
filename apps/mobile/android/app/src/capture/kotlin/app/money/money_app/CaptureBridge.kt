package app.money.money_app

import android.app.Activity
import android.content.pm.PackageManager
import android.content.Intent
import app.money.money_app.capture.AiJobWorker
import app.money.money_app.capture.CaptureMethodHandler
import app.money.money_app.capture.CryptoMigrationWorker
import app.money.money_app.capture.Documents
import app.money.money_app.capture.Receipts
import app.money.money_app.capture.Statements
import app.money.money_app.capture.importPickedModel
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** capture flavor: wires the SMS capture channel into the UI engine. */
object CaptureBridge {
    var pendingPermissionResult: MethodChannel.Result? = null
    var pendingImportResult: MethodChannel.Result? = null
    var pendingNotifyResult: MethodChannel.Result? = null

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        CaptureMethodHandler(activity.applicationContext, activity).attach(messenger)
        // Google Play in-app updates: only this flavour is on Play.
        InAppUpdates.attach(activity, messenger)
        // Cheap no-op once everything is migrated.
        CryptoMigrationWorker.schedule(activity.applicationContext)
        // The model's read (it waits for charging and screen off unless
        // asked). The apply job that brings stored readings in line with the
        // parser and rules starts from Dart once per app start
        // (DeviceSession.catchUp): started here too, Dart found its lane busy
        // and queued a second full pass after it (PERF-1).
        val ctx = activity.applicationContext
        Thread {
            runCatching { AiJobWorker.start(ctx, "read") }
        }.start()
    }

    /** The activity went away with a dialog open: answer what waits for it. */
    fun onDestroy() {
        pendingPermissionResult?.success(false)
        pendingPermissionResult = null
        pendingNotifyResult?.success(false)
        pendingNotifyResult = null
        Documents.onDestroy()
        Receipts.onDestroy()
        Statements.onDestroy()
        InAppUpdates.detach()
    }

    fun onPermissionsResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode == CaptureMethodHandler.NOTIFY_REQUEST) {
            val r = pendingNotifyResult ?: return
            pendingNotifyResult = null
            r.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            return
        }
        if (requestCode != CaptureMethodHandler.PERMISSION_REQUEST) return
        val r = pendingPermissionResult ?: return
        pendingPermissionResult = null
        // First two requested permissions are READ_SMS and RECEIVE_SMS.
        r.success(
            grantResults.size >= 2 &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED &&
                grantResults[1] == PackageManager.PERMISSION_GRANTED,
        )
    }

    fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: Intent?) {
        if (Documents.onActivityResult(activity, requestCode, resultCode, data)) return
        if (Receipts.onActivityResult(activity, requestCode, resultCode, data)) return
        if (Statements.onActivityResult(activity, requestCode, resultCode, data)) return
        if (InAppUpdates.onActivityResult(requestCode)) return
        if (requestCode != CaptureMethodHandler.PICK_MODEL_REQUEST) return
        val r = pendingImportResult ?: return
        pendingImportResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            r.success(null)
            return
        }
        importPickedModel(activity.applicationContext, uri, r)
    }
}
