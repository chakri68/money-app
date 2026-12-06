package app.money.money_app.capture

import android.app.PendingIntent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Nudge actions: buttons reach only the app's own non-exported receiver,
 * through immutable PendingIntents, and what Dart asks for is validated.
 * Synthetic tags only.
 */
class NudgeActionsTest {

    private val android = "http://schemas.android.com/apk/res/android"

    private fun receivers(): List<Element> {
        val doc = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
            .newDocumentBuilder().parse(File("src/capture/AndroidManifest.xml")).documentElement
        val nodes = doc.getElementsByTagName("receiver")
        return (0 until nodes.length).map { nodes.item(it) as Element }
    }

    @Test
    fun theReceiverIsNotExportedAndHasNoIntentFilter() {
        val r = receivers().single { it.getAttributeNS(android, "name") == ".capture.NudgeActionReceiver" }
        assertEquals("false", r.getAttributeNS(android, "exported"))
        assertEquals(0, r.getElementsByTagName("intent-filter").length)
        // Each button's intent names exactly this component (pendingIntent
        // sets it with setClassName), the one the manifest declares.
        assertEquals("app.money.money_app.capture.NudgeActionReceiver", NudgeActions.TARGET)
        assertEquals(NudgeActionReceiver::class.java.name, NudgeActions.TARGET)
    }

    @Test
    fun pendingIntentsAreImmutable() {
        assertTrue(NudgeActions.FLAGS and PendingIntent.FLAG_IMMUTABLE != 0)
        assertEquals(0, NudgeActions.FLAGS and PendingIntent.FLAG_MUTABLE)
    }

    @Test
    fun eachButtonHasItsOwnRequestCode() {
        val ids = listOf(0, 1, 7, 123_456, 0x7fffffff, 0x2fffffff)
        val codes = ids.flatMap { id -> (0 until NudgeActions.MAX).map { NudgeActions.requestCode(id, it) } }
        assertEquals(codes.size, codes.toSet().size)
        assertTrue(runCatching { NudgeActions.requestCode(1, NudgeActions.MAX) }.isFailure)
    }

    private fun args(vararg extra: Pair<String, Any?>) = mapOf(
        "id" to 9,
        "kind" to "askCategory",
        "title" to "Synthetic title",
        "body" to "Synthetic body",
        "lockScreen" to "A question about a payment",
        "showDetails" to false,
        "priority" to "normal",
        "route" to "money://txn/t1?section=category",
        "tag" to "ask:synthetic shop",
        "actions" to listOf(
            mapOf("id" to "cat:food", "label" to "Food"),
            mapOf("id" to "cat:groceries", "label" to "Groceries"),
            mapOf("id" to "cat:shopping", "label" to "Shopping"),
        ),
    ) + extra

    @Test
    fun buttonsComeWithTheNudgesTagAndKind() {
        val r = NudgeRequest.from(args())
        assertEquals("askCategory", r.kind)
        assertEquals("ask:synthetic shop", r.tag)
        assertEquals(listOf("cat:food", "cat:groceries", "cat:shopping"), r.actions.map { it.id })
        assertEquals("Groceries", r.actions[1].label)
    }

    @Test
    fun badButtonsAreDroppedAndAtMostThreeKept() {
        val r = NudgeRequest.from(
            args(
                "actions" to listOf(
                    mapOf("id" to "Bad Id", "label" to "x"),
                    mapOf("id" to "cat:a", "label" to ""),
                    mapOf("id" to "cat:b", "label" to "B".repeat(60)),
                    "not a map",
                    mapOf("id" to "cat:c", "label" to "C"),
                    mapOf("id" to "cat:d", "label" to "D"),
                    mapOf("id" to "cat:e", "label" to "E"),
                ),
            ),
        )
        assertEquals(listOf("cat:b", "cat:c", "cat:d"), r.actions.map { it.id })
        assertEquals(NudgeActions.MAX_LABEL, r.actions[0].label.length)
        // No tag: a tap could not say which nudge it answers, so no buttons.
        assertTrue(NudgeRequest.from(args("tag" to null)).actions.isEmpty())
        assertTrue(NudgeRequest.from(args("tag" to "x".repeat(201))).actions.isEmpty())
        // A nudge without buttons is as before.
        assertTrue(NudgeRequest.from(args("actions" to null)).actions.isEmpty())
    }

