# Multi-institution capture and ledger Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Capture money SMS from any institution, give every reading a kind/time/institution, and post readings into a ledger that counts each payment once and attaches new evidence to existing transactions.

**Architecture:** India specifics move into a region pack and bank specifics into an institution registry (data) inside `packages/ingestion`. `SmsObservation` becomes a source-neutral `Observation` with a `kind`. A new pure-Dart `packages/reconciliation` decides what each observation does to the ledger; a new `packages/storage` (Drift, SQLCipher on device) persists it. The app's existing background jobs record observations into the ledger.

**Tech Stack:** Dart 3.14 workspace, Flutter 3.50 (`$HOME/development/flutter/bin`), Kotlin (Android capture flavor), Drift + SQLite/SQLCipher.

**Spec:** `docs/superpowers/specs/2026-12-02-multi-institution-design.md` (binding). Also `CLAUDE.md`, `spec.md`, `docs/architecture/decisions.md`.

## Global Constraints

- Money is `int` paise; `packages/domain` must not import Flutter. `packages/ingestion`, `packages/reconciliation`, `packages/storage` are pure Dart (no Flutter imports).
- Never log or commit SMS/email content. Test messages are synthetic and marked so in a file comment. `fixtures/raw/` stays git-ignored.
- Never post an unvalidated model reading; nothing that is not a completed transaction is posted (only `parsed` + `transaction` posts).
- Long work runs in a background job (ADR-002), never in a screen.
- Signatures of existing messages must not change; `signatureVersion` stays 4.
- Before each commit: `dart test` in every package under `packages/`, and `flutter analyze && flutter test` in `apps/mobile` (with `export PATH=$HOME/development/flutter/bin:$PATH`). Tasks touching Kotlin also run `flutter build apk --flavor capture --debug` in `apps/mobile`.
- New packages are added to the root `pubspec.yaml` `workspace:` list and use `resolution: workspace`.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Work on branch `multi-institution`; never push.
- Update `docs/TODO.md` (Done with commit hash) and `docs/architecture/decisions.md` when a task makes a decision.

## Review Focus

1. A live SMS read first by the generic parser, then by the model with the same amount and direction → one transaction, same id, now `verified`. (Task 6 test `reread keeps the transaction id`.)
2. A bank re-sends the same payment SMS later (same reference, same amount) → one transaction. (Task 6 test `same reference attaches`.)
3. Two real payments of the same amount to the same payee minutes apart, no references → two transactions. (Task 6 test `two same-amount sms are two payments`.)
4. Existing HDFC-style messages keep their exact signatures after the refactor. (Task 2 golden test.)
5. A stored observation JSON from before this branch (no `kind`; reason `not a completed transaction`) loads as `kind: upcoming` and never posts. (Task 3 test `legacy json`, Task 6 test `upcoming never posts`.)

---

### Task 0: Commit the validator baseline

**Files:**
- Modify (already modified in the working tree; keep as is): `packages/ingestion/lib/src/proposal.dart`
- Test: `packages/ingestion/test/template_and_proposal_test.dart`

- [ ] **Step 1: Add tests** in group `validateProposal`:
  - `future wording without a backed direction holds as not completed`: body `'E-Mandate! Rs.5000.00 will be deducted on 07/03/26 For Acme Invest SIP'`, proposal `amount: '5000.00', direction: 'debit', kind: 'transaction'` → status `needsReview`, reason starts with `not a completed transaction`.
  - `upcoming overrule still posts a plainly completed mandate`: body `'UPI Mandate: Sent Rs.199.00 from HDFC Bank A/c 1111 To Acme Music 05/03/26 Ref 498765432109'`, proposal kind `upcoming`, direction `debit`, amount `199.00` → status `parsed`.
- [ ] **Step 2:** `dart test` in `packages/ingestion` → PASS.
- [ ] **Step 3: Commit** `Validator: check "not completed" before direction`.

