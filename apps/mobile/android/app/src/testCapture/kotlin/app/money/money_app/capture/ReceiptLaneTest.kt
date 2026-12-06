package app.money.money_app.capture

import androidx.work.WorkInfo
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.UUID

/** F2 fix wave: the model lane around a receipt being read, and the receipts channel's errors. */
class ReceiptLaneTest {
    private fun work(kind: String, state: WorkInfo.State, waiting: Boolean = false) =
        AiJobWorker.Companion.LaneWork(UUID.randomUUID(), kind, state, waiting)

    @Test
    fun stoppingAReceiptNeverCancelsTheSmsReadHoldingTheLane() {
        assertTrue(AiJobWorker.cancelPlan("receipt", listOf(work("read", WorkInfo.State.RUNNING))).isEmpty())
    }

    @Test
    fun stoppingTheRunningReceiptCancelsOnlyIt() {
        val receipt = work("receipt", WorkInfo.State.RUNNING)
        val cancel = AiJobWorker.cancelPlan(
            "receipt",
            listOf(receipt, work("read", WorkInfo.State.BLOCKED, waiting = true), work("receipt", WorkInfo.State.SUCCEEDED)),
        )
        assertEquals(listOf(receipt), cancel)
    }

    @Test
    fun stoppingAReadCancelsTheReadsAndNothingElse() {
        val running = work("read", WorkInfo.State.RUNNING)
        val queued = work("read", WorkInfo.State.ENQUEUED, waiting = true)
        val cancel = AiJobWorker.cancelPlan("read", listOf(running, queued, work("receipt", WorkInfo.State.SUCCEEDED)))
        assertEquals(listOf(running, queued), cancel)
    }

    @Test
    fun aStoppedReceiptOrQuestionQueuesAnAutoReadOnceItsCallIsOver() {
        assertTrue(AiJobWorker.readAfterStop("receipt", "model", stopped = true))
        assertTrue(AiJobWorker.readAfterStop("question", "model", stopped = true))
        assertFalse(AiJobWorker.readAfterStop("receipt", "model", stopped = false), "finished: its chained read runs")
        assertFalse(AiJobWorker.readAfterStop("read", "model", stopped = true), "the owner stopped reading")
        assertFalse(AiJobWorker.readAfterStop("insights", "insights", stopped = true))
    }

    @Test
    fun aReceiptReplacingAWaitingBacklogReadChainsAnAutoRead() {
        // R2: a backlog read there would hold a new message until charging.
        assertEquals(AiJobWorker.MODE_AUTO, AiJobWorker.readAfterReplacingWaitingRead("receipt"))
        assertEquals(AiJobWorker.MODE_AUTO, AiJobWorker.readAfterReplacingWaitingRead("question"))
        assertNull(AiJobWorker.readAfterReplacingWaitingRead("read"))
    }

    @Test
    fun aMessageArrivingDuringAReceiptReadIsChainedAfterIt() {
        val auto = work("read", WorkInfo.State.BLOCKED)
        val backlog = work("read", WorkInfo.State.BLOCKED, waiting = true)
        assertTrue(AiJobWorker.chainReadAfter("read", "receipt", emptyList()))
        assertTrue(AiJobWorker.chainReadAfter("read", "question", emptyList()))
        assertFalse(AiJobWorker.chainReadAfter("read", "receipt", listOf(auto)), "an auto read is queued: it reads it")
        assertTrue("a backlog read would wait for charging", AiJobWorker.chainReadAfter("read", "receipt", listOf(backlog)))
        assertFalse(AiJobWorker.chainReadAfter("read", "read", emptyList()), "a running read picks it up")
        assertFalse(AiJobWorker.chainReadAfter("question", "receipt", emptyList()))
        assertFalse(AiJobWorker.chainReadAfter("read", null, emptyList()))
    }

    @Test
    fun theVisionEngineHasRoomForItsImagesAndALongAnswer() {
        assertEquals(256 * 4 + LlmEngine.TEXT_TOKENS, LlmEngine.visionTokens(256, 4, 32_000))
        assertEquals(4000, LlmEngine.visionTokens(256, 4, 4000))
        assertEquals(8192, LlmEngine.visionTokens(0, 4, 8192))
        // R3: no budget given: never the model's whole (say 32k) context.
        assertEquals(LlmEngine.VISION_TOKENS_UNKNOWN, LlmEngine.visionTokens(0, 4, 32_768))
        assertEquals(LlmEngine.VISION_TOKENS_UNKNOWN, LlmEngine.visionTokens(0, 4, 0))
    }

    private class Result : MethodChannel.Result {
        var code: String? = null
        var value: Any? = null
        override fun success(result: Any?) { value = result }
        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) { code = errorCode }
        override fun notImplemented() { code = "NOT_IMPLEMENTED" }
    }

    @Test
    fun outOfMemoryAndMissingLibrariesAnswerAnErrorInsteadOfCrashing() {
        val oom = Result()
        ReceiptsChannel.answer(oom) { throw OutOfMemoryError() }
        assertEquals("FAILED", oom.code)
        val link = Result()
        ReceiptsChannel.answer(link) { throw UnsatisfiedLinkError() }
        assertEquals("FAILED", link.code)
        val ok = Result()
        ReceiptsChannel.answer(ok) { 7 }
        assertEquals(7, ok.value)
    }
}

private fun assertFalse(condition: Boolean, message: String) = org.junit.Assert.assertFalse(message, condition)
