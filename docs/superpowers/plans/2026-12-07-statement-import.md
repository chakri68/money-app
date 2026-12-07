# F4 Bank statements to fill gaps and dedupe: Implementation Plan

Branch `everyday` (after `1d18d93`, F3 notes for the model). The owner's request
(2026-12-06): "Option to add bank statements to enrich things while also
deduping". Queued in `docs/TODO.md` ("Queued by the owner", item 4): CSV/XLS
first, column mapping saved per bank, PDF later through the local model with
code checks, and every row through the existing reconciliation so nothing
counts twice.

Spec: §3 lists statement import (CSV, XLS, password-protected PDF, bank and
card) as P1 **ground truth**, and its coverage meter and "Close the month"
flow (statement rows matched / statement rows, payments seen only in SMS,
unmatched rows). The Overview already has an empty coverage slot ("Coverage
needs a statement", `overview_page.dart`), and `TxnSource.statement` already
exists in the snapshot and in the Activity row icon. Both wait for this work.

All examples below are synthetic: no real bank, account, narration or amount.

## 0. What was read

- `CLAUDE.md`, `spec.md` §3–4, ADR-002 (jobs), ADR-003 (the model reads
  every message; code validates), ADR-004 (journal → observation → ledger,
  `decide`, windows, user decisions, stable ids), ADR-005 (foundations).
- decisions.md: ledger and reconciliation (reference first, windows,
  same-source rule, hand entries and `manualWindow`, "Not the same payment"),
  migrations (1 → 10, `IF NOT EXISTS`, `addColumnOnce`, two engines), T11
  (a card bill payment is a transfer), T16 (backup format and jobs), T19
  (schema 10, blobs, receipts following a payment to a new id), PERF-1
  (`runOffUi`), F2 (receipt reading, ML Kit, PDF pages), F3 (notes pass:
  display fields only).
- Code: `packages/reconciliation` (`decide.dart`, `ledger.dart`,
  `manual.dart`), `packages/ingestion` (`observation.dart`,
  `source_message.dart`: `MessageSource.statement` already exists and
  `statementWindow` is 3 days in `decide.dart`), `packages/storage`
  (`database.dart` schema 10, `ledger_store.dart` `record` /
  `_decideAndApply` / `_refreshManualReviews`), `apps/mobile/lib/capture`
  (`ledger.dart` `reconcileAll`, `receipt_jobs.dart`, `off_ui.dart`,
  `ledger_snapshot.dart` message text lookup), Kotlin `Documents.kt` and
  `Receipts.kt` (SAF pickers, the background-queue `money/receipts` channel).

## 1. Product scope

### What a statement adds

1. **Backfill before install, or before the Track-from date.** A savings
   statement of the last 6 months gives every payment of that period, with
   or without SMS.
2. **Payments that never had an SMS.** Cash withdrawals, NACH and ECS
   debits, interest credited, bank charges and the GST on them, small UPI
   debits a bank does not text about, UPI Lite top-ups, card fees, EMI
   lines, reversals. These become new payments.
3. **Confirmation of what SMS already gave.** A row that matches an
   SMS-backed payment attaches to it as evidence. A payment read only by
   the generic parser becomes `verified` when a checked statement row
   backs it.
4. **Balances.** A checked statement gives the account's closing balance on
   its last day (and its opening balance), which the app shows per account.
   SMS balance notices are `kind: balance` and are not stored today; that
   stays out of scope.
5. **Coverage.** Per account and statement period: rows matched / rows, and
   the list of payments from messages on that account in that period that
   the statement does not have (often a failed payment the SMS made look
   real). The owner settles those (Not a payment) from the list.
6. **Own accounts.** Each imported statement makes its account (bank or
   card, institution and last 4 digits) a known own account. That is what
   the "Cash withdrawals and own-account transfers" TODO item needs to pair
   both legs of a move between the owner's accounts (task F4h).

### What it must never do

- **Count a payment twice.** One payment = one transaction, whatever mix of
  SMS, hand entry and statement rows describes it, and whatever order they
  arrive in. Re-importing the same or an overlapping statement changes
  nothing.
- **Override validated data silently.** A statement row never changes an
  SMS-backed payment's amount or direction (a row only attaches to a
  payment with the same amount and direction). For a payment's other fields
  (time, payee, reference) message evidence ranks above statement rows; a
  row only fills fields the messages left empty. Anything ambiguous goes to
  Review; nothing merges without a unique, strong match.
- **Upload or keep anything it does not need.** No network (the release app
  has no INTERNET permission and keeps none). The picked file and its
  password are never written to disk, logged, or kept after the import
  (section 7). No cell, narration or password in any log; counts and
  timings only.
- **Guess.** Amounts come from cells the owner mapped and code parsed, and
  are checked by balance continuity or the statement's own totals. The
  model never supplies an amount, a date or a direction (ADR-003).

## 2. Key decisions (to record in decisions.md as each task lands)