### Task 1: Spec, ADR-004, decisions, TODO

**Files:**
- Modify: `spec.md` (§1 table, §3 capture, §6 packages line, §9 framing)
- Create: `docs/architecture/adr-004-multi-institution-ledger.md`
- Modify: `docs/architecture/decisions.md`, `docs/TODO.md`, `CLAUDE.md` (one line: product is for any bank; HDFC is the first corpus)

- [ ] **Step 1:** `spec.md`: state the product is for any bank/card/wallet, India first; §9 becomes "first corpus (owner's accounts)" — keep its content, change the framing sentence "All accounts are HDFC Bank, so P1 needs one bank's formats". Add capture rule B to §3. §6 packages: `domain`, `ingestion` (region pack, institution registry, parsers), `reconciliation`, `storage`, `app`. Bump header to v0.4 · 2026-12-02.
- [ ] **Step 2:** ADR-004 (same style as ADR-003): context, decision (rule B; registry as data with only HDFC carrying vocabulary/phrases; region pack; journal → observation → ledger; matching rules and windows, stable ids on re-read, what posts, review storage — copy from design §3–§8), consequences, open item "SQLCipher packaging: decided in Task 7".
- [ ] **Step 3:** `decisions.md`: rows under Product, Capture, Parsing, App architecture pointing to ADR-004, dated 2026-12-02. `TODO.md`: add this plan's tasks under Next above the existing items.
- [ ] **Step 4: Commit** `Docs: any bank, India first; ADR-004 multi-institution ledger`.

### Task 2: Region pack and institution registry

**Files:**
- Create: `packages/ingestion/lib/src/region.dart`, `packages/ingestion/lib/src/institutions.dart`
- Modify: `template.dart`, `direction_words.dart`, `generic_sms_parser.dart`, `proposal.dart`, `field_candidates.dart`, `lib/money_ingestion.dart` (exports)
- Test: `packages/ingestion/test/region_and_institutions_test.dart`

**Interfaces — Produces:**
- `final class Region { final String currency; final String amountPrefix; final String amountNumber; final Set<String> vocabulary; final List<String> debitPhrases; final List<String> creditPhrases; final List<String> notPostedPhrases; final RegExp referenceShape; final RegExp ifscShape; }` and `const`/`final Region india`.
- `enum InstitutionType { bank, card, wallet, merchant }`; `final class Institution { final String id; final String name; final InstitutionType type; final List<String> smsSenders; final Set<String> vocabulary; final List<String> debitPhrases; final List<String> creditPhrases; }`; `final List<Institution> institutions`.
- `String senderKey(String address)`: DLT core id — split on `-`, drop a 2-letter leading operator part and a 1-letter trailing suffix, upper-case (`'VM-HDFCBK-S'` → `'HDFCBK'`, `'AX-ICICIB'` → `'ICICIB'`, `'+919812345678'` → `'+919812345678'`).
- `Institution? institutionForSender(String address)` (by `senderKey` ∈ `smsSenders`).
- Existing names `amountPrefix`, `amountNumber`, `smsVocabulary`, `debitEvidence`, `creditEvidence`, `notPostedEvidence`, `isVocabWord` keep working (now built from `india` ∪ institutions) so later tasks and the app compile unchanged.

