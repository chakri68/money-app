package app.money.money_app.capture

import androidx.work.ExistingWorkPolicy
import androidx.work.WorkInfo.State
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Light jobs (F6): their unique work names and how they are enqueued. */
class LightJobTest {

    private val light = listOf("insights", "digest", "reminders", "nudgeFlush", "ask", "nudgeAction", "unusual", "widget", "backup", "restore", "receipts", "receiptsCleanup", "statementImport")

    @Test
    fun eachLightJobHasItsOwnUniqueWork() {
        assertEquals(light.toSet(), AiJobWorker.LIGHT)
        val names = light.map(AiJobWorker::uniqueName)
        assertEquals(names.size, names.toSet().size)
        assertEquals("money.ai.nudgeFlush", AiJobWorker.uniqueName("nudgeFlush"))
        // Never the model or rules lane: a scheduled digest blocks no read.
        for (n in names) {
            assertFalse(n, n == AiJobWorker.uniqueName("read") || n == AiJobWorker.uniqueName("apply"))
        }
        assertTrue(light.all { it in AiJobWorker.KINDS })
    }

    @Test
    fun lightRequestsRunUnconstrainedAtTheirTime() {
        val r = AiJobWorker.lightRequest("digest", 60_000)
        assertEquals(60_000L, r.workSpec.initialDelay)
        assertFalse(r.workSpec.constraints.requiresCharging())
        assertFalse(r.workSpec.constraints.requiresBatteryNotLow())
        assertFalse(AiJobWorker.WAITING_TAG in r.tags)
        assertTrue("kind:digest" in r.tags)
        assertEquals("digest", r.workSpec.input.getString("kind"))
        assertEquals(0L, AiJobWorker.lightRequest("nudgeFlush", 0).workSpec.initialDelay)
    }

    @Test
    fun aChainedRunIsListedWhileItWaitsAScheduledOneIsNot() {
        val soon = AiJobWorker.lightRequest("insights", 10_000).tags
        val now = AiJobWorker.lightRequest("insights", 0).tags
        val tonight = AiJobWorker.lightRequest("digest", 6 * 3_600_000L).tags
        assertTrue(AiJobWorker.SOON_TAG in soon)
        assertTrue(AiJobWorker.SOON_TAG in now)
        assertFalse(AiJobWorker.SOON_TAG in tonight)
        assertTrue(AiJobWorker.lightListed(State.ENQUEUED, soon))
        assertTrue(AiJobWorker.lightListed(State.BLOCKED, soon))
        assertTrue(AiJobWorker.lightListed(State.RUNNING, tonight))
        assertFalse(AiJobWorker.lightListed(State.ENQUEUED, tonight))
        assertFalse(AiJobWorker.lightListed(State.SUCCEEDED, soon))
    }

    @Test(expected = IllegalArgumentException::class)
    fun onlyLightJobsAreScheduled() {
        AiJobWorker.lightRequest("read", 0)
    }

    @Test
    fun aLightJobIsNeverStartedOrCancelledLikeAModelJob() {
        // start and cancel take their lane from screenLane first.
        for (k in AiJobWorker.LIGHT) {
            assertTrue(k, runCatching { AiJobWorker.screenLane(k) }.exceptionOrNull() is IllegalArgumentException)
        }
        assertEquals("model", AiJobWorker.screenLane("read"))
        assertEquals("rules", AiJobWorker.screenLane("apply"))
    }

    @Test
    fun nothingPendingIsEnqueued() {
        assertEquals(ExistingWorkPolicy.REPLACE, AiJobWorker.enqueuePolicy(emptyList(), soon = false))
        assertEquals(ExistingWorkPolicy.REPLACE, AiJobWorker.enqueuePolicy(emptyList(), soon = true))
        // Finished work does not count.
        assertEquals(
            ExistingWorkPolicy.REPLACE,
            AiJobWorker.enqueuePolicy(listOf(State.SUCCEEDED, State.CANCELLED), soon = false),
        )
    }

    @Test
    fun aPendingRunIsReplacedByANewTimeButKeptForAChain() {
        assertEquals(ExistingWorkPolicy.REPLACE, AiJobWorker.enqueuePolicy(listOf(State.ENQUEUED), soon = false))
        assertNull(AiJobWorker.enqueuePolicy(listOf(State.ENQUEUED), soon = true))
    }

    @Test
    fun aRunningJobGetsOneRunQueuedAfterIt() {
        // A job scheduling its own next run must not cancel itself (REPLACE would).
        assertEquals(ExistingWorkPolicy.APPEND_OR_REPLACE, AiJobWorker.enqueuePolicy(listOf(State.RUNNING), soon = false))
        assertEquals(ExistingWorkPolicy.APPEND_OR_REPLACE, AiJobWorker.enqueuePolicy(listOf(State.RUNNING), soon = true))
        // One is queued after it already: no chain grows.
        assertNull(AiJobWorker.enqueuePolicy(listOf(State.RUNNING, State.BLOCKED), soon = false))
        assertNull(AiJobWorker.enqueuePolicy(listOf(State.RUNNING, State.ENQUEUED), soon = true))
    }
}
