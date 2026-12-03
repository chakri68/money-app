package app.money.money_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Synthetic numbers and UPI ids only. */
class ShareTest {
    @Test
    fun digitsAreTheCountryCodeAndNumber() {
        assertEquals("919876543210", Share.digits("+919876543210"))
        assertEquals("4915112345678", Share.digits("+4915112345678"))
    }

    @Test
    fun anythingButE164HasNoDigits() {
        assertNull(Share.digits("9876543210"))
        assertNull(Share.digits("+91 98765 43210"))
        assertNull(Share.digits("+1234567"))
        assertNull(Share.digits("+1234567890123456"))
        assertNull(Share.digits("+"))
    }

    @Test
    fun waUrlEncodesTheTextWithThePayLinkIntact() {
        val text = "Hi Asha, ₹1,240 for Dinner & drinks. Pay here: upi://pay?pa=me@okexample&pn=Me%20Too&am=1240.00&cu=INR"
        val url = Share.waUrl("919876543210", text)
        assertEquals(
            "https://wa.me/919876543210?text=Hi%20Asha%2C%20%E2%82%B91%2C240%20for%20Dinner%20%26%20drinks." +
                "%20Pay%20here%3A%20upi%3A%2F%2Fpay%3Fpa%3Dme%40okexample%26pn%3DMe%2520Too%26am%3D1240.00%26cu%3DINR",
            url,
        )
        // Decoding gives the text back exactly (the link's own %20 survives).
        assertEquals(text, java.net.URLDecoder.decode(url.substringAfter("?text="), "UTF-8"))
    }

    @Test
    fun textIsNotBlankAndBounded() {
        assertEquals("Hi", Share.text("Hi"))
        assertNull(Share.text(" "))
        assertNull(Share.text(null))
        assertNull(Share.text("x".repeat(Share.MAX_TEXT + 1)))
    }

    @Test
    fun whatsAppFirstThenBusiness() {
        assertEquals(listOf("com.whatsapp", "com.whatsapp.w4b"), Share.whatsAppPackages)
    }

    @Test
    fun onlyAUpiPayLinkIsOpened() {
        val link = "upi://pay?pa=asha@okexample&pn=Asha&am=1200.00&tn=Goa%20trip&cu=INR"
        assertEquals(link, Share.upiLink(link))
        assertNull(Share.upiLink(null))
        assertNull(Share.upiLink("https://example.com/pay"))
        assertNull(Share.upiLink("upi://mandate?pa=asha@okexample"))
        assertNull(Share.upiLink("upi://pay?pa=asha@okexample&pn=A sha"))
        assertNull(Share.upiLink("upi://pay?" + "a".repeat(Share.MAX_LINK)))
    }
}
