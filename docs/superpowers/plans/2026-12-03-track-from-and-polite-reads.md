# "Track from" date and polite model reads: Implementation Plan

Branch `track-from` off `main` (b197e2c). Approved by the owner in chat on
2026-12-03. The owner's complaints, on the phone: the 90-day history import
pulled 829 messages and the full model read made the phone lag a lot. They
want tracking to start at the beginning of this month (or skip the past
entirely), and long model work not to get in the way.

## Design

**Track-from date (one setting).**
- A single stored date, `trackFrom` (epoch millis, local midnight). Readable from
  the UI and from the headless Dart engines (store it where the jobs already
  read state, e.g. the Kotlin side behind the capture channel, or the queue DB).
- Unset on existing installs and new installs. When unset, every reader uses
  the start of the current month, **and the first reader persists that value**
  so it never drifts to the next month by itself.
- Choices offered in the UI: **Start of this month** (default), **Last 3 months**,
  **Don't import past messages** (= today at local midnight, import nothing).
  A date picker for anything else is fine but optional.
- **Import history** fetches only messages with `date >= trackFrom` (Kotlin
  already takes a `since`; replace the fixed 90 days with trackFrom, bounded by
  the existing max).
- **Messages before trackFrom are kept, never deleted, and ignored:**
  - the model read job never reads them (`toRead` filters by message time);
  - they are not recorded into the ledger (process queue, read job, apply
    rewrite pass and reconcile-all skip them; capture still completes every
    queue row as now: completion order and capture safety are unchanged);
  - the ledger summary and any totals count only transactions whose time is
    `>= trackFrom`; ledger rows from before (e.g. today's 829 on the owner's
    phone, backfilled from 90 days) stay in the file but are excluded.
- **Moving the date earlier** imports the extra range (if READ_SMS is granted)
  and starts the normal apply job so they are parsed and recorded; the model
  reads them under the polite rules below. Moving it later just narrows what
  counts.
- UI for now: on the current Activity screen (the UI redesign comes later and
  will reuse this), a "Track from" row showing the date with the three choices,
  and the import button uses trackFrom and says what range it imports.

**Polite long reads.**
- A *backlog* read (more than a handful of messages to read: say > 5, a named
  constant) runs only while the phone is **charging** and the **screen is off**.
  Charging: a WorkManager constraint. Screen: checked between messages
  (PowerManager.isInteractive); when the screen comes on, the job stops cleanly
  and is re-queued so it resumes later (work saved per message already makes
  it resumable). Pick a re-queue mechanism that resumes within minutes of the
  screen going off without hammering (e.g. a periodic/ delayed re-enqueue or
  a screen-off broadcast while the app process lives; document the choice).
- A short pause between messages in backlog mode (named constant, ~1-2 s) so
  the phone does not heat and throttle.
- A *live* read (a newly captured SMS: <= 5 to read) runs at once with no
  constraints, as today.
- The AI reading card shows the waiting state ("Waits for charging and screen
  off") and offers **Read now** to override for this run (no constraints, no
  pause), plus Stop.
- Self-test and formats jobs are unchanged.

## Global Constraints
- Read `CLAUDE.md`, `docs/architecture/decisions.md`, ADR-002/003/004 first.
- Long work stays in background jobs (ADR-002); screens only start/stop jobs and show saved state.
- Money is int paise; `packages/domain` does not import Flutter.
- Never log or commit SMS/email content; synthetic test data only.
- Capture safety: a captured message is never lost; `api.complete` before any ledger work, as now.
- Checks before each commit: `dart test` in each touched package; `export PATH=$HOME/development/flutter/bin:$PATH; cd apps/mobile && flutter analyze && flutter test`; if Kotlin changed, `flutter build apk --flavor capture --debug` and `--flavor core --debug`, plus Kotlin unit tests if touched (`cd apps/mobile/android && ./gradlew :app:testCaptureDebugUnitTest`).
- Commit trailer: your own session's Co-Authored-By line. Never push. Do not spawn subagents.
- Update `docs/architecture/decisions.md` (new rows) and `docs/TODO.md` (Done with hashes) in the task's commit.

## Review Focus
- No captured message lost or left pending because of trackFrom; no double counting at the trackFrom boundary.
- The unset default persists once (no monthly drift) and is the same value in the UI and headless engines.
- Backlog reads truly do not run with the screen on or off charger unless "Read now"; live reads still immediate; job resumes after being stopped.
- Tests check behaviour (jobs, filters, summary), not mocks.

### Task 1: Track-from date

Implement the Track-from part of the Design: storage + default persistence,
import range, filtering in read/process/apply/reconcile-all, ledger summary
filtering, moving earlier triggers import + apply, minimal Activity UI.
Tests (app and/or package level): unset default = start of month and is
persisted; import passes trackFrom; read job skips older messages; older
messages are completed but not recorded in the ledger; summary excludes
older ledger rows; moving earlier imports and records the extra range.
Commit: `Track from a date: import, read and count only from it`.

### Task 2: Polite backlog reads

Implement the Polite long reads part of the Design: backlog vs live
threshold, charging constraint, screen-on stop and resume, pause between
messages, Read now override, card states. Tests for the Dart decision logic
(backlog vs live, pause applied only in backlog, stop on screen-on signal)
and Kotlin where practical (constraint set on backlog requests only).
Commit: `Backlog model reads wait for charging and screen off`.
