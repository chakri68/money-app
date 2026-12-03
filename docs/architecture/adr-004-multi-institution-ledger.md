# ADR-004: Any bank, and a ledger that counts each payment once

Status: accepted, 2026-12-02. Design: `docs/superpowers/specs/2026-12-02-multi-institution-design.md`.

## Context

The product is for anyone, not one bank. The code was HDFC-only in practice:
the on-device filter kept only `HDFCB[KN]` senders, HDFC words and phrasings
were literals in Dart, and there was no ledger. Each message's reading was
written back onto its capture queue row, so a payment described by several
messages could not be counted once.

## Decision

**Capture rule B.** Keep any message from a business sender (DLT header
`XX-ABCDEF` with optional `-S/-T/-P/-G`, or any alphanumeric sender that is not
a phone number) whose body has an amount (`Rs`/`INR`/`₹` + digit). OTPs are
rejected first. Some promotions are stored (encrypted, never logged); the model
and review sort them out. History import uses the same filter.

**Institution registry.** Data, not code: a const list of `Institution { id,
name, type, smsSenders, vocabulary, debitPhrases, creditPhrases }` in
`packages/ingestion`, with `institutionForSender`. A wrong or missing entry
leaves a message unlabelled, never dropped. Only HDFC carries vocabulary and
phrases this round (it receives every HDFC literal removed from code); other
starter institutions carry id, name, type and sender ids only. A bank name such
as `paytm` becoming literal would re-group real HDFC messages and break
confirmed rules, and a new debit phrase could change a direction. Words for
other banks are added later from real messages, each with a signature-impact
check. Signatures of existing messages must not change (golden test;
`signatureVersion` stays 4).

**Region pack.** One `Region` value, `india`: currency `INR`, amount prefixes,
base vocabulary and direction/not-completed phrases, reference and IFSC shapes.
Code reads these instead of literals. India only; no multi-currency.

**Journal, observation, ledger.** Raw messages stay only in the Kotlin queue.
`SourceMessage` is the source-neutral message (sms, email, statement,
notification, manual: a payment the user entered by hand, `manual:<id>`). `Observation` (was `SmsObservation`) adds `kind` (`transaction |
upcoming | failed | reversal | balance | other`), `occurredAt` (the message's
sent time), `institutionId` and `source`. Status keeps its meaning (is the
reading trustworthy). Old stored JSON loads: `not a completed transaction`
becomes `upcoming`, anything else `transaction`. A validated upcoming, failed or
reversal reading is `parsed` with that kind; `balance` and `other` are
`ignored`. Text "not completed" wording or the model's non-transaction kind sets
the kind; neither can turn a non-transaction into a transaction. Two limits
(2026-12-03): the model's `failed`/`reversal` stands only when the text has
failed/declined or reversed/reversal wording, otherwise the reading stays a
`transaction` in review ("model says failed, text does not"); and a confirmed
rule's reading is never posted when the text says the message is not completed
(free words are wildcards, so one rule can cover "executed" and "registered"):
it goes to review with the text's kind, as the generic parser does.

**What posts.** Only `parsed` + `transaction`, including the generic parser's
provisional reading, so the app works with no model. A transaction is
`verified` when some live evidence is a confirmed rule or a validated model
reading; the summary shows unverified counts.

**Matching** (`packages/reconciliation`, pure Dart). `decide(observation, view)`
returns `skip` (already linked), `newTxn`, `attach(txnId)`, `upcoming` or
`review(candidates, reason)`.
- Reference first: same reference, amount, direction and compatible
  institution (equal, or one side unknown) attaches. Same reference with a
  different amount or direction goes to review.
- Otherwise candidates share amount, direction and a compatible account (same
  mask and institution, or one side unknown), fall within the source-pair
  window, and have **no evidence from the same source kind already**: two SMS
  with the same amount are two payments unless their references match.
- Windows are named constants: sms/email 30 min, any/statement 3 days.
- One candidate attaches, several go to review, none makes a new transaction.
- Accounts are created on first sight from (institution, mask).

**Manual evidence** (2026-12-03). A payment entered by hand is a reading of
source kind `manual` by reader `manual`, decided by `decide()` like any message
(decisions.md, "Payments entered by hand are ledger evidence" and the rows
after it). It matches within a **12 h** window (`manualWindow`; statements keep
3 days), never when it is cash. An SMS attaches to a hand entry only as the
single candidate **naming the same account**; otherwise it goes to review
(`reviewMaybeEnteredByHand`). A hand entry made after its message's payment is
posted always goes to review (`reviewLooksRecorded`): only the user merges it
(Same as). A hand entry is never read again, so when a message leaves its
transaction the hand entries left on it are decided again at once.

**Stable ids on re-read.** When a message's observation changes (model reading
replacing the parser's, a prompt change, rule confirm or undo), the message is
first checked against the transaction it is already linked to. Still `parsed`
+ `transaction` with the same amount and direction: keep the link and refresh
the fields. Otherwise its evidence is marked removed and the message is decided
again. A transaction with no live evidence becomes `void`, never deleted. Fields
come from the most trusted live evidence (confirmed rule or validated model
over the generic parser), earliest first.

**Review.** A `review` decision is stored on the observation row (decision,
reason, candidate ids), counted in the summary, and decided again on every
reconcile run, so it clears itself when evidence changes. The user can settle
it (see "User decisions" below).

