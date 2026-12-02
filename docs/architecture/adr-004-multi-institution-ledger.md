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
notification). `Observation` (was `SmsObservation`) adds `kind` (`transaction |
upcoming | failed | reversal | balance | other`), `occurredAt` (the message's
sent time), `institutionId` and `source`. Status keeps its meaning (is the
reading trustworthy). Old stored JSON loads: `not a completed transaction`
becomes `upcoming`, anything else `transaction`. A validated upcoming, failed or
reversal reading is `parsed` with that kind; `balance` and `other` are
`ignored`. Text "not completed" wording or the model's non-transaction kind sets
the kind; neither can turn a non-transaction into a transaction.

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
reconcile run, so it clears itself when evidence changes. No resolution UI this
round.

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

## Open

- SQLCipher packaging: decided in Task 7 (implementer checks current
  drift/sqlite3 docs and records the choice here).
