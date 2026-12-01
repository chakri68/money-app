package app.money.money_app

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** core flavor: no SMS capture. Dart sees supported=false. */
object CaptureBridge {
    fun attach(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "money/capture").setMethodCallHandler { call, result ->
            when (call.method) {
                "capabilities" -> result.success(mapOf("supported" to false))
                else -> result.error("UNSUPPORTED", "Capture is not in this build", null)
            }
        }
    }

    fun onPermissionsResult(requestCode: Int, grantResults: IntArray) {}

    fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: android.content.Intent?) {}
}
