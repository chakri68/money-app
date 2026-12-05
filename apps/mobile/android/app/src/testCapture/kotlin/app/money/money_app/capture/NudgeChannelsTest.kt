package app.money.money_app.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** Nudge kinds map to channels; requests from Dart are validated. */
class NudgeChannelsTest {

    @Test
    fun everyDartKindHasItsOwnChannel() {
        // Dart NudgeKind.values, by name.
        val dart = listOf(
            "newPayment", "askCategory", "quickLabel", "budget", "digest", "renewal", "billDue", "unusual", "settled", "backup",
        )
        assertEquals(dart.toSet(), NudgeChannels.kinds)
        val ids = dart.map { NudgeChannels.forKind(it)!!.id }
        assertEquals("one channel per kind", ids.size, ids.toSet().size)
    }

    @Test
    fun aTapReachesTheRunningActivity() {
        // CLEAR_TOP + SINGLE_TOP: onNewIntent on the running MainActivity
        // even with a picker over it, never a second copy.
        val f = app.money.money_app.Links.OPEN_FLAGS
        for (flag in listOf(
            android.content.Intent.FLAG_ACTIVITY_NEW_TASK,
            android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP,
            android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP,
        )) {
            assertTrue(f and flag != 0)
        }
    }

    @Test
    fun quickLabelsAreQuiet() {
        // They take the place of a payment's own notification: no second sound.
        assertEquals(
            androidx.core.app.NotificationManagerCompat.IMPORTANCE_LOW,
            NudgeChannels.forKind("quickLabel")!!.importance,
        )
    }

    @Test
    fun newPaymentsKeepTheirOldChannel() {
        assertEquals("transactions", NudgeChannels.forKind("newPayment")!!.id)
    }

    private fun args(vararg extra: Pair<String, Any?>) = mapOf(
        "id" to 7,
        "kind" to "budget",
        "title" to "Synthetic title",
        "body" to "Synthetic body",
        "lockScreen" to "Budget update",
        "showDetails" to false,
        "priority" to "normal",
        "route" to "money://budget",
    ) + extra

    @Test
    fun aValidRequestKeepsItsLinkAndRedaction() {
        val r = NudgeRequest.from(args())
        assertEquals(7, r.id)
        assertEquals("budget", r.channel.id)
        assertEquals("money://budget", r.route)
        assertEquals("Budget update", r.lockScreen)
        assertFalse(r.showDetails)
        assertFalse(r.high)
    }

    @Test
    fun foreignLinksAreDroppedAndTextBounded() {
        assertNull(NudgeRequest.from(args("route" to "https://example.com")).route)
        assertNull(NudgeRequest.from(args("route" to null)).route)
        val long = NudgeRequest.from(args("title" to "x".repeat(500), "body" to "y".repeat(500)))
        assertEquals(80, long.title.length)
        assertEquals(200, long.body.length)
        assertTrue(NudgeRequest.from(args("priority" to "high")).high)
    }

    @Test
    fun unknownKindsAndMissingTextAreRefused() {
        for (bad in listOf(args("kind" to "spam"), args("title" to null), args("id" to null))) {
            try {
                NudgeRequest.from(bad)
                fail("accepted $bad")
            } catch (_: IllegalArgumentException) {
            }
        }
    }
}