- [ ] **Step 1: Golden test first.** Before changing code, compute `templateSignature` for every message body in `packages/ingestion/test/*.dart` and `apps/mobile/assets/llm_selftest.jsonl` and write them into the test as a literal map; plus `isVocabWord` for `hdfc`, `hdfcbank`, `paytm`, `amazon`, `icici` (true, true, false, false, false) and the three direction regexes' `hasMatch` on each body. Run → PASS on current code.
- [ ] **Step 2: Tests for the new API**: `senderKey` cases above; `institutionForSender('JD-HDFCBN-T')?.id == 'hdfc'`; `institutionForSender('AX-ICICIB-S')?.id == 'icici'`; unknown → null; every non-HDFC institution has empty `vocabulary`, `debitPhrases`, `creditPhrases`.
- [ ] **Step 3: Implement.** Move India literals to `india`; move `hdfc`, `hdfcbank` and the HDFC card phrasings ("transaction of … was made using your", "used on … card") to the HDFC entry; starter entries (sender ids only): HDFC (`HDFCBK`, `HDFCBN`), ICICI (`ICICIB`, `ICICIT`), SBI (`SBIINB`, `SBIPSG`), SBI Card (`SBICRD`), Axis (`AXISBK`), Kotak (`KOTAKB`), Paytm Payments Bank (`PAYTMB`), plus any others you are confident of. `Money.parse(x, 'INR')` call sites in ingestion use `india.currency`.
- [ ] **Step 4:** All ingestion tests and the golden test PASS; app `flutter analyze && flutter test` PASS.
- [ ] **Step 5: Commit** `Ingestion: region pack and institution registry (data, not literals)`.

### Task 3: Source-neutral message and observation with kind

**Files:**
- Create: `packages/ingestion/lib/src/source_message.dart`
- Modify: `observation.dart`, `proposal.dart`, `generic_sms_parser.dart`, `template_rule.dart`, `sms_pipeline.dart`, `ai_reading.dart`, `field_candidates.dart`, all ingestion tests; app: `capture_api.dart`, `process_queue.dart`, `ai_read.dart`, `formats.dart`, `features/activity/*.dart`, app tests; Kotlin `CaptureQueue.kt` (`pending()` and `events()` also return `sentAt` from the decrypted payload).
- Test: `packages/ingestion/test/observation_test.dart`

**Interfaces — Produces:**
- `enum MessageSource { sms, email, statement, notification }`; `final class SourceMessage { final String id; final MessageSource source; final String sender; final String senderKey; final String? institutionId; final DateTime sentAt; final DateTime receivedAt; final String? subject; final String body; }` with `factory SourceMessage.sms({required int eventId, required String sender, required DateTime sentAt, required DateTime receivedAt, required String body})` → id `'sms:<eventId>'`, `senderKey`/`institutionId` from Task 2.
- `enum ObservationKind { transaction, upcoming, failed, reversal, balance, other }`.
- `Observation` (renamed from `SmsObservation`, same fields) plus `final ObservationKind kind` (default `transaction`), `final DateTime? occurredAt`, `final String? institutionId`, `final MessageSource? source`, and `Observation withMessage(SourceMessage m)` (copies `occurredAt = m.sentAt`, `institutionId`, `source`). `Field` renamed from `SmsField`. JSON round-trips the new fields; `fromJson` without `kind`: reason starting `not a completed transaction` → `upcoming`, status `ignored` → `other`, else `transaction`.
- Kind from the validator: model kind `failed`/`reversal` → that kind; text not-posted wording or model `upcoming` (after the 2026-12-02 overrule) → `upcoming` unless the text says failed/declined (→ `failed`) or reversed/reversal (→ `reversal`); `balance`/`other` → `kind` same, `status: ignored`. Non-transaction kinds with a verified amount get `status: parsed` (they leave review); without one, `needsReview`. Generic parser: same mapping from text. Rule `ignore` → `kind: other`.
- App `StoredEvent`/`PendingEvent` gain `final DateTime sentAt` and `SourceMessage get message`.

- [ ] **Step 1: Tests**: `legacy json` (the Review Focus 5 case, plus a legacy parsed debit → `transaction`); round trip with all new fields; validator: "will be deducted" mandate → `kind: upcoming, status: parsed, amountMinor: 500000`; model kind `failed` + "failed" text → `kind: failed, status: parsed`; promo with model kind `other` → `ignored`; `withMessage` copies sentAt/institution/source.
- [ ] **Step 2:** Rename and implement; update every call site (`dart fix`/analyzer clean). Notification and Activity code treat non-`transaction` kinds as not money moved (title "Upcoming payment"/"Failed payment" rather than "spent").
- [ ] **Step 3:** All package tests, `flutter analyze && flutter test`, and `flutter build apk --flavor capture --debug` PASS.
- [ ] **Step 4: Commit** `Observation: source-neutral, with kind, time and institution`.

