# Decisions log

Short record of what was decided and why. Longer write-ups are ADRs in this
folder; the product spec is [`spec.md`](../../spec.md). Add new decisions at
the bottom of the right section, with the date.

## Product

| Decision | Why |
|---|---|
| Personal tool; APK published on GitHub for anyone who wants it | Not a commercial app; no Play Store dependency |
| Android only at first | SMS access and background capture are Android-only |
| Goal order: automatic capture and accuracy, then weighted splitting (GST/fees), then the receipts vault | User's stated priorities |
| Accounts in scope: HDFC savings (Acme debit), HDFC Acme credit cards (RuPay and Visa), UPI via GPay (mostly) and Paytm (the owner's accounts, the first corpus; widened 2026-12-02, see below) | GPay doesn't notify outgoing payments, so bank SMS and email are the reliable sources |
| **The product is for any bank, card or wallet, India first; HDFC is the first corpus, not the scope** ([ADR-004](adr-004-multi-institution-ledger.md), 2026-12-02) | The product is for anyone; the owner's accounts only decide what is tested first |

## Distribution

| Decision | Why |
|---|---|
| Two flavors: `capture` (SMS permissions) and `core` (no restricted permissions, `.core` id) | Play Protect in India blocks browser-sideloaded apps declaring SMS/notification permissions; adb installs are exempt |

## Money and splitting

| Decision | Why |
|---|---|
| Money is `int` paise; no `double` near amounts | Exactness |
| Allocation by largest remainder, with BigInt intermediates | Shares always sum exactly to the total |
| Weighted bill split with per-rate GST and fee adjustments | Matches real Zomato/Swiggy bills |
| `packages/domain` is pure Dart (no Flutter) | Testable, reusable by background jobs |

## Capture

| Decision | Why |
|---|---|
| Kotlin `SmsReceiver` writes raw SMS to an encrypted SQLite queue; Dart parses later | Capture must work without a Flutter engine and never lose a message |
| Per-row AES-GCM, keys in Android Keystore; HMAC dedupe hash | SMS are sensitive; the hash can't be brute-forced from the DB file |
| Queue rows are marked, never deleted, by processing | Safe replay and re-parsing |
| ~~Only HDFC senders are captured; OTPs are rejected first~~ (superseded 2026-12-02) | |
| **Capture rule B: keep any business-sender SMS (DLT header or alphanumeric, not a phone number) with an amount; OTPs rejected first** ([ADR-004](adr-004-multi-institution-ledger.md), 2026-12-02) | Banks not in any list are still captured; the model and review sort out promotions |
| Envelope encryption: one random data key, wrapped by the Keystore key, unwrapped once per process (2026-12-01) | Per-row Keystore calls made reads 40x slower; the DB file is still useless without the device Keystore |
| Notifications are private on the lock screen, only for live SMS under 10 min old, and >3 collapse into one | No storms from history imports |

## Parsing and the local model ([ADR-001](adr-001-local-llm.md))

| Decision | Why |
|---|---|
| ~~The LLM proposes, code validates, the user confirms once per format, and the confirmation becomes a deterministic rule~~ (superseded 2026-12-01 by ADR-003) | |
| **The model reads every money message; code validates each reading; confirmed formats are a cross-check** ([ADR-003](adr-003-ai-first-reading.md), 2026-12-01) | User's call: the AI does the heavy lifting. Cost is small and local |
| The prompt has explicit rules and worked examples (synthetic); readings record the prompt hash so prompt changes re-read messages (2026-12-01) | The "mandate = upcoming" prompt wording caused 47 misses |
| Messages are grouped by format signature: bank vocabulary stays literal; names, amounts, numbers, VPAs and mixed IDs are wildcards | One confirmation covers a whole format (689 SMS became 73 formats); direction words can never be wildcarded |
| Validation: spans must be verbatim, the amount must be one of the message's amounts, direction needs a verb, and "will be debited/failed/reversed" makes it a non-transaction kind | Never post a wrong or non-posted transaction |
| Default model: Gemma 4 E2B via LiteRT-LM on GPU | 8/8 correct, 0 unsafe, ~6.5 s/message (ADR-001) |
| The model is user-selectable: any `.litertlm` imported through the file picker | Users can use the models they have; Edge Gallery's files can't be read across apps |
| A self-test (12 synthetic cases) can be run against any model | Lets users judge a model before trusting it |
| Bulk confirm only for **verified** formats: the rule from the first reading must match the model's independent reading of a second message (2026-12-01) | Lets hundreds of messages be confirmed at once without blind trust |
| Model agreement is not proof: code also checks each field's context (an account number must follow "A/c", "Card x", "*"…) and a field the model gave that fails validation counts as disagreement | The model can repeat the same mistake on both messages |
| Direction, "not completed" wording and account context live in code shared by the generic parser and the validator (`direction_words.dart`) | The two can never disagree; the model's "kind" can only make a message a non-transaction |
| Exception (2026-12-02): the model's "upcoming" is overruled when the text has a past-tense money verb and no future/reminder/setup wording at all | Gemma E2B flips "UPI Mandate: Sent" between transaction and upcoming run to run; the text is unambiguous |
| References may be letter-digit codes (NEFT "HSBCN…"), never an IFSC or a name; a copied "IFSC-NAME-…-CODE" chain is cut to its last code | NEFT references were always dropped by the digits-only check |
| Every rule can be undone; the apply job re-parses its messages the ordinary way | Bulk actions must be reversible |
| "Not a payment" is a rule kind (`ignore`), confirmed and undone like any rule; bulk ignore is offered only for formats with no money-movement wording, as a checklist | Promotions and notices leave the list without a separate mechanism |
| User corrections pick fields from spans actually in the message (no free typing) | A corrected rule can never invent data |
| **Bank knowledge is data: an institution registry (sender ids, vocabulary, phrases) in `packages/ingestion`; only HDFC carries vocabulary and phrases for now** ([ADR-004](adr-004-multi-institution-ledger.md), 2026-12-02) | A bank name or phrase added blindly could re-group real HDFC messages, break confirmed rules or flip a direction |
| **India specifics (currency, amount prefixes, reference and IFSC shapes, base vocabulary and phrases) live in one region pack** ([ADR-004](adr-004-multi-institution-ledger.md), 2026-12-02) | No scattered literals; other regions can come later |
| Existing signatures must not change in this refactor; `signatureVersion` stays 4, checked by a golden test (2026-12-02) | Confirmed rules keep matching |
| Signatures are versioned; rules from an older version match by pattern until the apply job re-keys them from a message they parsed. Saved AI readings are found by message id as well as format id | Improving grouping must not break confirmed rules or throw away model work |
| A hyphen never joins tokens (except "e-mandate"); names joined by hyphens still group as one name (signature v4, 2026-12-01) | Users select fields in the message and selections snap to tokens, so "LIMITED-NAME" and "PQR-HSBCN…" must split |
| **Observation has a `kind` (transaction, upcoming, failed, reversal, balance, other); only `parsed` + `transaction` posts** ([ADR-004](adr-004-multi-institution-ledger.md), 2026-12-02) | Status says if the reading is trusted, kind says what the message is; upcoming items leave review |
| Kind rules (2026-12-02): text "not completed" wording sets failed / reversal / else upcoming, and with a verified amount the reading is `parsed`; the model's failed/reversal/upcoming/balance/other sets the kind too, but if the text has a money-moved verb and no "not completed" wording it stays in review (a person settles it); balance/other otherwise → `ignored`. A confirmed rule disagreeing on kind sends the reading to review | The model alone must not hide a real payment; the text alone is enough to keep one out of the ledger |
| Broad future words ("due", "request", "collect"…) make a message `upcoming` only when it has no payment verb at all (shared `textKind`, validator and generic parser), and from that weak signal alone it stays in review unless the model also says upcoming (verb lists are narrow: "processed"); with a payment verb and an unbacked model direction it stays a `transaction` in review, reason "model direction not supported by text" (2026-12-02) | A reminder must not sit in review as a transaction a user could confirm as spend; a "collect request" phrase must not turn a real debit into an upcoming item |
| Stored readings from before kinds: reason "not a completed transaction…" → upcoming, `ignored` → other, else transaction. The apply job starts on every app start, from the Activity screen and when Kotlin attaches the engine; it rewrites legacy readings from the message and then runs "reconcile all". Running twice per start is harmless and heals a race with the rewrite pass (2026-12-02, corrected 2026-12-03) | Old held mandates never post; an old hold that was really a payment is corrected |
| The model's `failed`/`reversal` stands only when the text has failed/declined or reversed/reversal wording (`notPostedKind`); otherwise the reading is a `transaction` in review, reason "model says <kind>, text does not". `balance`/`other` from the model are still `ignored` unless the text has payment wording (2026-12-03, [ADR-004](adr-004-multi-institution-ledger.md)) | The model alone must not hide a real payment, even one whose verb ("charged") is not in the direction lists |
| A confirmed rule's reading is never posted when the text says the message is not completed (`textKind`): it goes to review with the text's kind, reason "not a completed transaction…". Checked once, in `RuleBook.match`, so the live queue job, the apply job and `reparseIfStale` all get it; `ignore` rules are unaffected (2026-12-03, [ADR-004](adr-004-multi-institution-ledger.md)) | Free words are wildcards, so one confirmed format can cover "successfully executed" and "successfully registered" |
| **The prompt input includes the sender; prompt changes land in one commit** ([ADR-004](adr-004-multi-institution-ledger.md), 2026-12-02) | A prompt change re-reads every money message (~75 min) |
| **Model reads known institutions first, newest first, then unlabelled senders; no cap, no pre-model filter** ([ADR-004](adr-004-multi-institution-ledger.md), 2026-12-02) | A filter could hide a real payment |

## App architecture ([ADR-002](adr-002-background-work.md))

| Decision | Why |
|---|---|
| **Work runs in background jobs (WorkManager + headless Dart); screens only start/stop jobs and display saved state** | Scrolling, screen-off, app kill or update must never lose work |
| Jobs save results as they go and resume where they stopped | Model work is slow; restarts must be cheap |
| Long jobs run in the foreground with a progress notification and a Stop action | Survive screen-off; visible and cancellable |
| One parser, in Dart; Kotlin only stores, schedules and notifies | No duplicated parsing logic |
| Two job lanes: `model` (read, formats, selftest) and `rules` (apply, applyVerified); they run independently | Applying or undoing rules never waits minutes for the model |
| The apply job reconciles stored readings with current rules **and** current parser code, and runs on every app start | Parser fixes and interrupted confirms/undos repair themselves |
| Never log message content | Privacy; logs are readable over adb |
| **Polite long reads**: a read with more than `backlogThreshold` (5) messages to read is a *backlog* and runs only while the phone is charging with the screen off, with a `backlogPause` (1.5 s) after each message; up to 5 is a *live* read and runs at once, unconstrained. The read job's existing triggers (app start, the queue worker, the Read button) start an unconstrained "auto" run; Dart decides per round (`readPace`) and, for a backlog, checks `deviceState` (screen `PowerManager.isInteractive`; charging = plugged in, `EXTRA_PLUGGED != 0`, not the battery's CHARGING/FULL status, because the system's charging constraint also counts a plugged phone holding its charge under Pixel Adaptive Charging or the 80% limit) before every message. A backlog re-plans every `backlogRound` (10) messages, so messages that arrive meanwhile go to the front within about 1.5 min. When not allowed it plans again, reads only fresh live captures (`sms-live` within `liveWindow`, 1 h, at most 5; including any that arrived during the run, whose own trigger the busy lane refused), calls `jobDefer` and ends (2026-12-03, fixed the same day) | The full model read over the backlog made the Pixel 8 lag; a newly captured SMS must still be read at once, even with a backlog waiting |
| Re-queue: on `jobDefer` the worker appends (`APPEND_OR_REPLACE`) a "backlog" read to its own unique work: it requires charging (WorkManager constraint) and starts after `BACKLOG_RECHECK_MINUTES` (10) if the screen is on, else after `REQUEUE_MIN_DELAY_MINUTES` (2): every re-queue waits, so a read the system starts but the job finds not allowed can never loop; a backlog run that starts with the screen on re-appends itself without starting an engine. While the process lives, an `ACTION_SCREEN_OFF` receiver replaces a waiting read with an undelayed one (once per screen-off, not a loop). Unplugging mid-run stops the worker (WorkManager reschedules it); saved readings make every restart resume. A model-lane job closes the model (`LlmEngine.close`) when it ends, deferred or not, so GPU memory and RAM are free while the phone is in use (2026-12-03) | Resumes within minutes of screen-off (at once while the process lives, else within 2-10 min) without polling an engine; no new triggers |
| A read that throws (model load, store) is caught per message (only the error's type is logged); that message is skipped for the rest of the run and read again by the next run; after `maxReadFailures` (3) in a row the run ends, and a backlog run that read at least one message still calls `jobDefer` (the 2-min minimum delay prevents a loop). While a backlog waits, fresh live captures are planned again after each read (at most 5 per run) (2026-12-03) | One bad message or a failed model load must not silently stall the backlog; a second SMS during the fresh reads is refused its own trigger by the busy lane |
| Backlog runs usually start with the app in the background, where Android 12+ refuses a foreground service: they run as plain jobs without a progress notification, stopped by the system after about 10 minutes and run again later by WorkManager. So a backlog reads in ~10-minute chunks. A message cut off by the stop may be read again; harmless, as readings are saved per message and recording is idempotent. No battery-optimisation exemption is requested (2026-12-03) | The chunks only cost an engine start each; an exemption is a heavy ask for a background nicety |
| A waiting read (ENQUEUED, tag `mode:backlog`) is reported as `waiting`; it does not make the model lane busy for the UI. Any trigger or the Read button replaces it with an auto run (`REPLACE`); a self-test or formats job replaces it and the read is appended again after it (stopping that job also cancels the chained read; the next app start or capture queues it again). If Read now finds the lane busy, the card says so ("The model is busy; try again in a moment."). **Read now** (`aiJobStart(now: true)`, mode `now`, passed to Dart as the second entrypoint arg) reads everything in one run with no checks and no pause. The AI reading card shows "Waits for charging and screen off" with Stop and Read now; with a backlog idle it offers "Read N messages while charging" and Read now (2026-12-03) | Self-test and formats stay as they were; the user can always override for one run |

## Ledger and reconciliation ([ADR-004](adr-004-multi-institution-ledger.md))

| Decision | Why |
|---|---|
| Journal, observation, ledger: transactions are linked to the observations that evidence them (2026-12-02) | A payment described by several messages is counted once |
| Match by reference first; otherwise same amount, direction, compatible account, within a window (sms/email 30 min, any/statement 3 days) and no evidence from the same source kind yet; one candidate attaches, several go to review (2026-12-02) | Two SMS with the same amount are two payments unless references match |
| Transaction ids stay stable when a reading changes; a transaction with no live evidence becomes `void`, never deleted (2026-12-02) | The model's reading replaces the parser's without creating a duplicate |
| The generic parser's provisional reading posts; a transaction is `verified` when a confirmed rule or validated model reading backs it (2026-12-02) | The app works with no model (spec §8) |
| `review` decisions are stored on the observation and re-decided on every reconcile run; no resolution UI yet (2026-12-02) | They clear themselves when evidence changes |
| Ledger is a Dart-side Drift database encrypted with SQLCipher, key wrapped by the Keystore; matching in pure-Dart `packages/reconciliation`, storage in `packages/storage` (2026-12-02) | Headless jobs already run Dart; matching needs queries |
| Ledger encryption: `package:sqlite3` hook with `source: sqlite3mc` (SQLite3MultipleCiphers) in SQLCipher 4 format; refuses to open without cipher support; key = 32 random bytes wrapped by the Keystore, over `ledgerKey`, passed as a raw key (`PRAGMA key = "x'<hex>'"`); the key is required, no plaintext path in production code (2026-12-03, ADR-004) | Drift's current recommendation; `sqlcipher_flutter_libs` is end-of-life; no OpenSSL to bundle; a raw key skips PBKDF2 on every open; a forgotten key fails instead of writing an unencrypted file |
| Storage reuses `MemoryLedger` as a per-message working set: load what `decide` can read, record, write back the diff, in one database transaction that writes first (2026-12-03) | One implementation of "apply"; the write lock is taken before reading |
| `LedgerStore.record(m, o)` applies the message context itself (`o.withMessage(m)`, idempotent) (2026-12-03) | Callers cannot lose the time, institution or source |
| First open of the ledger file retries (`LedgerStore.openReady`) and the schema is created with `IF NOT EXISTS` (2026-12-03) | The UI and the headless worker may open a fresh file at the same moment; both races (busy, two salts) were reproduced in a test |
| Jobs write the queue row first, then the ledger; a ledger failure is logged (no content) and never fails the job. Each job run opens the ledger once and closes it; the core build (no `ledgerKey`) skips the ledger (2026-12-03) | Capture is never lost to the ledger; "reconcile all" catches up |
| "Reconcile all" runs at the end of the apply job, which the Activity screen starts once per app start. It is a backfill and repair pass that never rolls a reading back: when a message's stored reading differs from the ledger's (or the ledger lacks it), the stored readings are fetched again (once per 25 messages) and the fresh reading is recorded only if it still differs, whatever its reader; a message the ledger holds in review is re-recorded with its own stored reading so the review is re-decided; anything else is a read only. Every job that changes a queue row's reading records it itself right after `complete` (2026-12-03) | Backfills messages captured before the ledger and repairs failed writes; the read job runs at the same time in another lane, so an older snapshot (even an older model reading) must not replace a newer one; a review links no evidence, so nothing else re-decides it |
| The ledger's directory comes from Kotlin (`ledgerDirectory`), not path_provider (2026-12-03) | The headless engines need no plugin to find the file |
| **Track from a date**: one setting, `settings:trackFrom` (local midnight, epoch millis) in the capture queue's encrypted key-value store (`aiPut`/`aiGet`), read by the UI and the headless jobs. Unset → the start of the current month, saved by whichever reader comes first (2026-12-03) | The owner's 90-day import pulled 829 messages and the model read lagged the phone; one stored value means no drift into next month and the same date everywhere. No new Kotlin storage needed |
| Before the track-from date, messages are kept and ignored: captured rows are still completed (and kept current by the apply job's rewrite pass), but the read job never reads them and the queue job, read job, apply rewrite pass and reconcile-all never record them; the ledger summary counts transactions by their time and reviews and upcoming items by their message's time, `>= trackFrom`; older ledger rows stay (2026-12-03) | Capture safety is unchanged; nothing is deleted, so moving the date back is cheap |
| The boundary is the message's sent time (`isTracked`), which is the time a reading carries into the ledger; the import filters by the inbox's received date (Kotlin's indexed `DATE`), bounded to the last 730 days in Dart and Kotlin (2026-12-03) | One comparison everywhere, so a message is counted once or not at all; a message sent just before the date but received after is imported and then ignored |
| Choices: "Start of this month" (default), "Last 3 months" = the 1st of the month two months back (this month and the two before), "Don't import past messages" = today at local midnight. Moving the date earlier saves it first, then imports the extra range (if READ_SMS), starts an auto read (an import that adds nothing schedules no queue worker, but stored messages in the new range still need reading) and starts the apply job; the read job is also started by the existing triggers (the queue worker after an import or capture, and every app start); it reads a range that size as a backlog: only while charging with the screen off (see "Polite long reads" under App architecture). Moving it later only narrows what counts (2026-12-03) | Calendar months match the monthly summary; saving first lets the queue worker record what the import adds; moving earlier also starts a read, since an import that adds nothing schedules none |
| The formats card lists only formats seen from the track-from date on (`formatsToConfirm`); the formats job has no starter in the app (its button went in `7e38036`), so it does no model work on older messages. The apply job still uses every stored message when it drops stale format readings (2026-12-03) | Formats that only occur before the date would otherwise sit on the card forever |
| A payment whose evidence straddles the date (a tracked message attached to a transaction made from an older ledger row) usually keeps the transaction's earlier time and stays uncounted; it is never counted twice (2026-12-03) | It happened before the date, so leaving it out is defensible |

## UI

| Decision | Why |
|---|---|
| Glass look: frosted translucent surfaces (`Glass`) over a gradient backdrop in the palette's sage, lavender and amber (`lib/app/glass.dart`) | User's chosen style (2026-12-01) |
| Blur only large surfaces (cards, nav bar); list rows sit plain inside one blurred card | Backdrop blur is costly on phones |
| Screens take a `MoneySnapshot` (`lib/app/snapshot.dart`), not storage | The ledger can plug in later; the preview uses sample data |
| Web preview is back, **for UI work only**: `flutter run -d chrome -t lib/main_preview.dart`, made-up data, no capture or model (supersedes spec §1 "Flutter Web preview: dropped") | Work on screens without the phone; no fixture-adapter layer needed since screens take plain data |
| Privacy mode blurs every `Amount` | Spec §7 |
| The web preview imports nothing that reaches storage/ffi: device tabs live in `lib/app/device_pages.dart`, imported only by `lib/main.dart`; `AppShell` takes its pages; `test/preview_imports_test.dart` fails if `main_preview.dart` reaches `lib/capture/`, storage, drift, sqlite3 or `dart:ffi`. Later UI reads the ledger through a loader called by device code and passes a `MoneySnapshot` | `flutter build web` broke when UI code started importing the ledger (dart:ffi) |
