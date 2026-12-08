# The real UI on the phone, on the ledger: Implementation Plan

Branch `real-ui` off `main` (a28d4f1). The owner (2026-12-03): the app on the
phone "looks shit"; asked to dive in with the existing glass designs and check
the result. The designs exist only in the web preview with sample data
(`lib/main_preview.dart`, `lib/preview/sample_snapshot.dart`); the phone shows
placeholders (`lib/app/shell.dart` `devicePages`) and the capture spike screen
(`lib/features/activity/activity_page.dart`). The ledger (`packages/storage`,
`apps/mobile/lib/capture/ledger.dart`) now holds posted transactions, reviews
and upcoming items, filtered by the Track-from date.

## Design (controller's calls; the owner handed over the how)

- **Keep the existing look**: glass surfaces (`lib/app/glass.dart`), theme,
  the preview pages' layouts. Improve where real data needs it; no restyle.
- **Screens take a `MoneySnapshot`** (`lib/app/snapshot.dart`), built from the
  ledger by a loader that only reads saved state (ADR-002). The preview keeps
  sample data. Extend `MoneySnapshot` where the real data needs it (e.g. a txn
  id for the detail sheet, review item ids); keep the preview compiling.
- **Categories**: the ledger has none. A small data table of payee keywords →
  `Category` (Swiggy/Zomato → food, Uber/Rapido/Ola → transport, Zepto/Blinkit/
  BigBasket → groceries, Amazon/Flipkart/Myntra → shopping, SIP/mutual fund/
  Zerodha/Groww → investments, credits → income, else other). Data, not code
  branches; India-first like the region pack. User editing is out of scope.
- **Overview** from the ledger: spent this month (debits posted, tracked),
  last month for the "vs" chip, income, left this month, daily spend bars,
  category bar, upcoming charges (ledger upcoming items due from today),
  "N things to check" (review count). **Coverage** needs statements: hide the
  card while `coverage == null`. **Splits** has no data source yet: the Splits
  card/tab shows a plain empty state ("Splits come with email receipts").
- **Activity tab** = the real transaction list (`TransactionsPage`) from the
  ledger, newest first, search and filter chips working on real data. The old
  spike content (track-from row, import history, model card, AI reading card,
  formats card, rules, jobs) moves to a **Settings** page reachable from the
  Overview header (gear icon) — same widgets, regrouped, nothing lost.
- **Transaction detail sheet**: tap a row → bottom sheet with amount, payee,
  time, account, reader (AI / your format / parser), verified, and the
  messages linked to it (time + sender only — never the SMS body in logs; the
  body may be shown on screen to the owner since it is their own data).
- **Review tab** from the ledger's review items, each with what's unclear and
  actions to settle it: **It's a payment** (post it), **Same as …** (attach to
  a candidate transaction), **Not a payment** (ignore). A settled decision is
  the user's: stored in the ledger, survives re-reads and reconcile-all
  (decide() must respect a user decision for that message), and can be undone
  from the detail sheet. Unknown-format items keep linking to the existing fix
  format flow.
- **First run** (no Track-from date saved and no stored messages, or a
  "setup done" flag absent): a guided flow — SMS permission → Track from (the
  three choices) → import → model (import .litertlm, or skip: works without
  it) → done. Existing installs with data skip it (mark done).
- **Empty and loading states** on every screen (no data yet, model reading in
  progress, ledger unavailable on the core flavor → friendly message).
- **Web preview builds again**: the UI must not import `packages/storage`
  (dart:ffi) on web; put the ledger behind an interface / conditional import so
  `flutter build web -t lib/main_preview.dart` works. Preview gains the
  Settings page and detail sheet with sample data.

## Global Constraints
- Read `CLAUDE.md`, `docs/architecture/decisions.md`, ADR-002/003/004 first.
- Screens only read saved state and start/stop jobs (ADR-002); no long work in a screen.
- Money is int paise; `packages/domain` does not import Flutter.
- Never log or commit SMS/email content; synthetic test data only.
- Capture safety and ledger invariants (one payment = one transaction, never post a non-payment) hold.
- Material from `package:material_ui/material_ui.dart`; `Glass` surfaces.
- Checks before each commit: `dart test` in each touched package; `export PATH=$HOME/development/flutter/bin:$PATH; cd apps/mobile && flutter analyze && flutter test`; `flutter build web -t lib/main_preview.dart` (from Task 1 on); if Kotlin changed, both debug APK flavors.
- Commit trailer: your own session's Co-Authored-By line. Never push. Do not spawn subagents.
- Update `docs/architecture/decisions.md` (new rows) and `docs/TODO.md` (Done with hashes of earlier commits) in each task's commit.

