package app.money.money_app.capture

/**
 * On-device pre-filter, applied before anything is stored (rule B): any
 * business sender whose body has an amount; OTPs and personal numbers never
 * reach the queue. Sender shape is not proof of authenticity.
 */
object SmsFilter {
    // DLT headers look like "VM-HDFCBK", "AX-HDFCBK-S", "JD-SBICRD-T".
    private val dlt = Regex("^[A-Z]{2}-[A-Z0-9]{6}(-[A-Z])?$", RegexOption.IGNORE_CASE)
    private val alphanumeric = Regex("^[A-Za-z0-9&_.\\-]+$")

    /** Business sender: a DLT header or an alphanumeric id; never a phone number. */
    fun isBusinessSender(address: String): Boolean {
        val a = address.trim()
        if (a.isEmpty() || a.contains('+')) return false
        if (dlt.matches(a)) return true
        return alphanumeric.matches(a) && a.any { it.isLetter() }
    }

    private val otp = Regex(
        """\b(otp|one[\s-]?time[\s-]?password|verification code)\b""",
        RegexOption.IGNORE_CASE,
    )
    private val moneyHint = Regex("""(rs\.?|inr|₹)\s*\d""", RegexOption.IGNORE_CASE)

    /**
     * DLT core id: drops a 2-letter leading operator part and a 1-letter
     * trailing suffix, upper-cased. Mirrors Dart `senderKey`
     * (packages/ingestion). "VM-HDFCBK-S" -> "HDFCBK".
     */
    fun senderCore(address: String): String {
        val parts = address.trim().split('-').toMutableList()
        if (parts.size > 1 && parts.first().length == 2) parts.removeAt(0)
        if (parts.size > 1 && parts.last().length == 1) parts.removeAt(parts.size - 1)
        return parts.joinToString("-").uppercase()
    }

    fun isCandidate(address: String?, body: String?): Boolean {
        if (address.isNullOrBlank() || body.isNullOrBlank()) return false
        if (body.length > 2000) return false
        if (!isBusinessSender(address)) return false
        if (otp.containsMatchIn(body)) return false
        return moneyHint.containsMatchIn(body)
    }
}
