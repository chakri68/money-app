package app.money.money_app.capture

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.SamplerConfig
import java.io.File

/**
 * User-selectable LiteRT-LM models (ADR-001). Models live in
 * filesDir/llm/models (one .litertlm file each); the active one is remembered in prefs.
 * The engine is created lazily and reused; switching models closes it.
 * All calls block and must run off the main thread.
 */
object LlmEngine {
    private const val TAG = "MoneyLlm"
    private const val PREFS = "llm"
    private const val ACTIVE = "active_model"
    private const val MIN_MODEL_BYTES = 10L * 1024 * 1024

    private var engine: Engine? = null
    private var loadedName: String? = null
    private var loadedBackend: String? = null

    fun modelsDir(context: Context) = File(context.filesDir, "llm/models").apply { mkdirs() }

    @Synchronized
    fun models(context: Context): List<Map<String, Any?>> {
        val active = activeName(context)
        return modelsDir(context).listFiles { f -> f.name.endsWith(".litertlm") }
            .orEmpty()
            .sortedBy { it.name }
            .map {
                mapOf(
                    "name" to it.name,
                    "bytes" to it.length(),
                    "active" to (it.name == active),
                    "loaded" to (it.name == loadedName),
                )
            }
    }

    /** Active model name; defaults to the first installed model. */
    @Synchronized
    fun activeName(context: Context): String? {
        val dir = modelsDir(context)
        val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(ACTIVE, null)
        if (saved != null && File(dir, saved).isFile) return saved
        return dir.listFiles { f -> f.name.endsWith(".litertlm") }?.minByOrNull { it.name }?.name
    }

    @Synchronized
    fun select(context: Context, name: String) {
        require(File(modelsDir(context), safeName(name)).isFile) { "no such model" }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(ACTIVE, name).apply()
        if (loadedName != name) close()
    }

    @Synchronized
    fun delete(context: Context, name: String) {
        val f = File(modelsDir(context), safeName(name))
        if (loadedName == name) close()
        f.delete()
        // Drop this model's GPU caches too.
        context.cacheDir.listFiles { c -> c.name.startsWith(name) }?.forEach { it.delete() }
    }

    /** Copies a user-picked .litertlm document into app storage. */
    fun import(context: Context, uri: Uri): String {
        var display = "model.litertlm"
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) display = c.getString(0) ?: display }
        val name = safeName(display)
        require(name.endsWith(".litertlm")) { "Pick a .litertlm model file" }
        val dest = File(modelsDir(context), name)
        val tmp = File(dest.path + ".part")
        context.contentResolver.openInputStream(uri)!!.use { input ->
            tmp.outputStream().use { input.copyTo(it, 1 shl 20) }
        }
        require(tmp.length() >= MIN_MODEL_BYTES) {
            tmp.delete()
            "File is too small to be a model"
        }
        synchronized(this) {
            if (loadedName == name) close()
            if (!tmp.renameTo(dest)) throw IllegalStateException("rename failed")
        }
        return name
    }

    /** One structured-extraction call. Returns raw model text. */
    @Synchronized
    fun propose(context: Context, system: String, message: String, backend: String = "gpu"): String {
        val name = activeName(context) ?: throw IllegalStateException("NO_MODEL")
        if (engine == null || loadedName != name || loadedBackend != backend) {
            close()
            val t0 = System.currentTimeMillis()
            val e = Engine(
                EngineConfig(
                    modelPath = File(modelsDir(context), name).path,
                    backend = if (backend == "cpu") Backend.CPU() else Backend.GPU(),
                    cacheDir = context.cacheDir.path,
                ),
            )
            e.initialize()
            engine = e
            loadedName = name
            loadedBackend = backend
            Log.i(TAG, "loaded $name on $backend in ${System.currentTimeMillis() - t0}ms")
        }
        return engine!!.createConversation(
            ConversationConfig(
                systemInstruction = Contents.of(system),
                samplerConfig = SamplerConfig(topK = 1, topP = 1.0, temperature = 0.0),
            ),
        ).use { it.sendMessage(message).toString() }
    }

    @Synchronized
    fun close() {
        try {
            engine?.close()
        } catch (e: Exception) {
            Log.w(TAG, "close failed: ${e.javaClass.simpleName}")
        }
        engine = null
        loadedName = null
        loadedBackend = null
    }

    private fun safeName(name: String): String {
        val base = name.substringAfterLast('/').replace(Regex("[^A-Za-z0-9._\\-]"), "_")
        require(base.isNotEmpty() && !base.startsWith(".")) { "bad model name" }
        return base
    }
}
