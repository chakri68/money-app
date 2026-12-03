# Everyday features on shared foundations: Implementation Plan

Branch `everyday` off `main` (07eea3e). The owner (2026-12-03) asked for all
fifteen everyday features suggested after `real-ui`, and that "the tech side
of things aren't messy — make them reusable and clean". So: a few shared
foundations first, then each feature is a thin layer over them. No feature
builds its own notification, deep link, query, preference or table plumbing.

## Design: foundations (Phase 0)

Each foundation has one owner module, a small typed API, and tests. Features
depend on foundations, never on each other.

| # | Foundation | Where | Used by |
|---|---|---|---|
| F1 | **Insights** (pure Dart, no Flutter, no storage): typed `SpendQuery` (period, direction, category, payee, account, person) → totals/series/top-N; `Period` (day/week/month, local midnight, like-for-like); recurrence detection (series of same payee ± amount drift, cadence weekly/monthly/yearly, next expected date); budget math (left, per-day pace, threshold crossings); anomaly scoring (new payee, amount far above that payee's median, odd hour); digest composition; split settlement (minimal transfers). Input is a plain list of posted txns, so it is testable with property tests. | new `packages/insights` | Overview, budget, digest, subscriptions, bill reminders, alerts, Ask, groups |
| F2 | **Payee memory**: one `payee_profiles` table keyed by (direction, payee key): category choice, usual amount, display-name override, first/last seen, count. Absorbs Task 9's category-correction keys (migration moves them). One read API (`PayeeProfile of(...)`) and one write API. | `packages/storage` + `lib/app/payee_memory.dart` | category change, smart defaults, ask-once, anomaly (new payee), subscriptions naming |
| F3 | **Nudges**: features produce a typed `Nudge` value (kind, title, body, deep link, dedupe key, priority, quiet-hours policy). One `NudgeCenter` (Dart) decides: dedupe, rate limit, quiet hours, user toggles per kind, lock-screen redaction (no amounts or payees on the lock screen by default). One Kotlin `Notifier` posts it on channels per kind. Nothing else calls the notification API. | `lib/app/nudges/`, Kotlin `Notifier.kt` | ask-once, budget alerts, digest, renewals, bill due, unusual charge, auto-settle, ride receipts later |
| F4 | **Routes**: one `AppRoute` sealed type + parser/serializer (`money://add?dir=out`, `money://txn/<id>`, `money://review/<id>`, `money://split/<id>`, `money://budget`, `money://ask`). One handler in the shell opens the right screen or sheet. | `lib/app/routes.dart`, `MainActivity` intent → channel | widget, quick-settings tile, app shortcuts, notifications, share |
| F5 | **Prefs**: typed preferences over the encrypted key-value store (budgets, digest time, alert toggles/thresholds, lock, privacy). One schema with defaults and versioning; readable by headless jobs. | `lib/app/prefs.dart` (+ the existing kv store) | every feature with a setting |
| F6 | **Jobs**: new job kinds registered in the existing background job system (ADR-002): `insights` (recompute recurrences, budget state, anomalies after each apply), `digest` (scheduled), `reminders` (renewals, bills, splits). Each is idempotent and keyed by period, saves as it goes, and emits Nudges through F3. | existing job runner | digest, renewals, bills, alerts |
| F7 | **People & UPI**: people (Task 8) gain VPAs and phone (optional); VPA memory from credits/debits; `UpiLink` builder (`upi://pay?pa=&pn=&am=&tn=&cu=INR`, NPCI escaping, amount in rupees from paise exactly). | `packages/domain` (UpiLink), storage `people` | split reminders, auto-settle, groups |
| F8 | **Blobs**: encrypted file store (per-file key wrapped by the ledger key), content-addressed, reference-counted from rows. | `packages/storage` | receipt photos, backup |
| F9 | **Security**: app lock (biometric/device credential) gate in the shell, privacy mode as a pref + quick-settings tile; backup format (versioned, passphrase-derived key, ledger + blobs + prefs). | `lib/app/security/`, Kotlin tile | app lock, privacy tile, backup/restore |

Rules for features: read state through `MoneySource`/insights, write through
one actions class per feature (like `EntryActions`), notify only via F3, open
screens only via F4, settings only via F5. Each feature gets a preview sample.

## Phases and tasks

**Phase 0: Foundations** (each task: module + tests + docs; no user-visible UI except where noted)
- T1 `packages/insights`: SpendQuery, Period, budget math, recurrence, anomaly, digest, settlement; property tests. Overview switched to it (numbers unchanged: golden test against today's snapshot code).
- T2 Payee memory (F2) with migration of Task 9 keys; category change uses it.
- T3 Nudges (F3) + Routes (F4) + Prefs (F5) together (they meet in the shell); notification permission asked in context, not at start; a Settings "Notifications" section with per-kind toggles.
- T4 Jobs (F6): `insights` job after apply; schedule plumbing for `digest`/`reminders`. From the T3 review: (a) whenever a nudge is deferred, schedule a one-off flush job at `QuietHours.endAfter` (WorkManager `OneTimeWorkRequest` with an initial delay, unique, REPLACE) so held nudges show when quiet hours end, not at the next app open; then the Settings quiet-hours line may say "until quiet hours end"; consider expiring waiting nudges that are stale by then (a digest held two days). (b) The nudge log (`nudge:<kind>`) is read-modify-write per engine: make it safe across engines before jobs post nudges, with a compare-and-set `aiUpdate(key, expected, new)` in `CaptureQueue` (one SQLite transaction) and `NudgeCenter._save` retrying from a fresh load, or by posting every nudge from one job.

**Phase 1: Less typing**
- T5 Quick add from anywhere: home-screen widget (amount keypad deep link + today's spend), quick-settings tile ("Add payment"), launcher shortcuts ("Add cash", "Review"). All via F4.
- T6 Smart defaults: the add sheet suggests payee chips (recent/frequent), the usual amount and category from payee memory.
- T7 Ask once: a new payee landing in "Other" → one Nudge ("Swiggy Instamart → Groceries?") with category actions (notification actions per decisions.md "Nudge actions": `Nudge.actions`, an explicit PendingIntent to a non-exported receiver that stores the action and starts a job; never a `money://` link; answering in the app calls `NudgeCenter.cancel`); remembered in payee memory; batched (max one per hour), never for people. Note (T2 review): a renamed payee has `count == 0` in its facts (facts are keyed by display name) while its choices are still found by raw key: "new payee" must also mean no stored profile; use `markAsked`/`askedCategoryAt` so it asks once.

**Phase 2: Where you stand**
- T8 Budgets: monthly total and optional per-category budgets (Prefs); Overview "₹X left · ₹Y/day"; alert at 80% and 100% once per month per budget (Nudge). Fill `InsightsEntry.budgetNudges` statelessly (dedupe key `budget:<month>:<budget>:<threshold>`; T4 review I3). Edits made in the app chain insights: hand entries do since the T5 review (`LedgerMoneySource._paymentsChanged`); a Review settle/undo that changes payments should too (T4 review M5). Cost note (M12): a live SMS may start up to four light engines; consider skipping the queue worker's chain when a read follows. From the T4 re-review: (R1) wrap the insights pre-run in digest/reminders in its own try/catch so a hook bug cannot abort them; (R2) `job:insights` can be written by two engines (pre-run plus chained run): either do not save insights from the digest/reminders pre-run or make the JobLog write safe and fix its single-writer comment.
- T9 Digest: daily or weekly (owner picks; default daily 9 pm, quiet if nothing happened), tap opens Activity filtered to that day (`ActivityRoute.day/filter` are parsed since T3 but only switch the tab: T9 makes Activity use them).
- T10 Subscriptions and renewals (read saved recurrences via `JobLog.insights()`; chain insights after a category change in the app, T4 review M5): recurrences from insights, a Subscriptions screen (monthly total, next date, last amount, price change flag), heads-up 2 days before an expected mandate/renewal; also gives Upcoming real due dates (closes the TODO).
- T11 Card bills: parse due date and amount from statement/bill SMS (model field + validation like ADR-003), Upcoming shows it, reminder 3 days before, cleared when the bill payment posts (`NudgeCenter.cancel(billDue, tag)`; a "Paid" action goes through the Nudge actions receiver, decisions.md) (reconciliation link; card bill payment is not spend — coordinate with the own-account transfers TODO).

**Phase 3: Splits in real life**
- T11b Pick people from contacts (owner, 2026-12-03): in the split editor's "Add a person" (and anywhere a person is chosen: groups, remind), a "From contacts" action opens the system contact picker (`ACTION_PICK` on phone numbers: no READ_CONTACTS permission, the user picks one contact, the app sees only that one). Store only name + chosen phone number on the person (F7); a person already known by that number is reused, not duplicated; typing a name still works. Works in both flavors. The phone number feeds T12 (WhatsApp share to that number) and VPA suggestions (a credit from `<phone>@<handle>` matches the person). Kotlin side in one `ContactPicker` behind the capture channel (or a small `people` channel); no contact list is ever read or stored.
- T12 Remind (`SplitsRoute.personId` is parsed since T3 but only switches the tab: open that person here): from a person's balance, share a message with a UPI pay link (F7) via the Android share sheet (WhatsApp etc.); the person's VPA remembered.
- T13 Auto-settle: a credit from a known VPA matching one open share exactly → settle with an undo Nudge (Undo is a Nudge action through the non-exported receiver and a job, decisions.md "Nudge actions"; never a `money://` link); partial/over-payment → suggestion only (spec §5).
- T14 Groups and trips: a group with members, payments added to it (from the sheet or by date range), balances and "settle up" with minimal transfers (insights), shareable summary.

**Phase 4: Trust**
- T15 App lock and privacy tile: biometric/device credential on open and after N minutes in background; privacy mode toggle as a quick-settings tile; recents screenshot blocked when locked. Persist privacy mode as `Prefs.privacyMode` (the in-app eye is an unsaved `ValueNotifier` today): the home-screen widget hides its amount while it is on, and the UI engine's Prefs listener already calls `HomeWidget.publish` on that write (T5 review M5); a privacy tile writing it from Kotlin's side must also publish (or go through the same Dart path).
- T16 Encrypted backup and restore: versioned export (ledger, blobs, prefs) with a passphrase; optional Google Drive appdata upload (user signs in themselves); restore on a fresh install; a backup reminder Nudge if none in 30 days. A background job (ADR-002).
- T17 Unusual charge alerts: anomaly scores from insights after each apply → Nudge for high scores (new merchant over a threshold, far above usual, odd hour); thresholds in Prefs; "This is fine" teaches payee memory. Notes (T2 review): a payee with a stored profile is not "new" even when its facts show `count == 0` (renamed); `setPayeeFine` stores only when, so for `farAboveUsual` also store the amount accepted (the `fine` JSON can carry it) or any later amount would pass.

**Phase 5: Recall**
- T18 Ask: plain-language questions → the local model outputs a JSON `QuerySpec` only (period, filters, measure), validated by code against the schema and the ledger's known payees/categories; insights computes the answer; the model never produces numbers (ADR-003 spirit). Shows the query it ran ("Swiggy, Nov 2026, spent") and the matching payments.
- T19 Receipt photos: attach camera/gallery images (and PDFs) to a payment via blobs (F8); viewer in the sheet; included in backup.

**After Phase 5: UI exploration** (owner, 2026-12-03: "After all these are done — we can check out a few ideas for the UI"). With every feature in place, explore a few UI directions together with the owner (references, preview screenshots in both themes, then on the phone) before committing to one; not started until T19 is done.

## Global Constraints
- Read `CLAUDE.md`, `docs/architecture/decisions.md`, ADR-002/003/004 first. Add ADR-005 (this foundations layering) in T1.
- Long work in background jobs (ADR-002); screens read saved state; writes are short user actions.
- Money is int paise; `packages/domain` and `packages/insights` never import Flutter.
- Model output is never trusted for money (ADR-003); new model fields (bill due date, QuerySpec) are validated by code.
- Never log or commit SMS/email content, note text, attachments, or the owner's real values; synthetic data only. Notifications redact amounts and payees on the lock screen by default.
- One way to do each thing: Nudges (F3), Routes (F4), Prefs (F5), payee memory (F2), insights (F1). A reviewer rejects a feature that bypasses them.
- Design tokens only (no colour literals; spacing/radii from tokens in new code); both themes; preview sample for every new screen; preview never imports capture/storage.
- Migrations additive, idempotent, tested on a real file of the previous version and with two engines.
- Checks before each commit: `dart test` in each touched package; `flutter analyze && flutter test && flutter build web -t lib/main_preview.dart` in apps/mobile; both debug APKs when Kotlin changes; Kotlin unit tests when touched.
- Update decisions.md and TODO.md (Done with hashes) in each task. Commit trailer: your own session's Co-Authored-By line. Never push. Never spawn subagents.

## Review Focus
- Foundations used, not bypassed; no duplicated query, notification, route or preference code.
- Numbers on screen and in notifications match insights exactly (paise), tracked range only, no double counting with splits/hand entries.
- Notifications: deduped, rate-limited, quiet hours, redacted on the lock screen, each with a working deep link.
- Privacy: nothing sensitive logged; backup encrypted end to end; app lock cannot be bypassed via deep links or the widget (the widget shows only totals when privacy mode is off).
- Every new job resumable and idempotent; every migration safe on the owner's real ledger.
