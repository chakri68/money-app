package app.money.money_app.capture

import androidx.work.WorkInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.UUID

/** F3: trying draft notes for the model runs in the model lane, like a receipt or a question. */
class NotesTryLaneTest {
    private fun work(kind: String, state: WorkInfo.State, waiting: Boolean = false) =
        AiJobWorker.Companion.LaneWork(UUID.randomUUID(), kind, state, waiting)

    @Test
    fun notesTrySharesTheModelLaneAndIsNotLight() {
        assertEquals(AiJobWorker.uniqueName("read"), AiJobWorker.uniqueName("notesTry"))
        assertEquals("model", AiJobWorker.screenLane("notesTry"))
        assertFalse("notesTry" in AiJobWorker.LIGHT)
        val r = AiJobWorker.request("notesTry")
        assertFalse(r.workSpec.constraints.requiresCharging())
        assertTrue("kind:notesTry" in r.tags)
    }

    @Test
    fun stoppingATryNeverCancelsTheSmsReadHoldingTheLane() {
        assertTrue(AiJobWorker.cancelPlan("notesTry", listOf(work("read", WorkInfo.State.RUNNING))).isEmpty())
        val tryRun = work("notesTry", WorkInfo.State.RUNNING)
        assertEquals(
            listOf(tryRun),
            AiJobWorker.cancelPlan("notesTry", listOf(tryRun, work("read", WorkInfo.State.BLOCKED))),
        )
    }

    @Test
    fun aStoppedTryQueuesAnAutoReadOnceItsCallIsOverAndAReadAskedMeanwhileIsChained() {
        assertTrue(AiJobWorker.readAfterStop("notesTry", "model", stopped = true))
        assertEquals(AiJobWorker.MODE_AUTO, AiJobWorker.readAfterReplacingWaitingRead("notesTry"))
        assertTrue(AiJobWorker.chainReadAfter("read", "notesTry", emptyList()))
    }
}