    @Test
    fun aTapIsStoredOnlyWhenValid() {
        assertNotNull(NudgeTap.of("askCategory", "ask:synthetic shop", "cat:food"))
        assertNull(NudgeTap.of("spam", "ask:x", "cat:food"))
        assertNull(NudgeTap.of("askCategory", "", "cat:food"))
        assertNull(NudgeTap.of("askCategory", "ask:x", "Cat Food"))
        assertNull(NudgeTap.of(null, "ask:x", "cat:food"))
    }

    @Test
    fun onlyTheOpenButtonOpensTheLink() {
        // Dart's NudgeAction.openId.
        assertTrue(NudgeActions.opensLink("open"))
        assertFalse(NudgeActions.opensLink("fine"))
        assertFalse(NudgeActions.opensLink("open:x"))
        val r = NudgeRequest.from(
            args("actions" to listOf(mapOf("id" to "fine", "label" to "This is fine"), mapOf("id" to "open", "label" to "Open"))),
        )
        assertEquals(listOf(NudgeButton("fine", "This is fine"), NudgeButton("open", "Open")), r.actions)
    }

    @Test
    fun aButtonMayOpenItsOwnAppLink() {
        // T21: a quick label's "Other…" opens the payment's category picker.
        val r = NudgeRequest.from(
            args(
                "kind" to "quickLabel",
                "route" to "money://txn/t1",
                "tag" to "label:t1",
                "actions" to listOf(
                    mapOf("id" to "ql:0a1b2c3d", "label" to "Synthetic A"),
                    mapOf("id" to "ql:4e5f6a7b", "label" to "Synthetic B"),
                    mapOf("id" to "other", "label" to "Other…", "route" to "money://txn/t1?section=category"),
                ),
            ),
        )
        assertEquals(listOf(null, null, "money://txn/t1?section=category"), r.actions.map { it.route })
        assertEquals("Other…", r.actions.last().label)
        // A link that is not ours (or not a string) drops that button only.
        val bad = NudgeRequest.from(
            args(
                "actions" to listOf(
                    mapOf("id" to "a", "label" to "A", "route" to "https://example.com"),
                    mapOf("id" to "b", "label" to "B", "route" to 7),
                    mapOf("id" to "c", "label" to "C"),
                ),
            ),
        )
        assertEquals(listOf(NudgeButton("c", "C")), bad.actions)
    }

    @Test
    fun aRoutedButtonOpensItsLinkInMainActivityNeverTheReceiver() {
        // The order Notifier.post follows: a link first, then "open", else a stored tap.
        val link = NudgeButton("other", "Other…", "money://txn/t1?section=category")
        assertEquals(NudgeActions.ButtonIntent.LINK, NudgeActions.intentFor(link))
        assertEquals(NudgeActions.ButtonIntent.LINK, NudgeActions.intentFor(NudgeButton("open", "Open", "money://txn/t1")))
        assertEquals(NudgeActions.ButtonIntent.OPEN, NudgeActions.intentFor(NudgeButton("open", "Open")))
        assertEquals(NudgeActions.ButtonIntent.TAP, NudgeActions.intentFor(NudgeButton("ql:0a1b2c3d", "Synthetic A")))
        // linkIntent is Links.viewIntent: an explicit VIEW to MainActivity, not the receiver.
        assertEquals("app.money.money_app.MainActivity", app.money.money_app.Links.TARGET)
        assertFalse(app.money.money_app.Links.TARGET == NudgeActions.TARGET)
    }

    @Test
    fun keysAreDartsInboxKeysAndHoldNoPayee() {
        val k = NudgeActions.key(1_765_432_100_000, 2)
        assertEquals("nudgeAction:1765432100000-2", k)
        assertTrue(Regex("^[A-Za-z0-9:._-]{1,128}$").matches(k))
        assertEquals("nudgeAction:0000000000005-0", NudgeActions.key(5, 0))
        assertFalse(k.contains("shop"))
    }
}