| # | Decision | Why |
|---|---|---|
| D1 | A statement row is a `SourceMessage` of source `statement`, id `stmt:<row key>`, body = its narration, `sentAt` = local noon of its transaction date; its reading is an `Observation` built **by code** from the mapped columns (parser `statement:<formatId>`) and recorded through `LedgerStore.record` like any message | One matcher, one apply path, one undo model (ADR-004); `withMessage` gets rail, mandate and card-payment hints from the narration for free |
| D2 | Rows are read by code, not the model. The mapping the owner confirms is the "confirmed format"; balance continuity (or the statement's printed totals) is the validation. The model only suggests display names and categories for payments a statement alone backs (F4g), through a validated, display-fields-only pass like F3's notes pass | A row is structured data, not free text; 5k rows × 6.5 s of model time would be 9 hours; continuity checks every amount exactly, which no model reading can |
| D3 | An import is **checked** when every row passes balance continuity or the printed totals agree. Checked rows are trusted evidence (`isTrustedReader` accepts `statement:`), so they make a payment `verified`. A file with neither a balance column nor totals imports in **match-only** mode (parser `statement-unchecked:<formatId>`): matched rows attach, unmatched rows go to Review as a batch ("Add all") instead of becoming payments | A wrong sign or column mapping would turn every unmatched debit into a new payment; continuity catches that, and without it the owner looks first |
| D4 | The row key is format-independent: SHA-256 of `v1 | account id | day | direction | amount | balance after (or -) | ordinal`, where ordinal counts identical tuples earlier in the same file. Narration is not in the key | The same statement as CSV and as XLS, or two overlapping months, give the same keys: a re-import is `Skip`, never a second payment |
| D5 | Statement evidence ranks **after** every message (sms, email, notification, manual) when a transaction's fields are derived (`deriveTxn`), whatever its trust; amount and direction are equal anyway. A statement-only payment shows its date without a time | A message's exact time and payee beat a date and a bank narration; a row only fills gaps |
| D6 | Matching rules for a statement row, beyond ADR-004's (all in `decide`, pure, tested): (a) a reference attaches only to a payment with evidence within 6 days; (b) a same-reference payment in the **opposite** direction is not a conflict (a reversal or refund is its own movement); (c) candidates are taken from the nearest day first (0, then 1, 2, 3 days apart); (d) several candidates on the nearest day that are interchangeable (same amount, direction and account, all message-backed, no hand entry) attach to the earliest, so the next identical row takes the next one; (e) a row that would be new but has a same-amount, same-direction payment within the window on **another** account of the same institution goes to Review ("Recorded on card ••1111?"), never to a new payment; (f) a withdrawn row (its import undone) is unlinked before anything else, like a deleted hand entry | (a) a NACH mandate's UMRN repeats every month; (b) a debit and its reversal share one RRN; (c, d) two real ₹500 payments on one day are two rows and two SMS: pair them without a needless review, counts are right either way; (e) a debit card SMS names the card, the statement names the account: the main double-count risk |
| D7 | A reference is taken from a row only when code finds it and it is unique in the file: a UPI RRN (12 digits) in the narration, else the reference column with leading zeros removed, if it matches the region's `referenceShape`. A value seen on two rows of one file is not a reference | Cheque columns full of zeros and repeated mandate ids must never merge payments |
| D8 | Parsing and the mapping preview run in the UI engine on a worker isolate (`runOffUi`); **staging** (all rows of the import written in one database transaction, also off the UI isolate) is one owner action; **deciding** the rows is a resumable job (`statementImport`, a light lane in `AiJobWorker`). The password never leaves the UI engine | WorkManager persists a job's input data, so a password can never go to a job; parsing is seconds and re-doable by picking the file again; deciding 5k rows is the long, must-finish part (ADR-002) |
| D9 | The source file is **not kept**. Rows are kept (with their narration) in the encrypted ledger and in backups | Rows hold everything matching, undo and review need; a kept file would be a second, larger copy of the same data. Narration in the ledger is a deliberate exception to "no message bodies in the ledger": a statement has no capture queue to live in |
| D10 | XLSX, XLS (BIFF8) and HTML-as-XLS are read by our own small readers in a new pure-Dart package `packages/statements`, over `archive` and `xml` (MIT) for XLSX and `pointycastle` (MIT) for the AES of encrypted XLSX; no Kotlin-side parser, no Apache POI | Pure Dart is testable with `dart test` like the rest; POI is ~10+ MB and heavy on Android; jxl is LGPL and unmaintained; the three Dart packages are pure Dart, offline, tree-shaken (budget under 1 MB of APK, measured) |
| D11 | Undo of a whole import is a revision, not a delete: rows only that import brought in get a withdrawn reading and are decided again (their payments voided unless messages back them; splits, receipts and categories follow ADR-004/T19 rules); rows another live import also has stay. Undo runs in the same job | Spec: revision and undo, never silent delete; a re-import after undo brings the same rows (same keys) and the owner's settled reviews back |
| D12 | Statement-only payments post no nudges (no unusual-charge alert, ask-once, quick label or auto-settle); they count in every figure as normal | A backfill of 300 old payments must not ring the phone; owner question Q4 |

## 3. File intake

### 3.1 Picking

- Kotlin `Statements.kt` (capture flavor; the core flavor has no ledger yet):
  `ACTION_OPEN_DOCUMENT`, `CATEGORY_OPENABLE`, MIME types `text/csv`,
  `text/comma-separated-values`, `text/plain`, `text/tab-separated-values`,
  `application/vnd.ms-excel`,
  `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`,
  `application/octet-stream` (some providers label XLS so), and
  `application/pdf` from F4i on. No permission; no persistable grant (the
  file is read once, at once).
- The bytes come back on a new channel `money/statements` on a background
  task queue (as `money/receipts` does: large payloads never on the Android
  main thread), capped at 20 MB, with the display name and size. Nothing is
  copied to the app's storage.
- The kind is **sniffed from the bytes**, never trusted from the name or
  MIME: `D0 CF 11 E0` (CFB: XLS, or an encrypted XLSX), `PK\x03\x04` (XLSX),
  `<` after optional BOM/whitespace with `<table`/`<html` (HTML saved as
  `.xls`, common from Indian net banking), `%PDF` (phase 2), else text
  (CSV/TSV).

### 3.2 Passwords

- **Encrypted XLSX** (ECMA-376 Agile encryption: a CFB file with
  `EncryptionInfo` and `EncryptedPackage`): the app asks for the password in
  a sheet (obscured, no suggestions, no autocorrect, "Not saved anywhere"),
  derives the key (SHA-512 spin, AES-256-CBC per 4 KB segment, the data
  integrity HMAC checked) in the worker isolate, and gets the inner XLSX
  bytes in memory. A wrong password says so and asks again; nothing counts
  attempts or stores them.
- Standard (CryptoAPI, older Excel) XLSX encryption and RC4-encrypted XLS:
  not supported in F4b; the app says "This file's password protection is
  not supported: download it as CSV, or save an unprotected copy" (and F4b
  measures how common it is in the owner's files before more work).
- **PDF passwords**: phase 2 (F4i), through Android's own `PdfRenderer` with
  `LoadParams` (API 35+).
- The password lives in one Dart `String` in the UI engine: a controller
  cleared on dispose, passed to the isolate, never in Prefs, KV, a route, a
  restoration bucket, WorkManager data, a channel to a job, or a log. Dart
  strings cannot be zeroed; the risk is limited to process memory, and is
  stated as such in decisions.md.

### 3.3 Reading into a grid

`packages/statements` turns any file into a `Grid` (rows of cells; a cell is
text, a number, or a date with its source format) with these readers:

| Reader | Notes |
|---|---|
| CSV/TSV | Encoding: UTF-8 (BOM or valid), UTF-16 LE/BE (BOM; Excel "Unicode text"), else Windows-1252. Delimiter sniffed from the first 20 lines (comma, semicolon, tab, pipe: the one giving the most rows of equal width). RFC 4180 quotes, doubled quotes, newlines inside quotes. Trailing empty columns trimmed. |
| XLSX | Zip via `archive`; `xl/workbook.xml` (first visible sheet, the 1904 date flag), `sharedStrings.xml`, `styles.xml` (number formats → which numeric cells are dates), the sheet XML read as a stream. Limits: 100 MB uncompressed, 50k rows, 200 columns; a `<!DOCTYPE` is refused (no entity expansion). |
| XLS (BIFF8) | Our CFB (compound file) reader, then the `Workbook` stream: `BOUNDSHEET`, `SST` (with `CONTINUE` records splitting strings, the classic bug), `LABELSST`, `LABEL`, `NUMBER`, `RK`, `MULRK`, `FORMULA` cached values, `XF` + `FORMAT` for dates, `DATEMODE`. ~500 lines; fuzzed. |
| HTML table | The first `<table>` with the most rows; `<tr>`/`<td>`/`<th>` with entities decoded and tags stripped; `colspan` expanded. |

### 3.4 Values

- **Amounts** to `int` paise only through `Money.parse` style code: Indian
  grouping (`1,23,456.78`), `Rs`/`Rs.`/`INR`/`₹` prefixes, trailing or
  separate `Dr`/`Cr`, parentheses as negative, `-`/blank/`0.00` as empty. A
  spreadsheet number (a double) is accepted only when `x * 100` is within
  1e-6 of an integer; else the row is an error, never rounded.
- **Dates**: `DD/MM/YY`, `DD/MM/YYYY`, `DD-MM-YYYY`, `DD.MM.YYYY`,
  `DD-MMM-YYYY`, `DD MMM YY`, `YYYY-MM-DD`, with or without a time, and
  spreadsheet serials (1900 system with its leap-year bug, or 1904). Order
  is chosen per column over all its cells: a first part over 12 means
  day-first, a second part over 12 means month-first, else day-first (India
  first; the region pack holds the default). The preview shows month names
  ("5 Dec 2026") so a swap is visible. Two-digit years are 2000 + YY. A date
  in the future or outside the statement's period is an error.
- **Direction** in one of four shapes, chosen in the mapping: separate money
  out / money in columns (one filled per row); one amount column plus a
  Dr/Cr column; one amount column with a `Dr`/`Cr` suffix; a signed amount
  (with a "negative means money out / money in" switch: card exports often
  list charges as positive). Continuity (3.6) decides the sign when a
  balance column exists, so the switch is rarely needed.
- **Multi-line narrations**: after the header, a row with no date and no
  amount but text in the narration column continues the previous row's
  narration; a row with nothing in it, or only separators (`*`, `-`, `=`),
  is skipped; the first row after the data with no date and a cell that is
  not a continuation ends the table (footer: totals, legends, disclaimers).
- **Not rows**: an "Opening balance" line (date, balance, no amount) is the
  opening balance, not a row; a zero-amount row is skipped and counted.

### 3.5 Header detection and saved formats

- The header row is the first of the first 40 rows with at least three
  text cells, followed by rows whose cell in some column parses as a date.
  The rows above it (account holder, address, branch) are read only to
  suggest the account's last 4 digits (`X{2,}\d{4}` or `\d{8,}` shapes) and
  the period; they are never stored or logged.
- Column roles are **suggested** from header words kept as data in the
  region pack (`withdrawal`, `debit`, `deposit`, `credit`, `narration`,
  `particulars`, `description`, `balance`, `value date`, `chq`, `ref`), and
  then **proved** by continuity: among numeric columns, code tries the
  debit/credit/balance assignments and both signs and keeps the unique one
  where every balance follows. The owner confirms; suggestions never import
  anything by themselves.
- A **statement format** is saved after the first confirmed mapping:
  signature = SHA-256 of (file kind, the header cells lower-cased with
  whitespace collapsed, column count), like an SMS format signature. It
  holds the mapping (column roles, date order, direction shape, sign), the
  institution (from the registry, or none), the account type (bank, card,
  wallet), a name ("HDFC savings, XLS") and the last account used. The next
  file with that signature skips the mapping screen: one confirm card.
- A format is per bank and file shape, not per account: two accounts at one
  bank share it; the account is chosen per import (suggested from the
  preamble's last 4 digits, else the format's last account).

### 3.6 Checks (code, before anything is staged)

1. **Continuity** (a balance column): ordered as in the file (ascending or
   descending, whichever works), `balance[i] = balance[i-1] + in[i] -
   out[i]` exactly, in paise, for every row. `Cr`/`Dr` on a balance is its
   sign (overdraft). The first failing row is shown ("Row 37: the balance
   does not follow; check money in/out"). A failure blocks import as
   checked; the owner fixes the mapping or imports match-only.
2. **Totals** (no balance column, or as a second check): if the owner picks
   the printed opening and closing balance (or total debits and credits)
   once in the mapping (the format remembers the label cells), `opening +
   in - out = closing` and the sums must agree.
3. **Shape**: every data row has a date and exactly one direction and a
   positive amount; dates move in one direction; no row is dated after
   today.
4. **Overlap**: for the chosen account, rows of the new file inside a period
   an earlier live import covered are compared with the stored rows by key.
   Any difference ("4 rows differ from the statement imported on 3 Dec") is
   shown with the rows, and the owner chooses Import anyway or Cancel. This
   is what stops a mismatched key from becoming a second payment.

## 4. Rows into observations

- `statementRow` (in `packages/statements`) builds, per data row:
  - `SourceMessage(id: 'stmt:<key>', source: statement, sender: <format
    name>, senderKey: 'statement', institutionId: <format's>, sentAt:
    receivedAt: <local noon of the transaction date>, body: <narration>)`;
  - `Observation(status: parsed, parser: 'statement:<formatId>' or
    'statement-unchecked:<formatId>', kind: transaction, amountMinor,
    direction, accountLast4: <account's last 4>, reference: <D7>,
    counterparty: <a UPI id found in the narration, else the narration
    with whitespace collapsed, cut to 60>, amountChecked: true, source:
    statement)`.
- Local noon keeps a date inside its own day in every `Period` and window
  comparison, and within 12 h of any time that day.
- `record` applies `withMessage`: `railIn`, `mandateIn` and `cardPaymentIn`
  read the narration. Tests check that synthetic narrations of each rail,
  a NACH debit, a card bill payment and a card refund are read as expected,
  and that nothing here changes SMS signatures (golden test unchanged:
  signatures hash SMS text only).
- The account: `accountIdFor(institutionId, last4)`, the same id SMS
  readings give, so a statement's account and its SMS meet. The import
  sets the account's type (bank or card) when it is still `unknown`.

## 5. Matching and dedupe (`packages/reconciliation`)

What a row meets, with today's `decide` plus D6:

| Row meets | Outcome |
|---|---|
| Nothing within 3 days (amount, direction, compatible account) | `NewTxn` (checked import) or Review "Not on any message; add it?" (match-only) |
| One SMS/email-backed payment, same amount and direction, nearest day | `Attach`: corroboration. The payment keeps its fields; it becomes `verified` if it was not |
| Same reference (D7), same amount and direction, evidence within 6 days | `Attach`, before the window |
| Same reference, same direction, other amount | Review (as today: "same reference, different amount or direction") |
| Same reference, opposite direction | Ignored as a reference; windowed as usual (a reversal row becomes its own credit) |
| Several on the nearest day, interchangeable | `Attach` to the earliest; the next identical row takes the next |
| Several, not interchangeable | Review "several transactions match" |
| A payment that already has a statement row | Not a candidate (same-source rule): two identical rows are two payments |
| A hand entry, same account named | `Attach` (as for an SMS) |
| A hand entry naming no account or another one | Review `reviewMaybeEnteredByHand` (existing reason) |
| A cash hand entry | Never (as today) |
| Same amount and direction on another account of the same institution | Review "Recorded on card ••1111?" (D6e). Settling **Same as** offers "Card ••1111 is a card on account ••2222: remember", stored as an account link so later rows match it directly |
| Its own earlier import (same key) | `Skip` (unchanged reading) or `KeepAndRefresh` (better narration, or a model name added) |
| Its import undone | Unlinked; the payment is voided unless other evidence backs it |

Also:

- **Order.** The job records rows oldest first (file order reversed when
  the file is newest first), so D6d is deterministic.
- **Messages arriving after a statement** (Track-from moved back, or a late
  SMS): an SMS meets a statement-only payment through the existing
  sms↔statement window (3 days) and attaches. A hand entry made after it
  goes to Review "Already recorded?" as today.
- **Reviews of rows are re-decided** when evidence changes: the apply job's
  reconcile pass, which re-records only SMS from the capture queue today,
  also re-records `stmt:` rows in review from their stored reading (the
  observation row holds it; no queue). Like hand entries, a `stmt:` row in
  review whose candidate is voided is decided again in the same write
  (`_refreshManualReviews` generalised to both prefixes).
- **Own-account transfers** have two legs on two accounts with opposite
  directions: they never merge (different direction and account). Marking
  both legs as transfers is F4h.
- **Card statements**: purchases match card SMS (the card's last 4 is the
  account); the "payment received" credit is the card leg of a bill payment
  and is a transfer by T11's rule when its narration names the card or it
  sits on a card account (to be checked against T11's code in F4c, with a
  refund credit test so a refund is never taken for a bill payment); fees,
  interest, GST on fees and EMI lines are new payments.
- **Idempotency** (spec: "0 duplicates on replay"): same file twice; the
  same month as CSV and XLS; two overlapping months; import, undo,
  re-import; an import cut at row 1,000 and resumed; SMS then statement and
  statement then SMS; in every case the posted set and the totals are
  identical (property test over shuffled arrival orders in `MemoryLedger`).

## 6. Enrichment

- **Fields**: by D5 a row fills only what messages left empty
  (`deriveTxn`'s `firstOf` fallback): a reference, an account, a payee when
  the SMS had none.
- **Names and categories** (F4g): for payments that only statement rows
  back, and for matched payments whose shown name is still a bare UPI id or
  "Payment", the model lane runs a narrow **statement names pass** (like F3's
  notes pass, ~2k characters, synthetic examples): input = the narration;
  answer = `merchant_name` (taken only when grounded in the narration by the
  validator's `merchantGrounded` rule) and `category` (one of
  `readingCategories`, never income for a debit). Amount, direction and
  date are never read from the answer. It is saved by re-recording the row
  with `merchantSuggestion`/`categorySuggestion` set (`KeepAndRefresh`,
  same payment id). It runs after SMS reads, under the polite-read rules
  (a backlog only while charging with the screen off), resumable, saved
  per row. Owner notes (F3) apply through the same slot.
- **Payee memory** is not written: it holds only what the owner chose (F2).
  Statement-created payments get the owner's earlier choices through the
  same payee key (a UPI id from a narration is the raw key an SMS gives),
  and the category order stays `shownCategory`'s.
- **Balances per account** (F4g): insights gets `AccountBalance` values
  (account, day, paise, from which import) and computes "₹X on 30 Nov, from
  your statement" plus "₹Y in and ₹Z out recorded since". No figure is
  shown as today's balance (missing SMS would make it wrong).
- **Coverage** (F4g): insights computes per account and statement period:
  rows matched / rows, and the message-only payments on that account in the
  period. This fills the Overview's coverage slot and the import result.

## 7. Storage (`packages/storage`, schema 11)

New tables (one Drift step 10 → 11, additive, `IF NOT EXISTS` for tables
and indexes, like T19's v10):

| Table | Columns | Notes |
|---|---|---|
| `statement_formats` | id, signature (unique), name, institution_id, account_type, mapping (JSON, `{"v":1,…}`), created_at, updated_at | One per bank file shape |
| `statement_imports` | id, format_id, account_id, file_kind, period_from, period_to (local days), rows, mode (`checked` \| `matchOnly`), checks (JSON), opening_minor, closing_minor, state (`staged` \| `deciding` \| `done` \| `undoing` \| `undone`), cursor, counts (JSON), created_at, finished_at, undone_at | No file name or file bytes |
| `statement_rows` | message_id (PK, `stmt:<key>`), account_id, day, amount_minor, direction, balance_minor, value_day, narration, reference | Index `(account_id, day)`. The narration is the row's "message text" for the sheet and Review |
| `statement_row_imports` | message_id, import_id (PK both), position | A row is live while any of its imports is not undone |
| `account_links` | alias_account_id, account_id (PK both), created_at, removed_at | "Card ••1111 is on account ••2222", from a settled review; read by `decide` through `LedgerView` (no rows exist before F4, so SMS matching is unchanged until the owner adds one) |

`LedgerStore` API (each one database transaction, write first):
`saveStatementFormat`, `statementFormatBySignature`, `stageImport(format,
account, rows, checks)` (returns the import id; rows already stored keep
their row and gain a membership), `importRowsFrom(importId, cursor, n)`,
`markImportProgress`, `finishImport(counts)`, `beginUndo` / `rowsOnlyIn`,
`statementImports()`, `statementRow(messageId)`, `addAccountLink` /
`removeAccountLink`. The rows themselves go through `record`.

Migration rigour (as T19): `dart run drift_dev make-migrations`, schema
snapshot `drift_schemas/ledger/v11`, generated helpers; tests: v10 → v11
schema equality, a v10 file **with data** (posted payments, splits,
receipts) upgraded in place with nothing changed, an upgrade cut short and
re-run, two engines upgrading at once, validation from every version 1–10
to 11. An older APK cannot open a v11 ledger ("Couldn't open your ledger",
as for every step).

Backup: the backup copies every ledger table from `sqlite_master`, so the
new tables travel inside the passphrase-encrypted container with their meta
hashes; a v11 backup is `BackupTooNew` for an older build; a v10 backup
restores and migrates. Tests: round trip with statement tables; restore of
a v10 backup. Statement formats are in the ledger, so they travel too. The
job's run record (`statement:run`) is device-only KV, like
`receiptImport:<id>`.

## 8. Jobs (ADR-002, PERF-1)

- **UI engine, worker isolate** (`runOffUi`): sniff, decrypt, read the grid,
  detect header and mapping, run the checks (5k rows: well under a second
  after reading; recomputed on each mapping change, debounced), and finally
  **stage**: one database transaction writing the import and all its rows,
  run in the worker with its own ledger connection (`openLedger(sameIsolate:
  true)`), as the snapshot load does. If the app dies before staging, the
  owner picks the file again; nothing half-written exists.
- **Job `statementImport`** (Dart `JobKind.statementImport`, label
  "Statement import"; Kotlin `LANES`/`LIGHT`, unique work
  `money.ai.statementImport`, `KEEP`): modes `import <id>` and `undo <id>`.
  It records rows from the import's `cursor`, oldest first, saving the
  cursor every 100 rows and the run record (`statement:run`: import id,
  mode, done, total, updatedAt) for the screen's poll. Re-recording a row
  already recorded is a `Skip`, so a cut run resumes safely from the saved
  cursor. Cancel between rows. 5k rows at ~10 ms a decision is about a
  minute, inside WorkManager's 10-minute window; a longer run is cut and
  resumes (the next run is chained at the end of the cut one). Measure on
  the phone in F4e; if 5k rows ever exceed a few minutes, run it in the
  foreground with a progress notification like the model jobs.
- At the end: counts saved on the import, insights chained (figures
  changed), the receipts clean-up booked if payments were voided (undo).
- **Inputs locked while it runs** (ADR-002 rule 6): a second import of the
  same account and Undo wait ("An import is running"); other imports queue
  behind it (one job at a time).
- The **names pass** (F4g) is a mode of the model lane, after SMS reads,
  never blocking them.

## 9. PDF (phase 2, F4i: later)

- **Text first, no new dependency**: Android 15 (API 35) `PdfRenderer` opens
  password-protected PDFs (`LoadParams` with the password) and gives each
  page's text with its bounds (`Page.getTextContents()`); to be verified on
  the Pixel 8 in F4i before any code. Code rebuilds rows by y and columns by
  x (the F2 receipt row rebuild, generalised), into the same `Grid`, then
  the same mapping, checks and job.
- **Scanned or image-only PDFs**: pages drawn (as F2 does) and read by the
  bundled ML Kit text recognition (already in the APK), into the same grid.
  The model may suggest the header row and column roles from page images or
  text (vision when `LlmEngine.seesImages`), never values.
- **Checks are mandatory**: a PDF imports checked only with continuity or
  totals passing on every row; OCR or layout mistakes show up there. A PDF
  without a balance column (most card statements) imports match-only.
- Below API 35: PDF is not offered for password-protected files
  (pdfbox-android, Apache 2.0, ~3–4 MB with its crypto, is the fallback if
  the owner needs it; not planned).

## 10. UI

- **Where**: Settings → **Statements** (beside Backup): "Import a statement",
  then the imports list (account, period, "212 rows · 180 matched · 25 new ·
  7 to review", checked or match-only, Undo). Later, "Close the month" on
  Review starts the same flow (spec §3). Q2.
- **Flow**: picker → password sheet if needed → "Reading…" (worker
  isolate) → known format: confirm card (format, account, period, rows,
  "Balances add up for all 212 rows", overlap note if any) → Import; new
  format: mapping screen → confirm card.
- **Mapping screen** (`lib/features/statements/`): the header row picker; a
  horizontally scrolling preview of the first rows with a role chip per
  column (Date, Details, Reference, Money out, Money in, Amount, Dr/Cr,
  Balance, Ignore); date order shown with month names; the sign switch only
  for a signed amount; the account (existing accounts, or institution + last
  4 + bank/card); the checks panel, live; Save as "<name>". `Surface`
  cards, tokens only, both themes, large text.
- **Progress**: the confirm card turns into the job's saved progress ("1,200
  of 5,000"); the owner may leave; Settings shows it while it runs.
- **Results**: "212 rows: 180 matched, 25 new, 7 to review, 0 already
  imported" with links: the new payments (Activity filtered by this import),
  the 7 in Review, "2 payments from messages are not on this statement"
  (a list with Not a payment / Keep), "Balance on 30 Nov ₹…", and Undo
  import (confirm: "25 payments this statement added will be removed;
  matched payments stay").
- **Review**: rows grouped under "From your statement" with date, narration
  and amount; match-only imports get "Add all as payments".
- **Payment sheet**: the evidence list shows "Statement · ••2222 · 5 Dec"
  with the narration under "Show message" (from `statement_rows`, not the
  queue); a statement-only payment shows its date without a time.
- **Preview** (sample data only, no `capture`/storage imports):
  `?open=statements|statement-map|statement-confirm|statement-progress|statement-result|statement-review`.

## 11. Tasks

Each task: tests first where the logic is pure, `dart test` per touched
package, `flutter analyze && flutter test && flutter build web -t
lib/main_preview.dart` in `apps/mobile`, both debug APKs and Kotlin unit tests
when Kotlin changes; decisions.md and TODO.md updated; synthetic fixtures
only (a generator script in `packages/statements/tool/` writes them; no
owner file is ever committed or quoted).

### F4a: Statement core (pure Dart, no I/O beyond bytes)
New `packages/statements`: `Grid`, CSV/TSV reader (encodings, delimiters,
quotes), header detection, `StatementMapping` (roles, date order, direction
shape, sign; JSON `v1`), value parsers (amounts, dates, Dr/Cr), multi-line
narrations, footer stop, continuity and totals checks with the sign/column
proof, row keys (D4), references (D7), format signature, `statementRow` →
(`SourceMessage`, `Observation`).
- Tests: every date and amount shape; day/month order; Excel serials both
  systems; continuity ascending and descending, with overdraft; one broken
  row found; identical rows get ordinals; same rows from two "formats" give
  the same keys; repeated reference dropped; narration continuation; fuzz
  (random bytes never throw, never produce a row with a non-integer amount).
- Risks: date order on a file whose days are all ≤ 12 (preview shows month
  names; continuity does not catch a date swap). Region pack gains header
  words as data.

### F4b: Spreadsheet readers and encrypted XLSX
CFB reader, BIFF8 reader, XLSX reader (`archive`, `xml`), HTML-table reader,
byte sniffing, Agile-encryption decryption (`pointycastle`). Licences
checked and recorded (MIT, pure Dart, offline); APK size measured before and
after (`flutter build apk --analyze-size`), budget 1 MB.
- Tests: synthetic fixtures for each kind (XLS written by a fixture tool,
  XLSX with shared and inline strings and date styles, HTML-as-XLS, an
  encrypted XLSX with a known synthetic password, a wrong password, a zip
  bomb, a DOCTYPE, a truncated file, an SST split across `CONTINUE`).
- Risks: BIFF edge cases in real bank files (the owner checks his own files
  on the phone and reports only pass/fail and the error class); CryptoAPI
  encryption unsupported.

### F4c: Reconciliation for statement rows
`decide`/`deriveTxn` changes D5, D6 (a–f), `isTrustedReader` accepts
`statement:` (callers audited), `LedgerView.accountLinks`, match-only rows
go to Review instead of `NewTxn`, new review reasons. `MemoryLedger` stays
the reference.
- Tests: the table in section 5 row by row; SMS + email + statement triple
  counted once; reversal pair; monthly NACH with a repeated mandate id;
  two identical ₹500 rows against two SMS; a debit card SMS against the
  account's row (review, then remembered link attaches); hand entries;
  withdrawn rows; property test: any arrival order of SMS, hand entries and
  two overlapping imports gives the same posted set and totals; existing
  reconciliation tests unchanged (no statement evidence, no change).
- Risks: the nearest-day rule pairs the wrong one of two same-amount
  payments when posting lags (counts stay right; the coverage list shows
  the leftover); T11 refund versus bill-payment credit on a card account.

### F4d: Storage, schema 11
Tables of section 7, migration and its tests, `LedgerStore` API, the
`stmt:` review re-decide (generalised `_refreshManualReviews` and a
reconcile-pass step), account type set on import, statement text for
`message()`/`detail()`, backup round trip.
- Risks: staging 5k rows in one transaction (measure; batch inserts).

### F4e: Picker, staging and the import job
Kotlin `Statements.kt` + `money/statements` channel (background queue, 20 MB
cap, no copy, no logging), Dart `StatementActions` (pick, parse off-UI,
stage off-UI), job kind `statementImport` (import and undo modes, cursor,
run record, cancel, chain insights), statement-only payments excluded from
nudges (D12), overlap check before staging.
- Tests: job resumes from the cursor after a cut; undo after a partial
  import; two imports queue; a password never reaches KV, Prefs, routes or
  the job (test inspects what is written); Kotlin unit tests for the
  channel's limits.
- Phone: 5k-row file timing; kill during the job and resume; screen off.

### F4f: Screens
Settings → Statements, password sheet, mapping screen, confirm card,
progress, results, Review group, payment-sheet evidence, date-only rows,
preview samples and routes, large text, both themes, privacy mode (amounts
covered, narrations shown only on "Show message").
- Tests: widget tests per state; preview imports guard.

### F4g: Enrichment and coverage
Statement names pass (model lane, polite, resumable, validated, display
fields only), insights `AccountBalance` and coverage (pure, property tests),
the Overview coverage card filled, the results' "not on this statement"
list.
- Risks: the model naming bank narrations badly (grounding check limits it
  to words in the narration; the owner's choices and payee memory win).

### F4h: Own accounts and transfers (with the TODO item)
Shared with "Cash withdrawals and own-account transfers": accounts with an
imported statement are own accounts; insights pairs a debit on one own
account with a credit of the same amount on another within 3 days, uniquely,
into `MoneyFlow.transfer` for both legs (ambiguous pairs stay spend/income
and the sheet offers "Moved between your accounts?"); a card bill payment's
bank leg and card leg pair the same way. Cash withdrawals as a transfer to
Cash stay that item's decision (code or a validated model category; no
keyword heuristics). May be planned separately with that item.

### F4i: PDF (phase 2, later)
Section 9. First a spike on the Pixel 8: `PdfRenderer` text and password on
a synthetic PDF; then the grid rebuild, OCR fallback, model suggestions for
the mapping, and mandatory checks.

Order: F4a → F4b → F4c → F4d → F4e → F4f (first usable import) → F4g → F4h
→ F4i. F4a and F4c are independent and can be reviewed in either order.

## 12. Owner questions (with recommendations)

1. **Rows older than Track-from.** A statement often starts before the
   Track-from date, and the ledger does not count payments before it.
   *Recommended*: import every row; the result says "40 payments before 1
   Nov are saved but not counted" with one button "Count from 1 Sep", which
   moves Track-from through the existing setting (that also imports and
   reads SMS for the extra range, which then match the statement). Never
   moved silently.
2. **Where import lives.** *Recommended*: Settings → Statements (import,
   past imports, Undo) now; a "Close the month" entry on Review later.
3. **Statements that cannot be checked** (no balance column and no printed
   totals, e.g. some card CSVs). *Recommended*: matched rows attach;
   unmatched rows wait in Review with "Add all as payments", rather than
   being added unseen.
4. **Notifications for payments a statement adds.** *Recommended*: none
   (no unusual-charge alert, ask-once, quick label or auto-settle); they
   appear quietly and count in every figure.
5. **PDF later, Android 15+ only.** *Recommended*: yes; on older Android a
   password-protected PDF is not offered (download CSV/XLS instead). Your
   card statements are PDF only, so say if F4i should move up.

## 13. Global constraints

- Pure packages stay pure: `packages/statements` and the reconciliation
  changes import no Flutter; insights stays clock- and IO-free.
- Foundations used, not bypassed (ADR-005): figures (balances, coverage)
  from insights; notifications only through NudgeCenter (none planned);
  screens opened through routes; the job in the existing runner; settings
  through Prefs; the model only through the model lane.
- Nothing from a statement is logged: no cell, narration, account digits,
  file name or password; errors log the error class and counts only.
- Money is `int` paise; no `double` past the cell reader's exactness check.
- Migrations additive and idempotent, tested on a v10 file with data and
  with two engines.
- No code or test quotes a real statement; fixtures are generated.

## 14. Review focus

- Can any arrival order or re-import count a payment twice? (property tests,
  overlap check, same-source rule, D6e).
- Does a statement row ever change an SMS-backed payment's amount,
  direction, time or name? (D5; it must not.)
- Does the password or file content reach disk, a log, KV, WorkManager or a
  backup?
- Is every long step in the job and every parse off the UI isolate?
- Undo: does it remove exactly what the import added, and keep splits,
  receipts and categories by the existing void rules?

## Owner answers (2026-12-07)
1. Rows before Track-from: import all; the results screen offers "Count from <date>" (never moved silently).
2. Import lives in Settings → Statements (coordinator's call, the recommended default).
3. Statements that can't be checked: match only; unmatched rows wait in Review with "Add all as payments".
4. Statement-only payments: no notifications.
5. PDF after CSV/XLS (F4i last), after a PdfRenderer spike on the Pixel 8.
