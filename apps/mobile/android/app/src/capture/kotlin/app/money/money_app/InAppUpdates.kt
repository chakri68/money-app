package app.money.money_app

import android.app.Activity
import com.google.android.play.core.appupdate.AppUpdateInfo
import com.google.android.play.core.appupdate.AppUpdateManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.InstallStateUpdatedListener
import com.google.android.play.core.install.model.AppUpdateType
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Google Play in-app updates (capture flavour: the only build on Play).
 * Dart decides (`lib/app/updates/app_updates.dart`); this only asks Play and
 * starts Play's own flows. Play answers over IPC to the Play Store app, so
 * the app needs no network permission of its own.
 *
 * A copy installed from GitHub (same package, same key) gets "not
 * available" or an error from Play (not the installer): every failure is
 * answered as null / false, never logged.
 */
object InAppUpdates {
    const val CHANNEL = "money/updates"
    const val UPDATE_REQUEST = 4301

    private var manager: AppUpdateManager? = null
    private var channel: MethodChannel? = null
    private var activity: Activity? = null

    /** Download progress of a flexible update, pushed to Dart. */
    private val listener = InstallStateUpdatedListener { state ->
        channel?.invokeMethod(
            "state",
            mapOf(
                "status" to state.installStatus(),
                "bytes" to state.bytesDownloaded(),
                "total" to state.totalBytesToDownload(),
            ),
        )
    }

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        detach()
        this.activity = activity
        val m = runCatching { AppUpdateManagerFactory.create(activity.applicationContext) }.getOrNull()
        manager = m
        m?.let { runCatching { it.registerListener(listener) } }
        channel = MethodChannel(messenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                val mgr = manager
                if (mgr == null) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "check" -> withInfo(mgr, result) { info -> result.success(describe(info)) }
                    "startFlexible" -> withInfo(mgr, result) { info -> result.success(start(mgr, info, AppUpdateType.FLEXIBLE)) }
                    "startImmediate" -> withInfo(mgr, result) { info -> result.success(start(mgr, info, AppUpdateType.IMMEDIATE)) }
                    "complete" -> {
                        // Play restarts the app into the new version.
                        runCatching {
                            mgr.completeUpdate()
                                .addOnSuccessListener { result.success(true) }
                                .addOnFailureListener { result.success(false) }
                        }.onFailure { result.success(false) }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** Play's answer, fresh each time (an [AppUpdateInfo] starts one flow only). */
    private fun withInfo(mgr: AppUpdateManager, result: MethodChannel.Result, then: (AppUpdateInfo) -> Unit) {
        runCatching {
            mgr.appUpdateInfo
                .addOnSuccessListener { info -> runCatching { then(info) }.onFailure { result.success(null) } }
                .addOnFailureListener { result.success(null) }
        }.onFailure { result.success(null) }
    }

    private fun describe(info: AppUpdateInfo): Map<String, Any?> = mapOf(
        "availability" to info.updateAvailability(),
        "status" to info.installStatus(),
        "flexible" to info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE),
        "immediate" to info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE),
        "priority" to info.updatePriority(),
        "staleness" to info.clientVersionStalenessDays(),
        "bytes" to info.bytesDownloaded(),
        "total" to info.totalBytesToDownload(),
    )

    private fun start(mgr: AppUpdateManager, info: AppUpdateInfo, type: Int): Boolean {
        val a = activity ?: return false
        val options = AppUpdateOptions.defaultOptions(type)
        if (!info.isUpdateTypeAllowed(options)) return false
        return runCatching { mgr.startUpdateFlowForResult(info, a, options, UPDATE_REQUEST) }.getOrDefault(false)
    }

    /** Play's flow came back (accepted, cancelled or failed): Dart checks again on its next resume. */
    fun onActivityResult(requestCode: Int): Boolean = requestCode == UPDATE_REQUEST

    fun detach() {
        manager?.let { runCatching { it.unregisterListener(listener) } }
        manager = null
        channel?.setMethodCallHandler(null)
        channel = null
        activity = null
    }
}
