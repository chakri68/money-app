package app.money.money_app

import android.app.Activity
import android.content.pm.PackageManager
import app.money.money_app.capture.CaptureMethodHandler
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** capture flavor: wires the SMS capture channel into the UI engine. */
object CaptureBridge {
    var pendingPermissionResult: MethodChannel.Result? = null

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        CaptureMethodHandler(activity.applicationContext, activity).attach(messenger)
    }

    fun onPermissionsResult(requestCode: Int, grantResults: IntArray) {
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
}