### Task 4: Prompt with sender, self-test, read order

**Files:**
- Modify: `packages/ingestion/lib/src/llm_prompt.dart`, `packages/ingestion/tool/sms_extract_prompt.md` (must stay identical; existing test checks), `apps/mobile/assets/llm_selftest.jsonl`, `apps/mobile/lib/capture/ai_read.dart`, `apps/mobile/lib/capture/formats.dart`, `apps/mobile/test/formats_test.dart`
- Test: `packages/ingestion/test/prompt_test.dart`, app tests

**Interfaces — Produces:** `String modelInput(SourceMessage m)` in `llm_prompt.dart` → `'Sender: ${m.sender}\nSMS: ${m.body}'`; every `llmPropose` call site uses it (self-test cases carry a `sender`). `toRead` orders known-institution messages first (newest first), then unlabelled (newest first).

- [ ] **Step 1: Tests:** `modelInput` format; prompt mentions no bank by name outside examples; examples come from at least three different institutions (HDFC one of them), all synthetic; `toRead` order test; every self-test case has `sender`, and at least 4 of them are non-HDFC (e.g. ICICI UPI debit, SBI card spend, Axis NEFT credit, Paytm wallet debit, plus one promo with an amount from an unknown sender expecting `other`).
- [ ] **Step 2:** Generalise the system prompt ("one message from an Indian bank, card, wallet or merchant"; input has a `Sender:` line it may use to recognise the institution; nothing else changes in field rules). Update examples and self-test.
- [ ] **Step 3:** Tests PASS (`dart test`, `flutter analyze && flutter test`).
- [ ] **Step 4: Commit** `Prompt: any institution, sender in the input; self-test beyond HDFC` (single commit: the prompt hash changes once).

### Task 5: Capture rule B in Kotlin

**Files:**
- Modify: `apps/mobile/android/app/src/capture/kotlin/app/money/money_app/capture/SmsFilter.kt`, the app module Gradle file in `apps/mobile/android/app/` (JVM unit-test dependency, e.g. `testImplementation("junit:junit:4.13.2")`)
- Create: `apps/mobile/android/app/src/testCapture/kotlin/app/money/money_app/capture/SmsFilterTest.kt` (or the source set the flavor build uses for unit tests)

**Interfaces — Produces:** `SmsFilter.isBusinessSender(address: String): Boolean` (DLT form `^[A-Z]{2}-[A-Z0-9]{6}(-[A-Z])?$` case-insensitive, or alphanumeric containing a letter and no `+`/only-digits); `senderCore` generic (same rule as Dart `senderKey`); `isCandidate` = business sender ∧ amount hint ∧ not OTP ∧ length ≤ 2000.

- [ ] **Step 1: Tests:** `VM-HDFCBK-S`, `AX-ICICIB`, `JD-SBICRD-T`, `PAYTMB` → business; `+919812345678`, `9812345678` → not; `senderCore("VM-HDFCBK-S") == "HDFCBK"` and `senderCore("AX-ICICIB") == "ICICIB"` (identity unchanged for existing HDFC rows); OTP body rejected; promo with `Rs 100` from business sender accepted; body without an amount rejected.
- [ ] **Step 2:** Implement; history import already uses `isCandidate`.
- [ ] **Step 3:** `./gradlew :app:testCaptureDebugUnitTest` (from `apps/mobile/android`) PASS; `flutter build apk --flavor capture --debug` PASS; Dart checks PASS.
- [ ] **Step 4: Commit** `Capture: any business sender with an amount (rule B)`.

### Task 6: Reconciliation package

