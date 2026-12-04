package app.money.money_app

import android.app.Activity
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The app lock's phone side (T15, F9), both flavors, on `money/security`:
 * asks for the phone's own unlock (fingerprint, face or screen lock: never a
 * PIN of the app's own) and keeps the window out of screenshots and Recents
 * ([SecureWindow]). Dart's `AppLock` decides when to ask. The framework's
 * BiometricPrompt (API 29+) or the keyguard's confirm screen (API 24–28):
 * no androidx.biometric dependency (it needs a FragmentActivity).
 *
 * Also tells Dart when the app leaves and comes back ([onStop]/[onStart],
 * the time away by `SystemClock.elapsedRealtime`, which the user cannot set
 * and which counts deep sleep; never while the prompt is up, whose own
 * screen stops the app), and that a setting was written outside Dart (the
 * privacy tile: [prefsChanged]). While locked, system Back is the phone's
 * ([locked], `MainActivity`), so it never pops a page under the lock.
 */
class AppLock(private val activity: Activity, private val onLockedChanged: () -> Unit = {}) {

    companion object {
        const val CHANNEL = "money/security"

        /** The keyguard's confirm screen (API < 29). */
        const val CONFIRM_REQUEST = 7301

        @Volatile private var attached: AppLock? = null

        /** A setting changed outside Dart: the running UI reads its settings again. */
        fun prefsChanged() {
            Handler(Looper.getMainLooper()).post { attached?.channel?.invokeMethod("prefsChanged", null) }
        }
    }

    private var channel: MethodChannel? = null
    private var pending: MethodChannel.Result? = null
    private var cancel: CancellationSignal? = null
    private val away = AwayTracker()
    val window = SecureWindow()

    /** The lock screen (or its cover) shows, as Dart last said. */
    var locked = false
        private set

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "availability" -> result.success(AppLockPolicy.availability(deviceSecure()))
                    "authenticate" -> authenticate(result)
                    "window" -> {
                        val nowLocked = call.argument<Boolean>("locked") == true
                        window.set(
                            activity,
                            lockOn = call.argument<Boolean>("lockOn") == true,
                            locked = nowLocked,
                            hideInRecents = call.argument<Boolean>("hideInRecents") == true,
                        )
                        if (nowLocked != locked) {
                            locked = nowLocked
                            onLockedChanged()
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        attached = this
    }

    /** The activity is going away: a prompt still open answers "cancelled". */
    fun onDestroy() {
        cancel?.cancel()
        cancel = null
        reply(AppLockPolicy.CANCELLED)
        channel?.setMethodCallHandler(null)
        channel = null
        if (attached === this) attached = null
    }

    fun onPause() = window.paused(activity, true)

    fun onResume() = window.paused(activity, false)

    fun onStop() {
        if (away.stopped(SystemClock.elapsedRealtime(), prompting = pending != null)) {
            channel?.invokeMethod("wentAway", null)
        }
    }

    fun onStart() {
        away.started(SystemClock.elapsedRealtime(), prompting = pending != null)?.let {
            channel?.invokeMethod("cameBack", it)
        }
    }

    /** The keyguard's confirm screen answered; true when it was ours. */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != CONFIRM_REQUEST) return false
        reply(if (resultCode == Activity.RESULT_OK) AppLockPolicy.SUCCESS else AppLockPolicy.CANCELLED)
        return true
    }

    private fun deviceSecure(): Boolean =
        activity.getSystemService(KeyguardManager::class.java)?.isDeviceSecure == true

    private fun reply(outcome: String) {
        val r = pending ?: return
        pending = null
        r.success(outcome)
    }

    private fun authenticate(result: MethodChannel.Result) {
        if (pending != null) {
            // One prompt at a time: the second asker is told it did not unlock.
            result.success(AppLockPolicy.FAILED)
            return
        }
        if (!deviceSecure()) {
            result.success(AppLockPolicy.UNAVAILABLE)
            return
        }
        pending = result
        val title = activity.getString(R.string.lock_title)
        val subtitle = activity.getString(R.string.lock_subtitle)
        try {
            when (AppLockPolicy.mode(Build.VERSION.SDK_INT)) {
                AppLockPolicy.Mode.PROMPT -> prompt(title, subtitle, credentialAllowedLegacy = false)
                AppLockPolicy.Mode.PROMPT_LEGACY -> prompt(title, subtitle, credentialAllowedLegacy = true)
                AppLockPolicy.Mode.KEYGUARD -> {
                    @Suppress("DEPRECATION")
                    val intent = activity.getSystemService(KeyguardManager::class.java)
                        ?.createConfirmDeviceCredentialIntent(title, subtitle)
                    if (intent == null) reply(AppLockPolicy.UNAVAILABLE)
                    else {
                        @Suppress("DEPRECATION")
                        activity.startActivityForResult(intent, CONFIRM_REQUEST)
                    }
                }
            }
        } catch (e: Exception) {
            reply(AppLockPolicy.FAILED)
        }
    }

    private fun prompt(title: String, subtitle: String, credentialAllowedLegacy: Boolean) {
        if (Build.VERSION.SDK_INT < 29) return reply(AppLockPolicy.FAILED)
        val builder = BiometricPrompt.Builder(activity).setTitle(title).setSubtitle(subtitle)
        if (credentialAllowedLegacy || Build.VERSION.SDK_INT < 30) {
            @Suppress("DEPRECATION")
            builder.setDeviceCredentialAllowed(true)
        } else {
            // BIOMETRIC_STRONG with the screen lock as the fallback.
            builder.setAllowedAuthenticators(
                BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL,
            )
        }
        val signal = CancellationSignal()
        cancel = signal
        builder.build().authenticate(
            signal,
            activity.mainExecutor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) {
                    cancel = null
                    reply(AppLockPolicy.SUCCESS)
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) {
                    cancel = null
                    reply(AppLockPolicy.outcomeOf(errorCode))
                }

                // One attempt not recognised: the prompt stays and says so.
                override fun onAuthenticationFailed() {}
            },
        )
    }
}

