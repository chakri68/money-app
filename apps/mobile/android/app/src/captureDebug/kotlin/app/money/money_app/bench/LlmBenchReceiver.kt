package app.money.money_app.bench

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.SamplerConfig
import org.json.JSONObject
import java.io.File

/**
 * Debug-only P0 benchmark. Reads files/llm/{eval.jsonl,prompt.md} from the
 * app's internal files dir, runs each message through LiteRT-LM and writes
 * files/llm/out-<tag>.jsonl in the format tool/eval_proposals.dart scores.
 *
 *   adb shell am broadcast -a app.money.money_app.LLM_BENCH \
 *     -n app.money.money_app/.bench.LlmBenchReceiver \
 *     --es model gemma-4-E2B-it.litertlm --es backend gpu --es tag gemma-gpu
 *
 * Only callers holding DUMP (adb shell) can trigger it.
 */
class LlmBenchReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val dir = File(context.filesDir, "llm")
        val model = File(dir, intent.getStringExtra("model") ?: return)
        val backendName = intent.getStringExtra("backend") ?: "gpu"
        val tag = intent.getStringExtra("tag") ?: backendName
        val app = context.applicationContext
        Thread {
            try {
                run(app, dir, model, backendName, tag)
            } catch (t: Throwable) {
                Log.e(TAG, "bench failed: $t")
            }
        }.start()
    }

    private fun run(context: Context, dir: File, model: File, backendName: String, tag: String) {
        val system = File(dir, "prompt.md").readText()
        val rows = File(dir, "eval.jsonl").readLines().filter { it.isNotBlank() }.map { JSONObject(it) }
        val backend = if (backendName == "cpu") Backend.CPU() else Backend.GPU()

        val t0 = System.currentTimeMillis()
        val engine = Engine(
            EngineConfig(modelPath = model.path, backend = backend, cacheDir = context.cacheDir.path),
        )
        engine.initialize()
        val initMs = System.currentTimeMillis() - t0
        Log.i(TAG, "[$tag] engine init ${initMs}ms backend=$backendName model=${model.name}")

        val out = File(dir, "out-$tag.jsonl")
        out.writeText("")
        engine.use {
            for (row in rows) {
                val id = row.getString("id")
                val start = System.currentTimeMillis()
                val raw = engine.createConversation(
                    ConversationConfig(
                        systemInstruction = Contents.of(system),
                        samplerConfig = SamplerConfig(topK = 1, topP = 1.0, temperature = 0.0),
                    ),
                ).use { conv -> conv.sendMessage("SMS: ${row.getString("body")}").toString() }
                val ms = System.currentTimeMillis() - start
                out.appendText(JSONObject().put("id", id).put("raw", raw).put("ms", ms).toString() + "\n")
                Log.i(TAG, "[$tag] $id ${ms}ms")
            }
        }
        Log.i(TAG, "[$tag] done")
    }

    companion object {
        private const val TAG = "MoneyLlm"
    }
}