**Files:**
- Create: `packages/reconciliation/` (`pubspec.yaml` depending on `money_domain`, `money_ingestion`; `lib/money_reconciliation.dart`; `lib/src/ledger.dart`, `lib/src/decide.dart`), root `pubspec.yaml` workspace entry
- Test: `packages/reconciliation/test/decide_test.dart`, `packages/reconciliation/test/replay_property_test.dart`

**Interfaces — Produces:**
- `enum AccountType { bank, card, wallet, unknown }`; `final class Account { String id; String? institutionId; String? mask; AccountType type; }`.
- `enum TxnState { posted, void_ }` (name the void value as you like); `final class LedgerTxn { String id; int amountMinor; String currency; Direction direction; DateTime occurredAt; String? accountId; String? counterparty; String? reference; TxnState state; bool verified; }`.
- `enum EvidenceBy { auto, user }`; `final class Evidence { String messageId; MessageSource source; String txnId; String reader; EvidenceBy createdBy; DateTime? removedAt; }`.
- `final class UpcomingItem { String messageId; int amountMinor; DateTime? occurredAt; String? counterparty; String? institutionId; }`.
- `abstract interface class LedgerView { Evidence? liveEvidenceFor(String messageId); LedgerTxn? txn(String id); Iterable<LedgerTxn> postedByReference(String reference); Iterable<LedgerTxn> postedNear({required int amountMinor, required Direction direction, required DateTime from, required DateTime to}); Iterable<Evidence> liveEvidenceOf(String txnId); Account? account(String id); }`.
- `sealed class Decision` with `Skip`, `NewTxn`, `Attach(String txnId)`, `KeepAndRefresh(String txnId)`, `Detach(String txnId)` followed by a re-decision, `Upcoming`, `Review(List<String> candidateTxnIds, String reason)`.
- `Decision decide(String messageId, Observation o, LedgerView view, {required String reader})`.
- `bool isTrustedReader(String parser)` → true for `rule:*` and `ai:*`, false for the generic parser.
- Constants `smsEmailWindow = Duration(minutes: 30)`, `statementWindow = Duration(days: 3)`; same-kind evidence never merges without a reference match.
- An in-memory `MemoryLedger implements LedgerView` with `Decision record(String messageId, Observation o, {required String reader})` (decide + apply) and getters `posted`, `upcoming`, `reviews` — used by tests and as the reference behaviour for Task 7.

Rules: exactly design §6 with the builder-check rulings (stable ids on re-read: `KeepAndRefresh` when linked txn still matches amount + direction and the reading is `parsed` + `transaction`; otherwise `Detach` then decide again; empty txn → void; txn fields from the most trusted live evidence; `verified` = any live evidence from a trusted reader). Accounts created on first sight keyed by (institutionId, mask). Same-reference matches require compatible institution.

- [ ] **Step 1: Tests** (all synthetic): `upcoming never posts`; `failed and ignored never post`; `same reference attaches` (two SMS, same ref, same amount, an hour apart); `same reference different amount → review`; `two same-amount sms are two payments`; `sms and email within 30 min attach` (email observation built by hand, source `email`); `sms and email 2 h apart → new txn`; `two candidates → review`; `reread keeps the transaction id` (generic reading then `ai:` reading → one txn, same id, `verified` true); `reread with a different amount detaches and voids`; `replay is idempotent` (`Skip`); `different institutions with the same mask are different accounts`.
- [ ] **Step 2: Property test:** 200 random sequences of SMS-only observations (random amounts from a small set, random refs or none, random times); replay in a shuffled order gives the same number of posted txns and no message with two live evidences.
- [ ] **Step 3:** Implement; `dart test` PASS in all packages.
- [ ] **Step 4: Commit** `Reconciliation: decide and in-memory ledger (one payment, one transaction)`.

### Task 7: Storage package (Drift) and the device key

