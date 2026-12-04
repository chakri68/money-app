package app.money.money_app.capture

/**
 * Which file is the ledger (T16): `ledger.db` until a restore, then the
 * file the restore wrote (`ledger-<millis>.db`). Pure, so the rules are
 * unit-tested; [KeystoreCrypto] stores the pointer and applies them under
 * its one lock, so a commit, a drop and a revert never interleave.
 */
object LedgerFiles {
    const val DEFAULT = "ledger.db"
    private val NAME = Regex("^ledger(-[0-9]{1,20})?\\.db$")

    /** The file and its journal files. */
    val SUFFIXES = listOf("", "-wal", "-shm", "-journal")

    /** A ledger file name: never a path, never anything a caller made up. */
    fun validName(name: String?): Boolean = name != null && NAME.matches(name)

    /**
     * The current ledger [name], the file a restore replaced ([previous],
     * until deleted), and the file a restore is writing ([next], whose key
     * is held: a key belongs to one file).
     */
    data class Pointer(val name: String, val previous: String?, val next: String? = null)

    /** A restore may write [name] under a new key: never the current or the replaced file. */
    fun mayWrite(p: Pointer, name: String): Boolean = validName(name) && name != p.name && name != p.previous

    /**
     * Whether a key for [name] may be made (or kept) now: a file a restore
     * may write, and no other file's key held, except the one of the
     * attempt this run took over ([replacing]). So a run that stalled past
     * its lease cannot replace the key of the run that took over.
     */
    fun mayMint(p: Pointer, name: String, replacing: String?): Boolean =
        mayWrite(p, name) && (p.next == null || p.next == name || (replacing != null && p.next == replacing))

    /**
     * What the pointer becomes when the restored file [name] is committed;
     * null when it is already current (a commit repeated after a cut:
     * nothing to do). Refused: a file whose key is not the one held
     * ([Pointer.next]: another attempt's, or none), and a file that is not
     * on disk ([exists]), so a run that lost its file never points at it.
     */
    fun commit(p: Pointer, name: String, exists: Boolean): Pointer? {
        require(validName(name)) { "bad ledger name" }
        if (p.name == name) return null
        require(p.next == name) { "no key for this ledger" }
        require(exists) { "the restored ledger is missing" }
        return Pointer(name, p.name, null)
    }

    /**
     * Whether the file [name] may be deleted (an attempt's file a restore
     * gave up on, or an orphan): never the current or the replaced file.
     * Its key goes with it when it is [Pointer.next].
     */
    fun mayDrop(p: Pointer, name: String): Boolean = validName(name) && name != p.name && name != p.previous

    /**
     * The pointer moved back to the file a restore replaced, when the current
     * file is missing ([exists] answers per name) and that one is still there
     * with its key ([hasPreviousKey]); else null. Opening never creates a
     * missing restored ledger: the old one is used again.
     */
    fun revert(p: Pointer, hasPreviousKey: Boolean, exists: (String) -> Boolean): Pointer? {
        val previous = p.previous ?: return null
        if (exists(p.name) || !hasPreviousKey || !exists(previous)) return null
        return Pointer(previous, null, p.next)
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
