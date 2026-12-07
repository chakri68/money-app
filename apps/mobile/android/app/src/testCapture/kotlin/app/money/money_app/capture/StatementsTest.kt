package app.money.money_app.capture

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream

/** Synthetic bytes only. */
class StatementsTest {
    private fun refused(block: () -> Unit): String? = try {
        block()
        null
    } catch (e: IllegalArgumentException) {
        e.message
    }

    @Test
    fun `reads up to 20 MB, refuses more and nothing`() {
        val max = Statements.MAX_BYTES
        assertEquals(20 * 1024 * 1024, max)
        val exact = ByteArray(max) { (it % 251).toByte() }
        assertArrayEquals(exact, Statements.readCapped(ByteArrayInputStream(exact), max))
        assertEquals("too large", refused { Statements.readCapped(ByteArrayInputStream(ByteArray(max + 1)), max) })
        assertEquals("gone", refused { Statements.readCapped(ByteArrayInputStream(ByteArray(0)), max) })
        val small = "Date,Narration,Debit,Credit,Balance\n".toByteArray()
        assertArrayEquals(small, Statements.readCapped(ByteArrayInputStream(small), max))
    }

    @Test
    fun `the picker offers spreadsheets and text, not PDF yet`() {
        val types = Statements.MIME_TYPES.toSet()
        assertTrue("text/csv" in types)
        assertTrue("application/vnd.ms-excel" in types)
        assertTrue("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" in types)
        assertTrue("application/octet-stream" in types)
        assertFalse("application/pdf" in types)
    }
}
