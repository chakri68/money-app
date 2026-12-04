package app.money.money_app.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** Backup and restore's Kotlin side (T16): argument checks and the ledger switch. Synthetic values only. */
class BackupChannelTest {
    @Test
    fun suggestedNamesArePlainBackupFileNames() {
        assertEquals("money-2026-12-04.moneybackup", Documents.suggestedName("money-2026-12-04.moneybackup"))
        for (bad in listOf(null, "", "notes.txt", "../x.moneybackup", "a/b.moneybackup", "x\n.moneybackup", "x".repeat(120) + ".moneybackup")) {
            assertThrows(IllegalArgumentException::class.java) { Documents.suggestedName(bad) }
        }
    }

    @Test
    fun onlyContentUrisAreWritten() {
        val uri = "content://com.android.providers.downloads.documents/document/42"
        assertEquals(uri, Documents.documentUri(uri))
        for (bad in listOf(null, "", "file:///sdcard/x.moneybackup", "https://example.com/x", "content://" + "a".repeat(3000))) {
            assertThrows(IllegalArgumentException::class.java) { Documents.documentUri(bad) }
        }
    }

    @Test
    fun onlyFilesInsideTheAppsStorageAreCopiedOut() {
        val root = Files.createTempDirectory("app").toFile()
        val other = Files.createTempDirectory("other").toFile()
        val inside = File(root, "backup/out.moneybackup").apply { parentFile.mkdirs(); writeText("x") }
        assertEquals(inside.canonicalFile, Documents.appFile(inside.path, listOf(root)))
        val escape = File(root, "backup/../../${other.name}/secret").path
        for (bad in listOf(null, "", File(other, "x").path, escape, root.path)) {
            assertThrows(IllegalArgumentException::class.java) { Documents.appFile(bad, listOf(root)) }
        }
    }

    @Test
    fun ledgerNamesAreTheDefaultOrARestoredOne() {
        for (ok in listOf("ledger.db", "ledger-1764836400000.db")) assertEquals(true, LedgerFiles.validName(ok))
        for (bad in listOf(null, "", "ledger.db-wal", "../ledger.db", "other.db", "ledger-x.db", "ledger-1.db/x")) {
            assertEquals(bad, false, LedgerFiles.validName(bad))
        }
    }

    @Test
    fun aCommitSwitchesFileAndKeyOnceAndRemembersTheReplacedFile() {
        val start = LedgerFiles.Pointer("ledger.db", null, next = "ledger-5.db")
        val after = LedgerFiles.commit(start, "ledger-5.db", exists = true)
        assertEquals(LedgerFiles.Pointer("ledger-5.db", "ledger.db", null), after)
        // Repeated after a cut (the key already moved): nothing to do.
        assertNull(LedgerFiles.commit(after!!, "ledger-5.db", exists = true))
        // A second restore replaces the first restored file.
        assertEquals(
            LedgerFiles.Pointer("ledger-9.db", "ledger-5.db"),
            LedgerFiles.commit(after.copy(next = "ledger-9.db"), "ledger-9.db", exists = true),
        )
        assertThrows(IllegalArgumentException::class.java) { LedgerFiles.commit(start, "../x.db", exists = true) }
    }

    @Test
    fun aKeyBelongsToOneFileAndOnlyAFileOnDiskIsCommitted() {
        // The key held is another attempt's (a run that took over made its own).
        val taken = LedgerFiles.Pointer("ledger.db", null, next = "ledger-7.db")
        assertThrows(IllegalArgumentException::class.java) { LedgerFiles.commit(taken, "ledger-5.db", exists = true) }
        // No key held at all (dropped with its file).
        val none = LedgerFiles.Pointer("ledger.db", null)
        assertThrows(IllegalArgumentException::class.java) { LedgerFiles.commit(none, "ledger-5.db", exists = true) }
        // Its key, but the file is gone (deleted by a run that took over).
        val gone = LedgerFiles.Pointer("ledger.db", null, next = "ledger-5.db")
        assertThrows(IllegalArgumentException::class.java) { LedgerFiles.commit(gone, "ledger-5.db", exists = false) }
        // Never a new key for the current or the replaced file.
        val p = LedgerFiles.Pointer("ledger-5.db", "ledger.db")
        assertEquals(false, LedgerFiles.mayWrite(p, "ledger-5.db"))
        assertEquals(false, LedgerFiles.mayWrite(p, "ledger.db"))
        assertEquals(true, LedgerFiles.mayWrite(p, "ledger-9.db"))
    }

    @Test
    fun aStalledRunCannotReplaceTheKeyOfTheRunThatTookOver() {
        // B took over from A1 (dropped it) and holds the key for B1.
        val p = LedgerFiles.Pointer("ledger.db", null, next = "ledger-2.db")
        // A, stalled before its key, asks for A1: refused (another file's key is held).
        assertEquals(false, LedgerFiles.mayMint(p, "ledger-1.db", replacing = null))
        // B asks again for its own: the same key.
        assertEquals(true, LedgerFiles.mayMint(p, "ledger-2.db", replacing = "ledger-1.db"))
        // A run that took over from B replaces B's key.
        assertEquals(true, LedgerFiles.mayMint(p, "ledger-3.db", replacing = "ledger-2.db"))
        // Nothing held: any file a restore may write.
        assertEquals(true, LedgerFiles.mayMint(p.copy(next = null), "ledger-1.db", replacing = null))
        assertEquals(false, LedgerFiles.mayMint(p.copy(next = null), "ledger.db", replacing = null))
    }

