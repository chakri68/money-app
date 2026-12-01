package app.money.money_app.capture

/**
 * On-device pre-filter, applied before anything is stored. Unrelated texts and
 * OTPs never reach the queue. Sender allowlists are not proof of authenticity;
 * they only limit what we keep.
 */
object SmsFilter {
    // DLT sender headers look like "VM-HDFCBK", "AX-HDFCBK-S", "JD-HDFCBN-T".
    private val allowedSenders = listOf(Regex("HDFCB[KN]", RegexOption.IGNORE_CASE))

    private val otp = Regex(
        """\b(otp|one[\s-]?time[\s-]?password|verification code)\b""",
        RegexOption.IGNORE_CASE,
    )
    private val moneyHint = Regex("""(rs\.?|inr|₹)\s*\d""", RegexOption.IGNORE_CASE)

    /** "VM-HDFCBK-S" -> "HDFCBK": stable across operator prefixes/suffixes. */
    fun senderCore(address: String): String {
        val parts = address.uppercase().split('-').filter { it.isNotBlank() }
        return parts.firstOrNull { p -> allowedSenders.any { it.containsMatchIn(p) } }
            ?: address.uppercase()
    }

    fun isCandidate(address: String?, body: String?): Boolean {
        if (address.isNullOrBlank() || body.isNullOrBlank()) return false
        if (body.length > 2000) return false
        if (allowedSenders.none { it.containsMatchIn(address) }) return false
        if (otp.containsMatchIn(body)) return false
        return moneyHint.containsMatchIn(body)
    }
}
