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
        val start = LedgerFiles.Pointer("ledger.db", null)
        val after = LedgerFiles.commit(start, "ledger-5.db", hasNextKey = true)
        assertEquals(LedgerFiles.Pointer("ledger-5.db", "ledger.db"), after)
        // Repeated after a cut (the key already moved): nothing to do.
        assertNull(LedgerFiles.commit(after!!, "ledger-5.db", hasNextKey = false))
        // A second restore replaces the first restored file.
        assertEquals(
            LedgerFiles.Pointer("ledger-9.db", "ledger-5.db"),
            LedgerFiles.commit(after, "ledger-9.db", hasNextKey = true),
        )
        assertThrows(IllegalArgumentException::class.java) { LedgerFiles.commit(start, "ledger-5.db", hasNextKey = false) }
        assertThrows(IllegalArgumentException::class.java) { LedgerFiles.commit(start, "ledger.db", hasNextKey = true) }
        assertThrows(IllegalArgumentException::class.java) { LedgerFiles.commit(start, "../x.db", hasNextKey = true) }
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
