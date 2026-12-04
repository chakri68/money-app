package app.money.money_app.quick

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * The privacy tile writes `Prefs.privacyMode` exactly as Dart does: the
 * shared contract (also read by Dart's `test/privacy_test.dart`).
 */
class PrivacyPrefTest {

    private val rows = File("../../test/contracts/privacy_pref.tsv").readLines()
        .filter { it.isNotBlank() && !it.startsWith("#") }
        .map { it.split("\t") }

    @Test
    fun keyAndEncodingAreDarts() {
        assertEquals(PrivacyPref.KEY, rows.single { it[0] == "key" }[1])
        val encodes = rows.filter { it[0] == "encode" }
        assertEquals(2, encodes.size)
        for ((_, on, stored) in encodes) assertEquals(stored, PrivacyPref.encode(on.toBooleanStrict()))
    }

    @Test
    fun decodesAsDartDoes() {
        val decodes = rows.filter { it[0] == "decode" }
        assertTrue(decodes.size >= 5)
        for ((_, stored, on) in decodes) {
            assertEquals(stored, on.toBooleanStrict(), PrivacyPref.decode(stored.takeUnless { it == "-" }))
        }
    }

    @Test
    fun readsTheAppLockAsDartDoesFailingClosed() {
        assertEquals(PrivacyPref.LOCK_KEY, rows.single { it[0] == "lockkey" }[1])
        val lockOn = rows.filter { it[0] == "lockon" }
        assertTrue(lockOn.size >= 5)
        for ((_, stored, on) in lockOn) {
            assertEquals(stored, on.toBooleanStrict(), PrivacyPref.lockOn(stored.takeUnless { it == "-" }))
        }
    }

    @Test
    fun theTileOpensSettingsSecurityThroughTheLinkIntent() {
        // Dart: SettingsRoute(section: SettingsRoute.security) (routes_test.dart).
        assertEquals("money://settings/security", QuickLinks.SECURITY)
        assertTrue(app.money.money_app.Links.isAppLink(QuickLinks.SECURITY))
    }

    @Test
    fun theWidgetHidesTodaysAmountInPrivacyMode() {
        val today = TodayFigure("2026-12-03", "₹1,250")
        assertEquals(TodayFigure.HIDDEN, TodayFigure.shown(today, "2026-12-03", privacy = true))
        assertEquals("₹1,250", TodayFigure.shown(today, "2026-12-03", privacy = false))
        // Stale stays "—" either way: nothing to hide.
        assertEquals(TodayFigure.NONE, TodayFigure.shown(today, "2026-12-04", privacy = true))
    }
}
