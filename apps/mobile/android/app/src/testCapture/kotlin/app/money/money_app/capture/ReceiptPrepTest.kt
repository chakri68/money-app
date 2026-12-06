package app.money.money_app.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Preparing a receipt for the model and rebuilding rows from recognised
 * lines (F2). Synthetic sizes and made-up lines only.
 */
class ReceiptPrepTest {

    @Test
    fun aReceiptThatIsNotTallIsOnePart() {
        assertEquals(listOf(0 to 1200), ReceiptPrep.parts(1000, 1200, 4))
        assertEquals(listOf(0 to 1500), ReceiptPrep.parts(1000, 1500, 4))
    }

    @Test
    fun aTallReceiptIsCutIntoOverlappingPartsThatCoverIt() {
        for ((w, h) in listOf(1000 to 4000, 800 to 2048, 576 to 2048, 1000 to 10_000, 300 to 451)) {
            val parts = ReceiptPrep.parts(w, h, 4)
            assertTrue("$w x $h: at most 4", parts.size in 2..4)
            assertEquals("starts at the top", 0, parts.first().first)
            assertEquals("ends at the bottom", h, parts.last().second)
            for ((a, b) in parts.zipWithNext()) {
                assertTrue("$w x $h: parts overlap", b.first < a.second)
            }
            for ((top, bottom) in parts) assertTrue(top in 0 until bottom && bottom <= h)
        }
    }

    @Test
    fun partsStayNearTheRatioUnlessTheCapBinds() {
        val parts = ReceiptPrep.parts(1000, 4000, 4)
        assertEquals(3, parts.size)
        for ((top, bottom) in parts) assertTrue(bottom - top <= 1500)
        // Very long: capped at the images left, each part taller.
        assertEquals(2, ReceiptPrep.parts(1000, 10_000, 2).size)
        assertEquals(listOf(0 to 10_000), ReceiptPrep.parts(1000, 10_000, 1))
        assertEquals(emptyList<Pair<Int, Int>>(), ReceiptPrep.parts(1000, 10_000, 0))
    }

    @Test
    fun linesSideBySideBecomeOneRowLeftToRight() {
        val rows = ReceiptPrep.rows(
            listOf(
                ReceiptPrep.Piece("120.00", 600, 102, 130),
                ReceiptPrep.Piece("Masala dosa", 20, 100, 128),
                ReceiptPrep.Piece("SAMPLE CAFE", 200, 10, 50),
                ReceiptPrep.Piece("Total", 20, 300, 330),
                ReceiptPrep.Piece("80.00", 600, 140, 168),
                ReceiptPrep.Piece("Filter coffee", 20, 141, 169),
                ReceiptPrep.Piece("200.00", 600, 304, 332),
                ReceiptPrep.Piece("  ", 0, 0, 1),
            ),
        )
        assertEquals(listOf("SAMPLE CAFE", "Masala dosa  120.00", "Filter coffee  80.00", "Total  200.00"), rows)
    }

    @Test
    fun aSlightlyTiltedRowStaysOneRow() {
        val rows = ReceiptPrep.rows(
            listOf(
                ReceiptPrep.Piece("Idli", 20, 100, 126),
                ReceiptPrep.Piece("90.00", 600, 110, 136),
            ),
        )
        assertEquals(listOf("Idli  90.00"), rows)
    }
}
