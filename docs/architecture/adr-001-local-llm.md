# ADR-001: On-device LLM for SMS field proposals

**Status:** accepted for P1 (2026-12-01) · **Context:** spec §4, §8 P0 LLM spike

## Decision
Use **Gemma 4 E2B (instruction-tuned) via LiteRT-LM on the GPU** (`com.google.ai.edge.litertlm:litertlm-android`) as the model that proposes SMS field spans. The model is an optional, consented download. Everything works without it (generic parser + review).

Drop llama.cpp + Qwen2.5 for this task.

## Evidence (Pixel 8, 12 synthetic HDFC-style messages, `fixtures/sms/synthetic_llm_eval.jsonl`)
Scored by `packages/ingestion/tool/eval_proposals.dart` through the same validator the app uses.

| Runtime / model | Size | Parsed correctly | Held for review | Invalid JSON | **Unsafe** | Kind correct | Median latency |
|---|---|---|---|---|---|---|---|
| llama.cpp CPU, Qwen2.5 0.5B Q4_K_M | 0.49 GB | 2 | 9 | 0 | **0** | 4/12 | ~14 s* |
| llama.cpp CPU, Qwen2.5 1.5B Q4_K_M | 1.1 GB | 7 | 3 | 1 | **0** | 9/12 | ~29 s* (thermal throttling, down to 1.8 tok/s) |
| LiteRT-LM GPU, Gemma 4 E2B | 2.6 GB (+0.8 GB GPU cache) | **8 of 8 transactions, all fields correct** | 3 (mandate, failed, refund→"reversal") | 0 | **0** | 11/12 | **6.5 s** (warm repeat run: ~11 s) |

\* llama.cpp numbers include a model load per message (CLI); Gemma numbers are per message with the engine loaded.

"Unsafe" = a wrong amount or direction accepted as a parsed transaction. It was zero in every run because validation (verbatim spans, code-parsed amounts, keyword-backed direction, kind can only downgrade) rejects bad proposals; model quality decides how much lands in review instead.

## Consequences
- **Footprint:** ~3.4 GB on disk (model + GPU weight cache). Download must be explicit, resumable, checksum-verified, deletable; show size up front. Other apps' copies (e.g. AI Edge Gallery) are not readable by us under scoped storage.
- **First engine load took 4.6 min** (GPU program/weight cache build). Cached load time not yet measured cleanly; must be measured before UX decisions. Load lazily, in the background, after the user opts in; never block capture.
- **No JSON-constrained decoding** in LiteRT-LM: rely on prompt + lenient JSON extraction + validation. Gemma produced valid JSON (in a ```json fence) 12/12.
- **Batch, don't stream:** with format clustering, history import needs one call per *format* (tens), not per message.
- **Background:** LiteRT-LM runs in our process; whether GPU inference is allowed/acceptable from a WorkManager job (battery, thermal, Doze) is untested. Until measured, run proposals when the app is open; live unknown-format SMS get a provisional notification.
- **Devices without a capable GPU / low RAM:** fall back to LiteRT-LM CPU or to no model. Not benchmarked yet.

## Open
- Cached engine load time; peak RAM during inference; battery cost of a history import.
- Eval set is synthetic and small (12). Grow it from redacted real HDFC fixtures before trusting auto-confirmation thresholds.
- License: Gemma 4 E2B GGUF/LiteRT artifacts checked as Apache-2.0 on the mirror used; confirm on the official model card before distributing download links.
