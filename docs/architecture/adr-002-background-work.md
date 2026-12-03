# ADR-002: Work runs in background jobs; screens only display it

**Status:** accepted (2026-12-01)

## Context

The first version of "Read with AI" and "Self-test" ran inside the Activity
screen's widgets. Scrolling the card out of view, switching tabs, the screen
turning off or Android killing the app silently threw away minutes of model
work, and the user had to start again. Model work is slow (~6.5 s per
message, 70+ formats), so this is not an edge case.

## Decision

1. **Anything that takes more than a moment, or must not be lost, runs in a
   background job, never in a screen.** This covers SMS processing, local-model
   reading of formats, self-tests, and future imports, email sync and re-parsing.
2. **Jobs are native WorkManager workers running Dart in a headless Flutter
   engine.** The logic stays in one place (Dart). Kotlin only schedules,
   stores and shows notifications.
   - `ProcessQueueWorker` runs `backgroundMain`: drains the SMS queue.
   - `AiJobWorker` runs `aiJobMain(kind)`: `formats` or `selftest`.
3. **Long jobs run in the foreground** (`dataSync` type) with a progress
   notification and a Stop action. WorkManager holds a wake lock, so they
   continue with the screen off.
4. **Jobs save each result as soon as it is ready**, encrypted (the `ai_store`
   and `rules` tables in `CaptureQueue`), **and are resumable**: a job
   restarted after process death or an app update skips work already saved.
   Progress is reported as overall progress (e.g. "24 of 73"), not progress
   since the restart.
5. **Screens only start/stop jobs and display saved state.** The `AiJobs`
   controller polls job status while a job runs and reloads saved results.
   Nothing on screen holds work that cannot be rebuilt from storage.
6. **Inputs that a running job depends on are locked** in the UI (for example,
   model select/delete/import while a model job runs).
7. **One job at a time per kind** (unique work, `KEEP`): starting again while
   one runs is a no-op.

## Consequences

- A cancel takes effect between items: the job checks `jobCancelled` before
  each one, so the current model call (≈6 s) finishes first.
- Two Flutter engines can be alive at once (UI and job); both use the same
  `LlmEngine` singleton, and model calls are serialized on one thread.
- Android 15 limits `dataSync` foreground work to about 6 h/day. That's ample
  for this workload; switch to `specialUse` if it ever isn't.
- Verified on a Pixel 8: progress continued while dozing; after `kill -9` the
  job restarted in 16 s and resumed at 20/73; after reinstall it resumed at 24/73.

- Light jobs (F6, 2026-12-03, ADR-005): `insights`, `digest`, `reminders`
  and `nudgeFlush` run in the same `AiJobWorker`, a lane each, without a
  foreground notification. They are scheduled (a time, or "soon" after a
  ledger change) rather than started by a screen, so their unique work is
  replaced when pending and appended when running instead of `KEEP`
  (decisions.md, Shared foundations). Their bodies are typed entries run by
  `JobRunner`, which saves as it goes and never posts a nudge twice.

## Rules for new code

- Do not start long work from `initState`, a button handler, or a
  `StatefulWidget`'s state. Add a job kind or a worker instead.
- A job must be idempotent: running it twice gives the same stored result.
- Store results incrementally; never hold them only in memory.
- Never log message content: counts, ids and timings only.