/**
 * Time away, on the monotonic clock (pure, unit-tested). The prompt's own
 * screen stops and starts the app: not a trip away, so nothing is recorded
 * or sent while it is up.
 */
class AwayTracker {
    private var stoppedAt: Long? = null

    /** `onStop` at [now]: true when Dart is to hear "wentAway". */
    fun stopped(now: Long, prompting: Boolean): Boolean {
        if (prompting) return false
        stoppedAt = now
        return true
    }

    /**
     * `onStart` at [now]: the millis away to send with "cameBack" (-1 when it
     * cannot be known), or null to send nothing (no recorded stop: a cold
     * start, or one during the prompt).
     */
    fun started(now: Long, prompting: Boolean): Long? {
        if (prompting) return null
        val at = stoppedAt ?: return null
        stoppedAt = null
        val ms = now - at
        return if (ms < 0) -1 else ms
    }
}

/** The app lock's decisions, pure (unit-tested). Outcomes are Dart's `LockAuthResult` names. */
object AppLockPolicy {
    const val SUCCESS = "success"
    const val CANCELLED = "cancelled"
    const val FAILED = "failed"
    const val UNAVAILABLE = "unavailable"

    enum class Mode {
        /** BiometricPrompt with BIOMETRIC_STRONG | DEVICE_CREDENTIAL (API 30+). */
        PROMPT,

        /** BiometricPrompt with the device credential allowed (API 29). */
        PROMPT_LEGACY,

        /** The keyguard's confirm-credential screen (API 24–28). */
        KEYGUARD,
    }

    fun mode(sdk: Int): Mode = when {
        sdk >= 30 -> Mode.PROMPT
        sdk == 29 -> Mode.PROMPT_LEGACY
        else -> Mode.KEYGUARD
    }

    /** Dart's `LockAvailability` name: any screen lock will do (the credential is allowed). */
    fun availability(deviceSecure: Boolean): String = if (deviceSecure) "available" else "noScreenLock"

    /** A BiometricPrompt error as an outcome: the user backing out is a cancel, no lock is unavailable. */
    /** Whether the framework may take system Back: never while locked. */
    fun frameworkHandlesBack(frameworkWants: Boolean, locked: Boolean): Boolean = frameworkWants && !locked

    fun outcomeOf(errorCode: Int): String = when (errorCode) {
        BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED, BiometricPrompt.BIOMETRIC_ERROR_CANCELED -> CANCELLED
        BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL -> UNAVAILABLE
        else -> FAILED
    }
}

/**
 * What the window hides: `FLAG_SECURE` (no screenshots, blank in Recents)
 * and, API 33+, `setRecentsScreenshotEnabled`. Dart pushes the lock's state
 * ([set]); the activity reports pause and resume ([paused]), since Recents'
 * thumbnail is taken as the app leaves, before Dart could draw a cover.
 */
class SecureWindow {
    private var lockOn = false
    private var locked = false
    private var hideInRecents = false
    private var paused = false

    fun set(activity: Activity, lockOn: Boolean, locked: Boolean, hideInRecents: Boolean) {
        this.lockOn = lockOn
        this.locked = locked
        this.hideInRecents = hideInRecents
        apply(activity)
    }

    fun paused(activity: Activity, paused: Boolean) {
        this.paused = paused
        apply(activity)
    }

    private fun apply(activity: Activity) {
        val sdk = Build.VERSION.SDK_INT
        val p = SecureWindowPolicy.of(sdk, lockOn = lockOn, locked = locked, hideInRecents = hideInRecents, paused = paused)
        if (p.secure) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        if (sdk >= 33) activity.setRecentsScreenshotEnabled(p.recentsScreenshot)
    }
}

/** The window flags for a state (unit-tested). */
data class SecureWindowPolicy(val secure: Boolean, val recentsScreenshot: Boolean) {
    companion object {
        fun of(sdk: Int, lockOn: Boolean, locked: Boolean, hideInRecents: Boolean, paused: Boolean): SecureWindowPolicy =
            SecureWindowPolicy(
                // Always when asked to hide, and while the lock screen shows.
                // Below API 33 there is no Recents switch: with the lock on,
                // the window turns secure as the app leaves, so its thumbnail
                // is blank.
                secure = hideInRecents || locked || (lockOn && paused && sdk < 33),
                // API 33+: no Recents thumbnail while the lock is on, though
                // screenshots of the open app stay allowed.
                recentsScreenshot = !(hideInRecents || lockOn),
            )
    }
}
