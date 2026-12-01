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
| Accounts in scope: HDFC savings (Acme debit), HDFC Acme credit cards (RuPay and Visa), UPI via GPay (mostly) and Paytm | GPay doesn't notify outgoing payments, so bank SMS and email are the reliable sources |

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
| Only HDFC senders are captured; OTPs are rejected first | Scope and privacy |
| Notifications are private on the lock screen, only for live SMS under 10 min old, and >3 collapse into one | No storms from history imports |

## Parsing and the local model ([ADR-001](adr-001-local-llm.md))

| Decision | Why |
|---|---|
| **The LLM proposes, code validates, the user confirms once per format, and the confirmation becomes a deterministic rule** | Accuracy: the model is only a helper, and confirmed formats need no model at all |
| Messages are grouped by format signature: bank vocabulary stays literal; names, amounts, numbers, VPAs and mixed IDs are wildcards | One confirmation covers a whole format (689 SMS became 73 formats); direction words can never be wildcarded |
| Validation: spans must be verbatim, the amount must be one of the message's amounts, direction needs a verb, and "will be debited/failed/reversed" downgrades to review | Never post a wrong or non-posted transaction |
| Default model: Gemma 4 E2B via LiteRT-LM on GPU | 8/8 correct, 0 unsafe, ~6.5 s/message (ADR-001) |
| The model is user-selectable: any `.litertlm` imported through the file picker | Users can use the models they have; Edge Gallery's files can't be read across apps |
| A self-test (12 synthetic cases) can be run against any model | Lets users judge a model before trusting it |

## App architecture ([ADR-002](adr-002-background-work.md))

| Decision | Why |
|---|---|
| **Work runs in background jobs (WorkManager + headless Dart); screens only start/stop jobs and display saved state** | Scrolling, screen-off, app kill or update must never lose work |
| Jobs save results as they go and resume where they stopped | Model work is slow; restarts must be cheap |
| Long jobs run in the foreground with a progress notification and a Stop action | Survive screen-off; visible and cancellable |
| One parser, in Dart; Kotlin only stores, schedules and notifies | No duplicated parsing logic |
| Never log message content | Privacy; logs are readable over adb |
