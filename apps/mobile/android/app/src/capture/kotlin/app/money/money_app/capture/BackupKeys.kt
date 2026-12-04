package app.money.money_app.capture

/**
 * Which file is the ledger (T16): `ledger.db` until a restore, then the
 * file the restore wrote (`ledger-<millis>.db`). Pure, so the switch's rules
 * are unit-tested; [KeystoreCrypto] stores the pointer.
 */
object LedgerFiles {
    const val DEFAULT = "ledger.db"
    private val NAME = Regex("^ledger(-[0-9]{1,20})?\\.db$")

    /** A ledger file name: never a path, never anything a caller made up. */
    fun validName(name: String?): Boolean = name != null && NAME.matches(name)

    /** The current ledger [name], and the file a restore replaced ([previous], until deleted). */
    data class Pointer(val name: String, val previous: String?)

    /**
     * What the pointer becomes when the restored file [next] is committed
     * over [current]; null when it is already current (a commit repeated
     * after a cut: nothing to do). Committing a file without its key, or
     * the current file under a new key, is refused.
     */
    fun commit(current: Pointer, next: String, hasNextKey: Boolean): Pointer? {
        require(validName(next)) { "bad ledger name" }
        if (current.name == next) {
            require(!hasNextKey) { "the current ledger cannot take a new key" }
            return null
        }
        require(hasNextKey) { "no key for the restored ledger" }
        return Pointer(next, current.name)
    }
}

/**
 * The slots a backup passphrase may be kept in (wrapped by the Keystore):
 * `backup.auto` only while automatic weekly backups are on, `backup.once`
 * and `restore.once` from the owner's "Back up now" or restore until their
 * job ends.
 */
object SecretSlots {
    val ALLOWED = setOf("backup.auto", "backup.once", "restore.once")
    const val MIN = 8
    const val MAX = 1024

    fun check(slot: String?) = require(slot != null && slot in ALLOWED) { "bad slot" }

    /** `x'…'`: sqlite3mc takes such a key as raw bytes, skipping the key derivation. */
    private val RAW_KEY = Regex("^[xX]'[0-9a-fA-F]*'$")

    fun checkValue(value: String?) =
        require(value != null && value.length in MIN..MAX && !RAW_KEY.matches(value.trim())) { "bad secret" }

    /**
     * Unicode NFC: the same passphrase typed on two keyboards (é as one
     * character or as e + accent) is the same bytes, so it opens the backup.
     */
    fun normalise(value: String): String = java.text.Normalizer.normalize(value, java.text.Normalizer.Form.NFC)
}