## Review Focus
- Numbers on screen match the ledger (no double counting, tracked range only, paise exact, credits vs debits).
- User decisions on review items persist through re-reads and reconcile-all, and undo works.
- Nothing lost from the old Activity screen; first run cannot strand an existing install.
- Screens read saved state only; no SMS content in logs.
- Widget tests check real behaviour; preview builds for web.

### Task 1: Web preview builds again; ledger behind an interface
Make `flutter build web -t lib/main_preview.dart` succeed (no dart:ffi on web)
while the device app keeps the real ledger. Add a test or check that guards it
(e.g. a CI-style script or test noted in CLAUDE.md). Commit: `Preview builds for the web again`.

### Task 2: Ledger → MoneySnapshot, categories, Overview and Activity on the phone; Settings page
Loader from the ledger (storage read APIs as needed, tested), category table,
`devicePages` shows Overview, TransactionsPage, Splits (empty state), Review
(read-only list for now); Settings page from the Overview gear holds all the
old Activity spike controls; empty/loading states; preview updated.
Commit: `Overview and Activity from the ledger; Settings page`.

### Task 3: Transaction detail sheet
Tap a transaction → sheet with fields, reader, verified, linked messages; in
preview with sample data. Commit: `Transaction detail sheet`.

### Task 4: Review screen that settles items
User decisions (payment / same as / not a payment) stored in the ledger,
respected by decide() and reconcile-all, undo from the detail sheet; tests in
reconciliation, storage and app. Commit: `Review items can be settled`.

### Task 4b: Held readings on the Review tab
Readings in `needsReview` (model or generic parser could not confirm) are Skip
in the ledger and invisible today. Show them on the Review tab as check items
with the reason, the amount only when `amountChecked`, a **Show message** link
(on-demand read by message id, saved state only, no logging), candidates for
**Same** (same amount and direction, within ±3 days), and the three decisions.
Storage read `heldForReview({since})` (JSON1, no migration), excluding messages
with a user decision; tracked range applies. Noise control: generic holds the
model has not read yet go under "Waiting for the model" (or hide while a read
is queued/running with a model installed); always shown when no model is
installed. "AI and your confirmed format disagree" counts as amount-checked when
the rule and the model agree on amount and direction. Tests per the Task 4 review.
Commit: `Held readings can be settled from Review`.

### Task 5: First-run flow
Guided setup for new installs; existing installs skip it. Widget tests.
Commit: `First-run setup`.

### Task 6: Polish from the phone check
- Display names: prefer the merchant suggestion; brand from a VPA's local part
  (`blinkit.rzp@…` → Blinkit); title-case ALL-CAPS names; strip "VPA " prefixes;
  never use a reference-shaped string (e.g. a mandate UMN) as a title —
  Upcoming cards use the merchant/counterparty. Keep the raw counterparty as a
  secondary line in the detail sheet.
- Categories: subscriptions (YouTube, JioHotstar/Hotstar, Netflix, Spotify,
  Prime, Anthropic/Claude, OpenAI); rent/housing (Zolostays, NestAway, "rent")
  → bills.
- Task 3 minors: method-channel test for `messages`; per-row catch in
  `CaptureQueue.messages`; one `sms:` id helper in ingestion; one debit sign
  convention in list and sheet; institution as the message tile heading.
Commit: `Readable payees and categories; sheet polish`.

