package app.money.money_app

import android.content.Intent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Only our own links, from a new VIEW intent, reach Dart. */
class LinksTest {

    @Test
    fun acceptsOwnLinks() {
        assertEquals("money://txn/abc", Links.accept(Intent.ACTION_VIEW, "money://txn/abc", 0))
    }

    @Test
    fun ignoresOtherSchemesActionsAndRecents() {
        assertNull(Links.accept(Intent.ACTION_VIEW, "https://example.com", 0))
        assertNull(Links.accept(Intent.ACTION_MAIN, "money://budget", 0))
        assertNull(Links.accept(Intent.ACTION_VIEW, null, 0))
        assertNull(Links.accept(Intent.ACTION_VIEW, "money://budget", Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY))
        assertNull(Links.accept(Intent.ACTION_VIEW, "money://" + "x".repeat(600), 0))
    }
}
