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
 */
object KeystoreCrypto {
    private const val AES_ALIAS = "money.capture.queue.aes.v1"
    private const val HMAC_ALIAS = "money.capture.queue.hmac.v1"
    private const val PROVIDER = "AndroidKeyStore"
    private const val PREFS = "money.crypto"
    private const val WRAPPED_KEY = "data_key_v2"
    private const val WRAPPED_LEDGER_KEY = "ledger_key_v1"
    private const val V2: Byte = 2
    private val random = SecureRandom()

    @Volatile private var appContext: Context? = null
    @Volatile private var dataKey: SecretKey? = null
    @Volatile private var ledgerKey: String? = null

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
        ledgerKey?.let { return it }
        val hex = wrappedSecret(WRAPPED_LEDGER_KEY).joinToString("") { "%02x".format(it) }
        ledgerKey = hex
        return hex
    }

    /**
     * 32 random bytes stored under [pref] wrapped (AES-GCM) by the Keystore
     * key: unwrapped if present, else made and stored.
     */
    private fun wrappedSecret(pref: String): ByteArray {
        val ctx = appContext ?: throw IllegalStateException("crypto not initialised")
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val stored = prefs.getString(pref, null)
        if (stored != null) {
            val (iv, ct) = stored.split(":").map { Base64.decode(it, Base64.NO_WRAP) }
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.DECRYPT_MODE, aesKey(), GCMParameterSpec(128, iv))
            return c.doFinal(ct)
        }
        val raw = ByteArray(32).also { random.nextBytes(it) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, aesKey())
        val wrapped = Base64.encodeToString(c.iv, Base64.NO_WRAP) + ":" +
            Base64.encodeToString(c.doFinal(raw), Base64.NO_WRAP)
        // commit(), not apply(): the key must be on disk before anything uses it.
        check(prefs.edit().putString(pref, wrapped).commit()) { "could not store $pref" }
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
