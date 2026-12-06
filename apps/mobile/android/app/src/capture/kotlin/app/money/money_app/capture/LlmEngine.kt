package app.money.money_app.capture

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.ModelInfo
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

    /** The engine was created with a vision encoder (F2: receipts). */
    private var loadedVision = false

    /** The most images one receipt is sent as (a PDF's pages, a long photo's parts). */
    const val MAX_IMAGES = 4

    /** What each model file (by name and size) says about images: read once per file. */
    private val visionInfo = HashMap<String, VisionInfo>()

    /** A model file's images: whether it takes them, its tokens per image, its context. */
    data class VisionInfo(val sees: Boolean, val perImage: Int, val context: Int)

    /** Room for the system prompt, the message and a long receipt's JSON (30+ items). */
    const val TEXT_TOKENS = 4096

    /** The vision engine's context when the model file gives no image budget. */
    const val VISION_TOKENS_UNKNOWN = 8192

    /**
     * The vision engine's context (F2 fix wave M11): [images] at [perImage]
     * tokens each plus [TEXT_TOKENS], never more than the model's [context];
     * [VISION_TOKENS_UNKNOWN] (or less) when the file gives no budget.
     */
    fun visionTokens(perImage: Int, images: Int, context: Int): Int? {
        // No budget in the file (F2 fix wave 2, R3): a bounded context, never
        // the model's whole one (a 32k cache is memory the phone may not have).
        if (perImage <= 0) return if (context > 0) minOf(context, VISION_TOKENS_UNKNOWN) else VISION_TOKENS_UNKNOWN
        val want = perImage * images + TEXT_TOKENS
        return if (context > 0) minOf(want, context) else want
    }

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

    /** The engine for the active model, loaded (again) when the model, backend or vision changed. */
    private fun load(context: Context, backend: String, vision: Boolean): Engine {
        val name = activeName(context) ?: throw IllegalStateException("NO_MODEL")
        val current = engine
        // An engine with a vision encoder also reads text: kept for text.
        if (current != null && loadedName == name && loadedBackend == backend && (loadedVision || !vision)) return current
        close()
        val t0 = System.currentTimeMillis()
        val gpu = backend != "cpu"
        val info = if (vision) visionInfo(context) else null
        val e = Engine(
            EngineConfig(
                modelPath = File(modelsDir(context), name).path,
                backend = if (gpu) Backend.GPU() else Backend.CPU(),
                visionBackend = if (!vision) null else if (gpu) Backend.GPU() else Backend.CPU(),
                maxNumImages = if (vision) MAX_IMAGES else null,
                maxNumTokens = info?.let { visionTokens(it.perImage, MAX_IMAGES, it.context) },
                cacheDir = context.cacheDir.path,
            ),
        )
        e.initialize()
        engine = e
        loadedName = name
        loadedBackend = backend
        loadedVision = vision
        Log.i(TAG, "loaded $name on $backend vision=$vision in ${System.currentTimeMillis() - t0}ms")
        return e
    }

    /**
     * Whether the active model takes images (its file has a vision encoder):
     * the model file's own metadata (`ModelInfo.inputModalities`), read once
     * per file. False with no model, or when it cannot be read.
     */
    @Synchronized
    fun seesImages(context: Context): Boolean = visionInfo(context).sees

    @Synchronized
    private fun visionInfo(context: Context): VisionInfo {
        val name = activeName(context) ?: return VisionInfo(false, 0, 0)
        val file = File(modelsDir(context), name)
        val key = "$name:${file.length()}"
        return visionInfo.getOrPut(key) {
            try {
                ModelInfo.from(file.path).use {
                    VisionInfo(it.inputModalities().vision, runCatching { it.maxVisionTokenBudget() }.getOrDefault(0), runCatching { it.maxContextTokens() }.getOrDefault(0))
                }
            } catch (e: Throwable) {
                Log.w(TAG, "model info unreadable: ${e.javaClass.simpleName}")
                VisionInfo(false, 0, 0)
            }
        }
    }

    /**
     * The model looking at [images] (JPEG bytes, at most [MAX_IMAGES]) with
     * [system] and [message]; null when the active model cannot see images
     * or its vision engine does not load (the caller falls back to text
     * recognition). Blocking: on [CaptureMethodHandler.llmIo] only.
     */
    @Synchronized
    fun proposeImages(context: Context, system: String, message: String, images: List<ByteArray>, backend: String = "gpu"): String? {
        require(images.isNotEmpty() && images.size <= MAX_IMAGES) { "images" }
        if (!seesImages(context)) return null
        val e = try {
            load(context, backend, vision = true)
        } catch (ex: Exception) {
            Log.w(TAG, "vision engine not loaded: ${ex.javaClass.simpleName}")
            close()
            return null
        }
        val parts = images.map { Content.ImageBytes(it) } + Content.Text(message)
        return e.createConversation(
            ConversationConfig(
                systemInstruction = Contents.of(system),
                samplerConfig = SamplerConfig(topK = 1, topP = 1.0, temperature = 0.0),
            ),
        ).use { it.sendMessage(Contents.of(parts)).toString() }
    }

    /** One structured-extraction call. Returns raw model text. */
    @Synchronized
    fun propose(context: Context, system: String, message: String, backend: String = "gpu"): String {
        val e = load(context, backend, vision = false)
        return e.createConversation(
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
        loadedVision = false
    }

    private fun safeName(name: String): String {
        val base = name.substringAfterLast('/').replace(Regex("[^A-Za-z0-9._\\-]"), "_")
        require(base.isNotEmpty() && !base.startsWith(".")) { "bad model name" }
        return base
    }
}
