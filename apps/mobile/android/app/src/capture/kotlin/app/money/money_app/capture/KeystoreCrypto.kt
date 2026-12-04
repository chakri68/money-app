package app.money.money_app.capture

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.util.Base64
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import java.security.SecureRandom

/**
 * Encryption for the capture queue.
 *
 * Envelope scheme (v2): rows are sealed with a random AES-256 data key held in
 * memory. On disk the data key exists only wrapped (AES-GCM) by a
 * non-exportable Android Keystore key, and it is unwrapped once per process.
 * This avoids one Keystore operation per row, which made reads take ~15 s.
 * The database file alone is still useless without this device's Keystore.
 *
 * v2 rows store `[0x02] + 12-byte nonce` as their IV; 12-byte IVs are v1 rows
 * sealed directly with the Keystore key, still readable until migrated
 * ([CaptureQueue.migrateToDataKey]).
 *
 * HMAC-SHA256 dedupe hashes stay on a Keystore key (one call per SMS).
 *
 * The ledger database key ([ledgerKeyHex]) uses the same envelope: 32 random
 * bytes made once, stored only wrapped by the Keystore key.
 *
 * A restore (T16) writes the backed-up ledger to a new file under a new key
 * ([ledgerKeyNext]) and then switches to it in one SharedPreferences commit
 * ([ledgerCommit]: key, file name and the file it replaces together, so no
 * engine ever pairs a key with the wrong file). Until that commit the old
 * file and key stay current; the replaced file is deleted by Dart after the
 * next successful open ([ledgerForgetPrevious]).
 *
 * Backup passphrases ([secretPut]) are wrapped the same way, one per slot
 * ([SecretSlots]): never stored in plain text.
 */
object KeystoreCrypto {
    private const val AES_ALIAS = "money.capture.queue.aes.v1"
    private const val HMAC_ALIAS = "money.capture.queue.hmac.v1"
    private const val PROVIDER = "AndroidKeyStore"
    private const val PREFS = "money.crypto"
    private const val WRAPPED_KEY = "data_key_v2"
    private const val WRAPPED_LEDGER_KEY = "ledger_key_v1"
    private const val WRAPPED_LEDGER_NEXT = "ledger_key_next"
    private const val LEDGER_FILE = "ledger_file"
    private const val LEDGER_PREVIOUS = "ledger_previous"
    private const val SECRET_PREFIX = "secret_"
    private const val V2: Byte = 2
    private val random = SecureRandom()

    @Volatile private var appContext: Context? = null
    @Volatile private var dataKey: SecretKey? = null
    /** The ledger key, unwrapped, and the wrapped form it came from (a switch changes the latter). */
    @Volatile private var ledgerKey: Pair<String, String>? = null

    fun init(context: Context) {
        if (appContext == null) appContext = context.applicationContext
    }

    /** Unwraps (or creates and wraps) the data key; once per process. */
    @Synchronized
    private fun dataKey(): SecretKey {
        dataKey?.let { return it }
        val key = SecretKeySpec(wrappedSecret(WRAPPED_KEY), "AES")
        dataKey = key
        return key
    }

    /**
     * The ledger database key (SQLCipher, opened in Dart) as 64 lowercase hex
     * characters: 32 random bytes made once, stored wrapped; once per process.
     */
    @Synchronized
    fun ledgerKeyHex(): String {
        // Always from what is stored now (a restore's switch changes it), so
        // the key and the file name come from one state.
        val wrapped = prefs().getString(WRAPPED_LEDGER_KEY, null)
            ?: return hex(wrappedSecret(WRAPPED_LEDGER_KEY))
        ledgerKey?.let { (w, key) -> if (w == wrapped) return key }
        val key = hex(unwrap(wrapped))
        ledgerKey = wrapped to key
        return key
    }

    /**
     * The ledger to open, read in one go so a restore's switch is never seen
     * half way: {key (hex), name (file in the documents directory),
     * previous (the file a restore replaced, still on disk, or null)}.
     */
    @Synchronized
    fun ledgerTarget(): Map<String, Any?> {
        val prefs = prefs()
        return mapOf(
            "key" to ledgerKeyHex(),
            "name" to (prefs.getString(LEDGER_FILE, null) ?: LedgerFiles.DEFAULT),
            "previous" to prefs.getString(LEDGER_PREVIOUS, null),
        )
    }

    /**
     * The key of the ledger a restore is writing (hex): made and stored
     * wrapped on first call, the same one until [ledgerCommit] or
     * [ledgerDiscardNext], so a restore cut short resumes with it.
     */
    @Synchronized
    fun ledgerKeyNext(): String = hex(wrappedSecret(WRAPPED_LEDGER_NEXT))

    /**
     * Makes [name] (written with [ledgerKeyNext]'s key) the ledger, in one
     * commit: its key, its name, and the file it replaces. Calling it again
     * once done changes nothing.
     */
    @Synchronized
    fun ledgerCommit(name: String) {
        require(LedgerFiles.validName(name)) { "bad ledger name" }
        val prefs = prefs()
        val current = LedgerFiles.Pointer(
            prefs.getString(LEDGER_FILE, null) ?: LedgerFiles.DEFAULT,
            prefs.getString(LEDGER_PREVIOUS, null),
        )
        val next = prefs.getString(WRAPPED_LEDGER_NEXT, null)
        val to = LedgerFiles.commit(current, name, hasNextKey = next != null) ?: return
        unwrap(next!!) // the new key opens before anything switches
        val oldKey = prefs.getString(WRAPPED_LEDGER_KEY, null)
        val oldFile = prefs.getString(LEDGER_FILE, null)
        val oldPrevious = prefs.getString(LEDGER_PREVIOUS, null)
        val ok = prefs.edit()
            .putString(WRAPPED_LEDGER_KEY, next)
            .putString(LEDGER_FILE, to.name)
            .apply { if (to.previous == null) remove(LEDGER_PREVIOUS) else putString(LEDGER_PREVIOUS, to.previous) }
            .remove(WRAPPED_LEDGER_NEXT)
            .commit()
        if (!ok) {
            // SharedPreferences applied the edit in memory although the disk
            // write failed: put the old state back, so no reader pairs the
            // new name with the old key (or the reverse).
            prefs.edit()
                .putOrRemove(WRAPPED_LEDGER_KEY, oldKey)
                .putOrRemove(LEDGER_FILE, oldFile)
                .putOrRemove(LEDGER_PREVIOUS, oldPrevious)
                .putString(WRAPPED_LEDGER_NEXT, next)
                .commit()
            throw IllegalStateException("could not switch the ledger")
        }
    }

