package app.money.money_app

import android.hardware.biometrics.BiometricPrompt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The app lock's prompt choice, outcomes and window flags (T15). */
class AppLockPolicyTest {

    @Test
    fun promptPerApiLevel() {
        assertEquals(AppLockPolicy.Mode.PROMPT, AppLockPolicy.mode(30))
        assertEquals(AppLockPolicy.Mode.PROMPT, AppLockPolicy.mode(35))
        assertEquals(AppLockPolicy.Mode.PROMPT_LEGACY, AppLockPolicy.mode(29))
        assertEquals(AppLockPolicy.Mode.KEYGUARD, AppLockPolicy.mode(28))
        assertEquals(AppLockPolicy.Mode.KEYGUARD, AppLockPolicy.mode(24))
    }

    @Test
    fun outcomesAreDartsNames() {
        // Dart LockAvailability / LockAuthResult names.
        assertEquals("available", AppLockPolicy.availability(true))
        assertEquals("noScreenLock", AppLockPolicy.availability(false))
        assertEquals("cancelled", AppLockPolicy.outcomeOf(BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED))
        assertEquals("cancelled", AppLockPolicy.outcomeOf(BiometricPrompt.BIOMETRIC_ERROR_CANCELED))
        assertEquals("unavailable", AppLockPolicy.outcomeOf(BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL))
        assertEquals("failed", AppLockPolicy.outcomeOf(BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT_PERMANENT))
        assertEquals(
            setOf("success", "cancelled", "failed", "unavailable"),
            setOf(AppLockPolicy.SUCCESS, AppLockPolicy.CANCELLED, AppLockPolicy.FAILED, AppLockPolicy.UNAVAILABLE),
        )
    }

    private fun policy(sdk: Int, lockOn: Boolean = false, locked: Boolean = false, hide: Boolean = false, paused: Boolean = false) =
        SecureWindowPolicy.of(sdk, lockOn = lockOn, locked = locked, hideInRecents = hide, paused = paused)

    @Test
    fun lockOffShowsEverything() {
        for (sdk in listOf(26, 33)) {
            val p = policy(sdk, paused = true)
            assertFalse(p.secure)
            assertTrue(p.recentsScreenshot)
        }
    }

    @Test
    fun lockedIsAlwaysSecure() {
        for (sdk in listOf(26, 33)) assertTrue(policy(sdk, lockOn = true, locked = true).secure)
    }

    @Test
    fun lockOnBlanksRecentsWithoutBlockingScreenshotsWhileOpen() {
        // API 33+: the Recents switch; the open app may be screenshotted.
        val open33 = policy(33, lockOn = true)
        assertFalse(open33.secure)
        assertFalse(open33.recentsScreenshot)
        assertFalse(policy(33, lockOn = true, paused = true).secure)
        // Below 33: secure from the moment the app pauses (thumbnail blank).
        assertFalse(policy(30, lockOn = true).secure)
        assertTrue(policy(30, lockOn = true, paused = true).secure)
    }

    @Test
    fun hideInRecentsIsAlwaysSecure() {
        for (sdk in listOf(26, 33)) {
            val p = policy(sdk, hide = true)
            assertTrue(p.secure)
            assertFalse(p.recentsScreenshot)
        }
    }
}