### Task 7: Restyle — solid, professional, transparency only on floating chrome
The owner rejected the glass look on the phone (2026-12-03: "theme and the
weird transparency colors"); they want it "professional", "clean transparent
and themed": transparency only where needed. Approved direction (from ~40
Pinterest finance-app references):
- Background solid: dark ≈ #0B0C0E, light ≈ #F4F5F7. No gradient backdrop.
- Cards solid, one step off the background (dark ≈ #17191C, light #FFFFFF),
  radius 24, 1 px hairline border; no blur on any card or list surface.
- Frosted glass (mostly opaque, soft blur) only on floating chrome: the bottom
  tab bar, the top bar once content scrolls under it, and bottom sheets.
- One accent, emerald: dark ≈ #2BD47D, light ≈ #0E9F5A — selected tab, primary
  buttons, income, chart highlight. "Over by" muted red. Category colours a
  small muted set (dots, bar segments). Charts accent + greys.
- Overview: hero spend number large, bold, tabular figures; small muted labels;
  daily bars and category bar in accent/greys; Income and Over by/Left as two
  small stat tiles. Pill chips and buttons; list rows with round icons.
- Light and dark follow the system setting (preview keeps its toggle).
- Same screens, data and behaviour; only the look changes. Applies everywhere:
  Overview, Activity, Review, Splits, Settings, first run, detail and message
  sheets, empty/loading states. Replace `Glass` card usage with a solid surface
  widget; keep a frosted widget for chrome only; remove the gradient backdrop.
- Check: web preview screenshots in both themes at 412 px (headless Chrome) for
  every screen; widget tests still green.
Commit: `Restyle: solid surfaces, emerald accent, glass only on floating chrome`.

### Task 8: Split a payment from Activity
The owner (2026-12-03): "Allow splits from activity too". First slice of spec
§5 (manual splits; the allocation engine, rules, receipts and settlement
matching stay P2).
- Detail sheet (and a swipe/long-press on an Activity row) → **Split**: pick
  people (add by name; remembered), equal by default or custom amounts/shares;
  the shares must add up to the payment exactly (int paise, remainder paise to
  you, tested); your share included.
- Stored in the ledger (new tables `people`, `splits`, `split_shares` in
  `packages/storage`, Drift step migration v2→v3, `CREATE TABLE IF NOT EXISTS`
  style like v1→v2); the split math in `packages/domain` (pure Dart, property
  tests: shares sum to the total, never negative). A split hangs off the
  transaction id and survives re-reads and reconcile-all; if the transaction
  disappears (detach), the split is shown as orphaned, never silently dropped.
- Splits tab: per-person balance (they owe you / you owe them), the split
  payments under each person, **Settle** (mark a share paid, undo). Overview's
  Splits card shows the total owed to you. Activity rows show the split chip;
  the "Split" filter works on real data. Edit and delete a split from the sheet.
- Spend counts only your share? No: Overview keeps counting the full payment
  for now (a split is a receivable); show "₹X owed to you" beside it. Record
  this in decisions.md.
- Preview: sample people and splits. Widget tests for split create/edit/settle.
Commit: `Split a payment with people`.

### Task 9: Add expenses by hand; change a category
The owner (2026-12-03): "We need option to add expense and all too". Spec §3
"Manual quick entry" (P1: cash, corrections, ≤2 taps; widget/tile later).
- **Add**: a "+" on Activity and Overview → sheet: amount (keypad first),
  spent/received, payee, category (prefilled from the payee table), date/time
  (default now), account (optional: cash or a known account), note. Saves at
  once; ≤2 taps for a quick cash expense (amount → Save).
- A manual entry is evidence of source kind `manual` in the ledger (storage:
  new evidence kind; migration only if the schema needs it) and goes through
  `decide()` like any other evidence, so a later SMS for the same payment
  attaches to it instead of counting twice (same amount and direction, within
  the window, single candidate; several → Review). Tests in reconciliation and
  storage for both orders (manual first, SMS first → the manual entry offers
  "Same as" in Review).
- **Edit and delete** a manual entry from the detail sheet (delete is a
  revision with undo, never a silent drop; SMS-backed transactions cannot be
  deleted, only decided "Not a payment" as today).
- **Change category** of any transaction from the sheet; remembered for that
  payee (correction memory, stored in the ledger; the keyword table is the
  fallback). Search and Overview use the corrected category.
- Works in the `core` flavor too (no SMS): manual entries are its main source,
  so the ledger must be available there or the entry stored where core can read
  it; if the core ledger is out of scope, say so in decisions.md and hide "+"
  on core with the existing "unavailable" message.
- Preview: "+" opens the sheet with sample data. Widget tests: quick add, edit,
  delete+undo, category change remembered.
Commit: `Add payments by hand; change a category`.