    private fun android.content.SharedPreferences.Editor.putOrRemove(key: String, value: String?) =
        if (value == null) remove(key) else putString(key, value)

    /** A restore that failed: its key is dropped (its file is Dart's to delete). */
    @Synchronized
    fun ledgerDiscardNext() {
        check(prefs().edit().remove(WRAPPED_LEDGER_NEXT).commit()) { "could not drop the next key" }
    }

    /** The replaced ledger [name] was deleted: forget it. */
    @Synchronized
    fun ledgerForgetPrevious(name: String) {
        val prefs = prefs()
        if (prefs.getString(LEDGER_PREVIOUS, null) == name) {
            check(prefs.edit().remove(LEDGER_PREVIOUS).commit()) { "could not forget the previous ledger" }
        }
    }

    /** Stores [value] (a backup passphrase) in [slot], wrapped by the Keystore key. */
    @Synchronized
    fun secretPut(slot: String, value: String) {
        SecretSlots.check(slot)
        SecretSlots.checkValue(value)
        val normalised = SecretSlots.normalise(value)
        check(prefs().edit().putString(SECRET_PREFIX + slot, wrap(normalised.toByteArray(Charsets.UTF_8))).commit()) {
            "could not store the secret"
        }
    }

    @Synchronized
    fun secretGet(slot: String): String? {
        SecretSlots.check(slot)
        val stored = prefs().getString(SECRET_PREFIX + slot, null) ?: return null
        return String(unwrap(stored), Charsets.UTF_8)
    }

    @Synchronized
    fun secretDelete(slot: String) {
        SecretSlots.check(slot)
        check(prefs().edit().remove(SECRET_PREFIX + slot).commit()) { "could not delete the secret" }
    }

    private fun prefs() = (appContext ?: throw IllegalStateException("crypto not initialised"))
        .getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun hex(bytes: ByteArray) = bytes.joinToString("") { "%02x".format(it) }

    /** `iv:ciphertext` (Base64) of [plain] sealed by the Keystore key. */
    private fun wrap(plain: ByteArray): String {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, aesKey())
        return Base64.encodeToString(c.iv, Base64.NO_WRAP) + ":" +
            Base64.encodeToString(c.doFinal(plain), Base64.NO_WRAP)
    }

    private fun unwrap(stored: String): ByteArray {
        val (iv, ct) = stored.split(":").map { Base64.decode(it, Base64.NO_WRAP) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, aesKey(), GCMParameterSpec(128, iv))
        return c.doFinal(ct)
    }

    /**
     * 32 random bytes stored under [pref] wrapped (AES-GCM) by the Keystore
     * key: unwrapped if present, else made and stored.
     */
    private fun wrappedSecret(pref: String): ByteArray {
        val prefs = prefs()
        val stored = prefs.getString(pref, null)
        if (stored != null) return unwrap(stored)
        val raw = ByteArray(32).also { random.nextBytes(it) }
        // commit(), not apply(): the key must be on disk before anything uses it.
        check(prefs.edit().putString(pref, wrap(raw)).commit()) { "could not store $pref" }
        return raw
    }

    fun isV2(iv: ByteArray) = iv.size == 13 && iv[0] == V2

    private val keyStore: KeyStore by lazy {
        KeyStore.getInstance(PROVIDER).apply { load(null) }
    }

    @Synchronized
    private fun aesKey(): SecretKey {
        (keyStore.getKey(AES_ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER)
        gen.init(
            KeyGenParameterSpec.Builder(
                AES_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return gen.generateKey()
    }

    @Synchronized
    private fun hmacKey(): SecretKey {
        (keyStore.getKey(HMAC_ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, PROVIDER)
        gen.init(KeyGenParameterSpec.Builder(HMAC_ALIAS, KeyProperties.PURPOSE_SIGN).build())
        return gen.generateKey()
    }

    class Sealed(val iv: ByteArray, val ciphertext: ByteArray)

    fun encrypt(plain: ByteArray): Sealed {
        val nonce = ByteArray(12).also { random.nextBytes(it) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, dataKey(), GCMParameterSpec(128, nonce))
        return Sealed(byteArrayOf(V2) + nonce, c.doFinal(plain))
    }

    fun decrypt(iv: ByteArray, ciphertext: ByteArray): ByteArray {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        if (isV2(iv)) {
            c.init(Cipher.DECRYPT_MODE, dataKey(), GCMParameterSpec(128, iv.copyOfRange(1, 13)))
        } else {
            c.init(Cipher.DECRYPT_MODE, aesKey(), GCMParameterSpec(128, iv))
        }
        return c.doFinal(ciphertext)
    }

    fun hmacHex(data: ByteArray): String {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(hmacKey())
        return mac.doFinal(data).joinToString("") { "%02x".format(it) }
    }
}
