# Multi-institution capture, observations and ledger: design

2026-12-02 · status: proposed · branch `multi-institution`

## Intent

Money is a payment tracker for anyone, not for one bank. The local model
reads money messages (SMS now, email next) as they arrive; each real payment
is counted once even when several messages describe it, and a new message
attaches to a transaction already tracked instead of creating another.

Today the code is HDFC-only in practice (spec §9 framed it that way): the
on-device filter keeps only `HDFCB[KN]` senders, HDFC words and phrasings are
literals in Dart, the prompt is HDFC-flavoured, and there is no ledger or
matching at all: each message's reading is written back onto its capture
queue row. This round removes the bank assumptions and builds the layer that
stops double counting.

## Goals

1. Spec and decisions say what the product is: any bank, India first. HDFC
   is the first test corpus, not the scope.
2. Capture any business-sender SMS that mentions money (decision B below),
   from any bank, card, wallet or merchant.
3. Bank knowledge is data: an institution registry (sender ids, extra words,
   phrasings) instead of literals in code.
4. India specifics (currency, amount prefixes, reference shapes, IFSC) sit in
   one region pack, not scattered.
5. One source-neutral message type and a richer reading (observation): what
   kind of message it is, when, from which institution and source.
6. A ledger: transactions linked to the observations that evidence them, with
   matching that attaches a new observation to an existing transaction when
   exactly one strong candidate exists, and asks otherwise.

## Non-goals (this round)

- Email/IMAP capture, statement import, notification listener (they plug into
  the message type later).
