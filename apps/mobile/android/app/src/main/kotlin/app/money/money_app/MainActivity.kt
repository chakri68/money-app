package app.money.money_app

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var links: MethodChannel? = null

    /** A link waiting for Dart: the launching one, or one that came before Dart asked. */
    private var pendingLink: String? = null

    /** Dart asked for the launching link: later ones are pushed to it. */
    private var dartReady = false

    /** The app lock's prompt and window flags (T15). */
    private var lock: AppLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // A recreated activity (rotation, process restore) does not open its
        // launching link again.
        if (savedInstanceState == null) pendingLink = Links.from(intent)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Flavor-specific: core answers "unsupported", capture wires SMS capture.
        CaptureBridge.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        // The app lock and window privacy, both flavors (T15).
        lock = AppLock(this).apply { attach(flutterEngine.dartExecutor.binaryMessenger) }
        // People from contacts, both flavors (no contacts permission).
        ContactPicker.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        // money:// links, both flavors: Dart parses them (AppRoute).
        links = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, Links.CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "initialLink" -> {
                        dartReady = true
                        result.success(pendingLink)
                        pendingLink = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = Links.from(intent) ?: return
        if (dartReady) links?.invokeMethod("open", link) else pendingLink = link
    }

    override fun onPause() {
        // Before Recents takes its thumbnail (SecureWindow).
        lock?.onPause()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        lock?.onResume()
    }

    override fun onDestroy() {
        lock?.onDestroy()
        lock = null
        CaptureBridge.onDestroy()
        ContactPicker.onDestroy()
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        CaptureBridge.onPermissionsResult(requestCode, grantResults)
    }

    @Deprecated("Activity result API; fine for a single document or contact picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (lock?.onActivityResult(requestCode, resultCode) == true) return
        if (ContactPicker.onActivityResult(this, requestCode, resultCode, data)) return
        CaptureBridge.onActivityResult(this, requestCode, resultCode, data)
    }
}
