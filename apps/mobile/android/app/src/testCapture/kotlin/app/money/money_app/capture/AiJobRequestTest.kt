package app.money.money_app.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.TimeUnit

/** Polite long reads: only a read queued to wait (backlog) needs charging. */
class AiJobRequestTest {

    @Test
    fun backlogReadRequiresCharging() {
        val r = AiJobWorker.request("read", AiJobWorker.MODE_BACKLOG)
        assertTrue(r.workSpec.constraints.requiresCharging())
        assertTrue(AiJobWorker.WAITING_TAG in r.tags)
        assertEquals("backlog", r.workSpec.input.getString("mode"))
        assertEquals(0L, r.workSpec.initialDelay)
    }

    @Test
    fun backlogRecheckIsDelayed() {
        val r = AiJobWorker.request("read", AiJobWorker.MODE_BACKLOG, AiJobWorker.BACKLOG_RECHECK_MINUTES)
        assertEquals(TimeUnit.MINUTES.toMillis(AiJobWorker.BACKLOG_RECHECK_MINUTES), r.workSpec.initialDelay)
    }

    @Test
    fun everyRequeueWaitsAtLeastTheMinimum() {
        assertEquals(AiJobWorker.REQUEUE_MIN_DELAY_MINUTES, AiJobWorker.requeueDelayMinutes(screenOn = false))
        assertEquals(AiJobWorker.BACKLOG_RECHECK_MINUTES, AiJobWorker.requeueDelayMinutes(screenOn = true))
        assertTrue(AiJobWorker.REQUEUE_MIN_DELAY_MINUTES >= 2)
    }

    @Test
    fun liveReadNowAndOtherJobsRunUnconstrained() {
        for ((kind, mode) in listOf(
            "read" to AiJobWorker.MODE_AUTO,
            "read" to AiJobWorker.MODE_NOW,
            "selftest" to AiJobWorker.MODE_AUTO,
            "question" to AiJobWorker.MODE_AUTO,
            "formats" to AiJobWorker.MODE_AUTO,
            "apply" to AiJobWorker.MODE_AUTO,
        )) {
            val r = AiJobWorker.request(kind, mode)
            assertFalse("$kind/$mode", r.workSpec.constraints.requiresCharging())
            assertFalse("$kind/$mode", AiJobWorker.WAITING_TAG in r.tags)
            assertEquals(0L, r.workSpec.initialDelay)
            assertEquals(mode, r.workSpec.input.getString("mode"))
            assertTrue("kind:$kind" in r.tags)
        }
    }

    @Test
    fun askQuestionSharesTheModelLane() {
        // One model engine at a time: a running read makes Ask's start busy.
        assertEquals(AiJobWorker.uniqueName("read"), AiJobWorker.uniqueName("question"))
        assertEquals("model", AiJobWorker.screenLane("question"))
        assertFalse("question" in AiJobWorker.LIGHT)
    }

    @Test
    fun statementImportIsALightJobWhoseInputIsItsKindOnly() {
        // F4e: no file, uri or password ever reaches WorkManager's input.
        assertTrue("statementImport" in AiJobWorker.LIGHT)
        assertEquals("money.ai.statementImport", AiJobWorker.uniqueName("statementImport"))
        val r = AiJobWorker.lightRequest("statementImport", 0)
        assertEquals(setOf("kind", "mode"), r.workSpec.input.keyValueMap.keys)
        assertEquals("statementImport", r.workSpec.input.getString("kind"))
        assertEquals(AiJobWorker.MODE_AUTO, r.workSpec.input.getString("mode"))
    }

    @Test
    fun onlyTheStatementImportMayBeStoppedWhileRunning() {
        assertEquals(setOf("statementImport"), AiJobWorker.STOPPABLE)
        assertTrue(AiJobWorker.STOPPABLE.all { it in AiJobWorker.LIGHT })
    }
}
