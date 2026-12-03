package app.money.money_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Synthetic names and numbers only. */
class ContactPickerTest {
    @Test
    fun rowKeepsTheWrittenNumberAndTheNormalisedOne() {
        assertEquals(
            mapOf("name" to "Asha", "phone" to "98765 43210", "normalized" to "+919876543210"),
            ContactPicker.row("Asha", "98765 43210", "+919876543210"),
        )
        assertEquals(mapOf("name" to "", "phone" to "98765 43210"), ContactPicker.row(null, "98765 43210", null))
    }

    @Test
    fun rowFallsBackToTheNormalisedNumber() {
        assertEquals(
            mapOf("name" to "Asha", "phone" to "+919876543210", "normalized" to "+919876543210"),
            ContactPicker.row("Asha", " ", "+919876543210"),
        )
    }

    @Test
    fun rowWithoutAnyNumberIsNothing() {
        assertNull(ContactPicker.row("Asha", null, null))
        assertNull(ContactPicker.row("Asha", "", " "))
    }
}
