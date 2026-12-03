package app.money.money_app.capture

// All message bodies here are synthetic, not real SMS.
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SmsFilterTest {
    @Test fun businessSenders() {
        for (s in listOf("VM-HDFCBK-S", "AX-ICICIB", "JD-SBICRD-T", "PAYTMB", "vm-hdfcbk-s")) {
            assertTrue(s, SmsFilter.isBusinessSender(s))
        }
    }

    @Test fun phoneNumbersAreNotBusiness() {
        for (s in listOf("+919812345678", "9812345678", "", "  ")) {
            assertFalse(s, SmsFilter.isBusinessSender(s))
        }
    }

    @Test fun senderCoreMatchesDartSenderKey() {
        assertEquals("HDFCBK", SmsFilter.senderCore("VM-HDFCBK-S"))
        assertEquals("HDFCBK", SmsFilter.senderCore("AX-HDFCBK-S"))
        assertEquals("HDFCBN", SmsFilter.senderCore("JD-HDFCBN-T"))
        assertEquals("ICICIB", SmsFilter.senderCore("AX-ICICIB"))
        assertEquals("SBICRD", SmsFilter.senderCore("jd-sbicrd-t"))
        assertEquals("PAYTMB", SmsFilter.senderCore("PAYTMB"))
        assertEquals("+919812345678", SmsFilter.senderCore("+919812345678"))
    }

    @Test fun acceptsAnyBusinessSenderWithAmount() {
        assertTrue(SmsFilter.isCandidate("AX-ICICIB", "Rs 100.00 debited from a/c XX1 (synthetic)"))
        assertTrue(SmsFilter.isCandidate("PAYTMB", "Flat offer! Pay INR 100 today (synthetic promo)"))
    }

    @Test fun rejects() {
        assertFalse(SmsFilter.isCandidate("VM-HDFCBK-S", "Your OTP is 123456 for Rs 100 (synthetic)"))
        assertFalse(SmsFilter.isCandidate("VM-HDFCBK-S", "Hello, no amount here (synthetic)"))
        assertFalse(SmsFilter.isCandidate("+919812345678", "Rs 100 sent (synthetic)"))
        assertFalse(SmsFilter.isCandidate("VM-HDFCBK-S", "Rs 100 " + "x".repeat(2001)))
        assertFalse(SmsFilter.isCandidate(null, "Rs 100"))
        assertFalse(SmsFilter.isCandidate("AX-ICICIB", null))
    }
}