    @Test
    fun onlyFilesThePointerDoesNotNameAreDropped() {
        val p = LedgerFiles.Pointer("ledger-5.db", "ledger.db", next = "ledger-9.db")
        assertEquals(false, LedgerFiles.mayDrop(p, "ledger-5.db"))
        assertEquals(false, LedgerFiles.mayDrop(p, "ledger.db"))
        assertEquals(true, LedgerFiles.mayDrop(p, "ledger-9.db"))
        assertEquals(true, LedgerFiles.mayDrop(p, "ledger-3.db"))
        assertEquals(false, LedgerFiles.mayDrop(p, "../ledger-3.db"))
    }

    @Test
    fun aMissingCurrentFileRevertsToTheReplacedOneNeverToNothing() {
        val p = LedgerFiles.Pointer("ledger-5.db", "ledger.db")
        val on = setOf("ledger.db")
        assertEquals(LedgerFiles.Pointer("ledger.db", null), LedgerFiles.revert(p, true) { it in on })
        // The current file is there: nothing to do.
        assertNull(LedgerFiles.revert(p, true) { true })
        // Without the replaced file or its key there is nothing to go back to.
        assertNull(LedgerFiles.revert(p, true) { false })
        assertNull(LedgerFiles.revert(p, false) { it in on })
        assertNull(LedgerFiles.revert(LedgerFiles.Pointer("ledger-5.db", null), true) { true })
    }

    @Test
    fun aDropAndAStaleCommitNeverBothHappen() {
        // The reviewer's interleave, under the one lock: whichever comes
        // first, the other is refused, so the pointer never names a deleted file.
        val start = LedgerFiles.Pointer("ledger.db", null, next = "ledger-5.db")
        // The drop first: the file and its key go; the stale commit is refused.
        assertEquals(true, LedgerFiles.mayDrop(start, "ledger-5.db"))
        val dropped = start.copy(next = null)
        assertThrows(IllegalArgumentException::class.java) { LedgerFiles.commit(dropped, "ledger-5.db", exists = false) }
        // The commit first: the drop is refused (it is current now).
        val committed = LedgerFiles.commit(start, "ledger-5.db", exists = true)!!
        assertEquals(false, LedgerFiles.mayDrop(committed, "ledger-5.db"))
    }

    @Test
    fun secretsGoOnlyInTheirSlots() {
        for (slot in listOf("backup.auto", "backup.once", "restore.once")) SecretSlots.check(slot)
        for (bad in listOf(null, "", "ledger_key_v1", "backup.auto2")) {
            assertThrows(IllegalArgumentException::class.java) { SecretSlots.check(bad) }
        }
        SecretSlots.checkValue("eight ch")
        for (bad in listOf(null, "short", "x".repeat(1025), "x'" + "00".repeat(32) + "'", "X'abcdef0123'")) {
            assertThrows(IllegalArgumentException::class.java) { SecretSlots.checkValue(bad) }
        }
        SecretSlots.checkValue("x'not hex at all'")
    }

    @Test
    fun passphrasesAreNormalisedToNfc() {
        val composed = "caf\u00e9 au lait"
        val decomposed = "cafe\u0301 au lait"
        assertEquals(composed, SecretSlots.normalise(decomposed))
        assertEquals(composed, SecretSlots.normalise(composed))
    }

    @Test
    fun aDocumentIsWrittenWithTruncateFirstThenPlainWrite() {
        assertEquals(listOf("wt", "w"), Documents.WRITE_MODES)
    }

    @Test
    fun oneBadRestoredMessageIsSkippedNotTheBatch() {
        val ok = mapOf(
            "id" to 12, "source" to "sms-live", "sender" to "XX-TESTBK", "body" to "Synthetic",
            "sentAt" to 1L, "receivedAt" to 2L, "status" to "processed", "result" to "{}",
        )
        val rows = listOf(ok, ok + ("body" to "x".repeat(4001)), ok + ("id" to 13))
        assertEquals(listOf(12L, null, 13L), rows.map { CaptureQueue.RestoredEvent.orNull(it)?.id })
    }

    @Test
    fun restoredMessagesAreChecked() {
        val ok = mapOf(
            "id" to 12, "source" to "sms-live", "sender" to "XX-TESTBK", "body" to "Synthetic",
            "sentAt" to 1L, "receivedAt" to 2L, "status" to "processed", "result" to "{}",
        )
        val e = CaptureQueue.RestoredEvent.from(ok)
        assertEquals(12L, e.id)
        assertEquals("{}", e.result)
        for ((k, v) in listOf("id" to 0, "source" to "email", "status" to "deleted", "body" to "", "sender" to null, "sentAt" to "x")) {
            assertThrows(k, IllegalArgumentException::class.java) { CaptureQueue.RestoredEvent.from(ok + (k to v)) }
        }
    }
}