**Storage** (`packages/storage`, pure Dart, Drift). Dart-side database, not more
tables in the Kotlin queue: background jobs already run headless Dart and
matching needs queries. Tables: observations, accounts, txns, evidence,
upcoming; no message bodies. On Android it is encrypted with SQLCipher, key = 32
random bytes wrapped by the Keystore (same envelope pattern as `KeystoreCrypto`),
handed to Dart over the existing channel. WAL and a busy timeout, since the UI
and the headless worker may both open it. One database transaction per "store
observation, decide, apply".

**Model reading order.** No cap and no pre-model filter (it could hide a real
payment). The read job reads messages from known institutions first, newest
first, then unlabelled senders. The prompt input gains the sender
(`Sender: <sender>\nSMS: <body>`) and the prompt is generalised; this lands in
one commit, because a prompt change re-reads every money message (~75 min on
the owner's phone). A "reconcile all" job in the `rules` lane backfills the
ledger from stored readings, resumable because `skip` is idempotent.

## Consequences

- Any bank's messages are captured; only HDFC is deeply understood until its
  real messages are added to the registry.
- One payment described by several messages is one transaction; two real
  payments of the same amount stay two.
- The model's later reading updates the same transaction, not a new one.
- The Kotlin filter and the Dart registry both know sender shapes; the registry
  only labels.
- Not built this round: email, statement import, own-account transfers and card
  bill payments as non-spend (TODO), ledger UI, user-editable registry.

## Ledger encryption (decided 2026-12-03)

`package:sqlite3` 3.x builds
its native library with a build hook; the workspace root `pubspec.yaml` sets
`hooks: user_defines: sqlite3: source: sqlite3mc`, so the app (and host tests)
bundle prebuilt SQLite3MultipleCiphers (`libsqlite3mc.so` per ABI in the APK)
instead of plain SQLite. Each connection runs `PRAGMA cipher = 'sqlcipher'`,
`PRAGMA legacy = 4`, then `PRAGMA key = "x'<64 hex>'"` (a raw key: it is
already 32 random bytes, so no PBKDF2 runs on every open), so the file is in
the SQLCipher 4 format; it refuses to open when `PRAGMA cipher` is unsupported
rather than fall back to an unencrypted file, and fails at open on a wrong key
(`prepareLedgerConnection` in `packages/storage`, used by `openLedger` in the
app). The key is required: production code has no plaintext path (tests set
up their own plaintext connections). The key is 32 random bytes, stored wrapped by the Keystore key like the
queue's data key (`KeystoreCrypto.ledgerKeyHex`), sent to Dart as 64 lowercase
hex over `ledgerKey` (capture flavor; `core` answers UNSUPPORTED until it has a
ledger). The ledger is the file `ledger.db` in the app documents directory;
Kotlin sends its path (`ledgerDirectory`, the directory path_provider would
name) so the headless engines need no plugin. Two engines opening a fresh file
at once can race (SQLITE_BUSY while setting up WAL, or "not a database" when
both picked a salt for the empty file): `LedgerStore.openReady` opens, checks
and retries a lost first open, and creating the schema is idempotent (`IF NOT
EXISTS`).
- Why: drift's encryption page recommends `NativeDatabase` with
  SQLite3MultipleCiphers for new apps, and `sqlcipher_flutter_libs` is
  end-of-life (0.7.0+eol does nothing; replaced by sqlite3 3.x hooks). The
  hook's `source: sqlcipher` option (SQLCipher community build) links OpenSSL
  on Android and may carry an older SQLite; sqlite3mc has neither drawback and
  still writes the standard SQLCipher 4 format, so the file can be read with
  SQLCipher tools if ever needed.
- Rejected: `encrypted_drift` / `sqflite_sqlcipher` (a second SQLite stack over
  a platform channel; drift recommends against it for new apps).
- Sources (2026-12-03): drift.simonbinder.eu/platforms/encryption,
  pub.dev/packages/sqlcipher_flutter_libs, pub.dev/packages/sqlite3 (3.9.2),
  github.com/simolus3/sqlite3.dart/blob/main/sqlite3/doc/hook.md.

## User decisions (decided 2026-12-03)

A person settles a review item as **It's a payment** (`ItsPayment`), **Same
as** a candidate (`SameAs(txnId)`) or **Not a payment** (`NotPayment`). The
decision is the user's:
- Stored per message in the ledger table `user_decisions` (schema version 2,
  a Drift step migration that creates it in place), apart from the
  observation row that every record rewrites. `LedgerStore.settle(id,
  decision)` writes it and re-decides the message's stored reading in one
  database transaction; `settle(id, null)` is undo.
- `decide()` reads it first (`LedgerView.userDecision`), so a re-read by the
  model, a rule or the parser, and every reconcile-all pass, keep it.
- Amounts still come only from readings, and only checked ones. It's a
  payment posts the reading's amount and direction, and only while it has
  both and `amountChecked` (the amount passed the text check: a validated
  model reading, the generic parser's single amount, a confirmed rule; a
  "model amount disagrees with text" reading never posts); Same as attaches only
  while the chosen transaction's other messages have the reading's amount
  and direction. Otherwise the message returns to review with a reason; a
  posted transaction is voided, never kept with a stale amount. Not a payment
  is never posted, reviewed or listed as upcoming.
- A link made under a decision is `EvidenceBy.user` and lives only while that
  decision stands: undo or a changed decision detaches it (voiding, never
  deleting, a transaction left without evidence) and decides again.