- Own-account transfers and card bill payments as non-spend (TODO #5). The
  account model must make them possible next; the logic is not built now.
- UI on the ledger (Overview/Activity on real data). Only a small ledger
  summary on the existing spike Activity page so the result can be seen.
- User-editable institution registry, multi-currency, regions other than
  India.

## Anti-goals (failure even if it "works")

- A confirmed rule stops matching, or existing HDFC messages change format
  group (signature) because of the refactor.
- Any path posts a message that is not a completed transaction, or posts an
  unvalidated model reading (ADR-003 safety stays as is).
- One payment counted twice; or two real payments merged into one.
- Message content in logs or in git.
- Long work running in a screen (ADR-002).

## Constraints

- Money is `int` paise; `packages/domain` imports no Flutter.
- Pure-Dart packages run with `dart test`; the app with `flutter analyze &&
  flutter test` (apps/mobile). There is no phone connected to this machine:
  device behaviour is checked by `flutter build apk --flavor capture --debug`
  compiling, and by the owner on their phone.
- Raw message bodies stay only in the Kotlin queue (per-row AES-GCM,
  Keystore-wrapped data key). New stores hold readings, not bodies.
- Changing the prompt re-reads every money message in the background
  (~690 messages × ~6.5 s ≈ 75 min on the owner's phone). Prompt changes in
  this round land in one commit so that happens once.

## Approaches

**Which SMS to keep** (owner's choice: B)
- A. Known senders only (registry + "add sender"). Most private; misses any
  bank not listed.
- **B. Any business sender with money wording.** Indian bank/wallet SMS come
  from registered DLT headers (`AX-HDFCBK`, `JD-ICICIB-S`), never phone
  numbers. Keep those that contain an amount; OTPs still rejected. The model
  and review sort out promotions; the registry only labels the institution.
  Costs: some promo texts stored (encrypted, never logged).

**Where the ledger lives** (my call)
- **Dart-side Drift database encrypted with SQLCipher**, as spec §6 already
  planned; the matching logic in a pure-Dart package. Background jobs already
  run in headless Dart, so they can write the ledger directly. Key wrapped by
  Android Keystore, handed to Dart over the existing channel.
- Rejected: more tables in the Kotlin queue behind method-channel calls.
  Matching needs queries (amount, time window, reference); doing them through
  a channel either duplicates logic in Kotlin or loads everything into Dart.

**Region** (my call): India first, with India specifics in one pack. No
multi-currency.

## Design

### 1. Docs
- `spec.md`: §1 decisions and §9 rewritten: product is for any bank; HDFC is
  the owner's accounts and the first corpus. Capture rule B. §6 storage line
  updated to the package layout below.
- New `docs/architecture/adr-004-multi-institution-ledger.md`: decision B,
  institution registry, region pack, journal → observation → ledger split,
  matching rules (section 6 below).
- `decisions.md` and `TODO.md` updated per CLAUDE.md.

### 2. Region pack (`packages/ingestion`)
One `Region` value, `india`, holding: currency code `INR`; amount prefix
pattern (`Rs`, `Rs.`, `INR`, `₹`); base vocabulary (the structure and status
words now in `smsVocabulary`, minus bank names); base direction and
not-completed phrases (now in `direction_words.dart`, minus HDFC-specific
ones); reference shape and IFSC shape. Existing code reads these from the
pack instead of literals. `Money.parse(…, 'INR')` call sites use the region's
currency.

### 3. Institution registry (`packages/ingestion`)
Data, not code: a Dart const list (pure package, no asset loading) of
`Institution { id, name, type (bank | card | wallet | merchant), smsSenders
(DLT core ids, e.g. HDFCBK, HDFCBN), vocabulary, debitPhrases, creditPhrases }`.
- Seeded with HDFC (carrying every HDFC literal removed from code: `hdfc`,
  `hdfcbank`, the "transaction of … was made using your", "used on … card"
  phrasings) and a starter set of major Indian banks/cards/wallets with their
  DLT core ids. A wrong or missing entry only means the message is
  unlabelled, never that it is dropped (decision B).
- `institutionForSender(String sender) → Institution?` matches the sender's
  DLT core id.
- The vocabulary used for signatures = region base ∪ every institution's
  vocabulary, and likewise for direction phrases. *(My call, from the
  builder check:)* **only HDFC carries vocabulary and phrases this round**;
  every other starter institution carries id, name, type and sender ids only.
  A bank name such as `paytm` or `amazon` becoming literal would re-group the
  owner's real HDFC messages whose payee contains it (and break confirmed
  rules), and a new debit phrase could change direction on an existing
  message. Words and phrases for other banks get added later, from real
  messages of that bank, each with a signature-impact check.
  **Signatures of existing messages must not change**: golden test over the
  current test messages and self-test bodies; `signatureVersion` stays 4.

### 4. Message and observation types (`packages/ingestion`)
- `SourceMessage { id, source (sms | email | statement | notification),
  sender, senderKey (DLT core id or normalised address), institutionId?,
  sentAt, receivedAt, subject?, body }`.
- `SmsObservation` becomes `Observation` with new fields: `kind`
  (`transaction | upcoming | failed | reversal | balance | other`),
  `occurredAt` (the message's sentAt; dates in the text are not parsed this
  round), `institutionId`, `source`. `SmsField` becomes `Field`. Stored JSON
  from before still loads (missing kind → derived from status/reason:
  `not a completed transaction` → `upcoming`; others → `transaction`).
- Status keeps its meaning: is the reading trustworthy (`parsed |
  needsReview | ignored`). Kind says what the message is. A validated
  reading of an upcoming, failed or reversal message is `parsed` with that
  kind (it leaves review; TODO #4), and the ledger posts only
  `parsed` + `transaction`. The validator's existing rules decide kind: text
  "not completed" wording or the model's non-transaction kind sets it (the
  2026-12-02 "upcoming" overrule stays); neither can turn a non-transaction
  into a transaction. `balance` and `other` → `ignored`.
- The generic parser, rules and validator all produce the new type.

### 5. Prompt and capture filter
- Prompt input becomes `Sender: <sender>\nSMS: <body>`; system prompt
  generalised ("an Indian bank, card or wallet message"), examples drawn from
  several synthetic institutions, HDFC kept as one of them. Self-test cases
  (`assets/llm_selftest.jsonl`, `tool/sms_extract_prompt.md`) updated to the
  new input and to include non-HDFC cases. One commit.
- Kotlin `SmsFilter`: keep a message when the sender is a business header
  (DLT form `XX-ABCDEF` with optional `-S/-T/-P/-G` suffix, or any
  alphanumeric sender that is not a phone number) **and** the body has an
  amount (`Rs`/`INR`/`₹` + digit), and it is not an OTP. `senderCore` strips
  the operator prefix and suffix generically, so dedupe identity for existing
  HDFC rows is unchanged (`VM-HDFCBK-S` → `HDFCBK` as before). History import
  uses the same filter, so re-importing picks up other banks.

### 6. Reconciliation (`packages/reconciliation`, new, pure Dart)
Types: `Account { id, institutionId?, mask (last 4), type (bank | card |
wallet | unknown) }`, `LedgerTxn { id, amountMinor, currency, direction,
occurredAt, accountId?, counterparty?, reference?, state (posted | void) }`,
`Evidence { observationId, messageId, source, txnId, createdBy (auto |
user), removedAt? }`, `UpcomingItem`.

`decide(Observation o, LedgerView view) → Decision`, one of:
`skip` (already linked: replay is idempotent), `newTxn`, `attach(txnId)`,
`upcoming`, `review(candidates, reason)`.
- Only `parsed` + `transaction` can create or attach; `upcoming` →
  `UpcomingItem`; other kinds → skip.
- Reference first: same reference, same amount, same direction, and
  compatible institution (equal, or one side unknown) → attach. Same
  reference with different amount or direction → review.
- Otherwise candidates: same amount, same direction, compatible account
  (same mask and institution, or one side unknown), within the source-pair
  time window, and **no evidence from the same source kind already** (two
  SMS with the same amount are two payments unless their references match).
  Windows are named constants: sms↔email 30 min, any↔statement 3 days.
  Exactly one candidate → attach; more than one → review; none → newTxn.
- Re-reading *(my call: transaction ids stay stable)*: when a message's
  observation changes (the model's reading replacing the parser's seconds
  later, a prompt change re-reading everything, rule confirm/undo), the
  message is first checked against the txn it is already linked to. Still
  a `parsed` + `transaction` with the same amount and direction → keep the
  link and refresh the txn's fields. Otherwise its evidence is marked
  removed and the message is decided again; a txn whose evidence is all
  removed becomes `void`, never deleted. Txn fields come from its most
  trusted live evidence (confirmed rule or validated model reading over
  the generic parser), earliest first.
- What posts *(my call)*: any `parsed` + `transaction` reading, including
  the generic parser's provisional one, so the app works with no model
  (spec §8). The txn carries `verified` = some live evidence is a confirmed
  rule or validated model reading; the summary shows unverified counts.
  With stable ids, the model's later reading updates the same txn.
- Review *(my call)*: a `review` decision is stored on the observation row
  (decision + reason + candidate ids), counted in the summary, and decided
  again on every reconcile run (so it clears itself when evidence changes).
  No resolution UI this round. The order-independence property test is over
  one source kind (SMS), where review cannot depend on arrival order.
- Accounts: created on first sight from (institutionId, mask).
- Property tests: replaying the same observations in any order gives the same
  number of posted txns; no observation is linked twice.

### 7. Storage (`packages/storage`, new, pure Dart with Drift)
- Tables: observations (messageId, reader, json, kind, status, occurredAt,
  amount, reference), accounts, txns, evidence, upcoming. No message bodies.
- Implements `LedgerView` for the matcher; one transaction per
  "store observation + decide + apply".
- Tests on the host with an in-memory database.
- On Android: SQLCipher, key = 32 random bytes wrapped by the Keystore key
  (same envelope pattern as `KeystoreCrypto`), returned to Dart by a new
  channel method. Several engines (UI, headless worker) may open the file:
  WAL + busy timeout. If SQLCipher packaging needs research, the implementer
  checks current drift/sqlite3 docs and records the choice in the ADR.

### 8. Wiring (`apps/mobile`)
- Model reading order *(my call)*: with capture rule B, promos with amounts
  arrive too. No cap and no pre-model filter (a filter could hide a real
  payment); instead the read job reads messages from known institutions
  first, newest first, then unlabelled senders. Formats marked "not a
  payment" stay skipped as today.
- `processPendingQueue` and `runReadJob` also write each observation to the
  ledger and reconcile it, after the queue row is updated.
- A `rules`-lane background job "reconcile all" backfills the ledger from all
  stored events' current observations; runs from the existing app-start
  apply job. Resumable (idempotent `skip`).
- Spike Activity page shows a one-line ledger summary (transactions, linked
  messages, waiting for review).

## Baseline

The uncommitted `proposal.dart` change (2026-12-02: "not completed" checked
before direction; no direction + future wording holds) is the baseline. It is
committed first, on its own, with a test.

## Left to the builder

File layout inside the new packages, Drift table details, the exact starter
institution list, test fixtures (synthetic only, never real messages), how
the old `SmsObservation` name is migrated (rename in one step is fine).