**Files:**
- Create: `packages/storage/` (Drift tables, generated code committed, `LedgerStore`), root workspace entry
- Modify: Kotlin `KeystoreCrypto.kt` / `CaptureMethodHandler.kt` (new method `ledgerKey` → 64-char hex, 32 random bytes generated once and stored wrapped like the data key), `apps/mobile/lib/capture/capture_api.dart` (`Future<String> ledgerKey()`), `apps/mobile/pubspec.yaml` (SQLCipher native libs), ADR-004 (record the SQLCipher packaging choice)
- Test: `packages/storage/test/ledger_store_test.dart`

**Interfaces — Consumes:** Task 6 `decide`, `LedgerView`, model types. **Produces:**
- `final class LedgerStore implements LedgerView` with `static LedgerStore open(QueryExecutor e)`; `Future<Decision> record(SourceMessage m, Observation o)` (stores the observation row keyed by `m.id` — no body — then decide + apply in one transaction; a `Review` is stored on the observation row with reason and candidate ids); `Future<LedgerSummary> summary()`; `Future<void> close()`.
- `final class LedgerSummary { int posted; int verified; int linkedMessages; int review; int upcoming; }`.
- App helper `Future<LedgerStore> openLedger(CaptureApi api)` (file in app documents dir, SQLCipher `PRAGMA key` from `api.ledgerKey()`, WAL, `busy_timeout` 5000).

- [ ] **Step 1: Tests** on `NativeDatabase.memory()`: run the Task 6 scenario list through `LedgerStore.record` and assert the same outcomes as `MemoryLedger`; `record` stores no body text (scan all text columns for a marker string from the body); re-opening the same file keeps data; `summary` counts.
- [ ] **Step 2:** Check current drift / sqlite3 / sqlcipher docs for how SQLCipher is packaged for Flutter Android today; pick, wire, and write the choice and reason in ADR-004.
- [ ] **Step 3:** Implement; `dart run build_runner build` for Drift code; all Dart tests, `flutter analyze && flutter test`, `flutter build apk --flavor capture --debug` PASS.
- [ ] **Step 4: Commit** `Storage: ledger in Drift, SQLCipher key from Keystore`.

### Task 8: Wire the ledger into the background jobs

**Files:**
- Modify: `apps/mobile/lib/capture/process_queue.dart`, `apps/mobile/lib/capture/ai_read.dart`, `apps/mobile/lib/capture/formats.dart` (apply job), `apps/mobile/lib/main.dart` (job kinds), `apps/mobile/lib/features/activity/activity_page.dart` (summary line), `docs/TODO.md`, `docs/architecture/decisions.md`
- Test: `apps/mobile/test/ledger_wiring_test.dart`

**Interfaces — Consumes:** Task 7 `LedgerStore`, `openLedger`, `summary`; Task 3 `SourceMessage`, `withMessage`; Task 4 `toRead` order.

- [ ] **Step 1: Tests** with a fake `CaptureApi` and an in-memory `LedgerStore`: processing a pending live SMS records one posted, unverified txn; the read job's model reading of the same message keeps the txn id and sets verified; the reconcile-all job over stored events is idempotent (second run changes nothing); an upcoming message produces an upcoming item and no txn.
- [ ] **Step 2:** `processPendingQueue`: after `api.complete`, `ledger.record(e.message, obs.withMessage(e.message))`. `runReadJob`: same after each reading. Apply job (runs on app start): after re-parsing, run "reconcile all" over `api.events()` (record each event's current observation; `Skip` makes it cheap and resumable). Activity page: one line from `summary()` ("N transactions · M messages linked · K to review · U upcoming · V unverified").
- [ ] **Step 3:** All checks PASS including `flutter build apk --flavor capture --debug`.
- [ ] **Step 4:** TODO: move this plan's items to Done with hashes; add "Next: own-account transfers and card bill payments on the ledger; review screen for ledger decisions; words/phrases for non-HDFC institutions from real messages". decisions.md updated.
- [ ] **Step 5: Commit** `App: background jobs record into the ledger; summary on Activity`.
