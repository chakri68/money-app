# To do

Ordered. Move items to **Done** with the commit hash when finished. The rules
in [`docs/architecture/decisions.md`](architecture/decisions.md) apply to all of
them; in particular, long work goes in a background job ([ADR-002](architecture/adr-002-background-work.md)).

## Next

1. **Make Activity open fast (now 15–20 s).**
   Cause: every queue row is decrypted with the Keystore key directly, which
   is ~1,400 slow Keystore calls per open. Fix: envelope encryption. Use one
   random data key, wrapped by the Keystore key, unwrapped once per process,
   with in-memory AES-GCM. Migrate existing rows (rules, events, ai_store) in
   a background job. Also: avoid re-grouping all events on every refresh.
2. **Preview before confirming a format.** Under "Correct — apply to N", show
   how the would-be rule reads 3–4 other messages in the format.
3. **Undo a rule.** List confirmed rules, delete one, and re-parse its
   messages with the generic parser (background job).
4. **Correct a field** when the AI read it wrong: pick the right text in the
   message for amount, payee, account and reference, then build the rule from
   that.
5. **Ignore a format** (OTP-like, mandate reminders, promos): store an ignore
   rule so it leaves the "formats to confirm" list and isn't posted.

## Later

- Measure SMS-to-notification latency in a release build (debug: ~26 s).
- Find out why the "worker ran" log line from `ProcessQueueWorker` never appears.
- Masked real HDFC SMS from the user for fixtures (`fixtures/sms/`, redacted).
- Model download flow (instead of import only).
- Email capture over IMAP (P1): HDFC alerts, then merchant receipts (Zomato,
  Swiggy, Rapido, Uber, Amazon) for itemised splits.
- Notification listener as a capture trigger (P2).
- Ledger database and the real Activity list (P1); the current Activity page is
  a spike screen.
- Open questions: see `spec.md` §10.

## Done

- SMS capture spike: receiver → encrypted queue → headless Dart → notification (`35077af` and earlier)
- Local model in the app; user-selectable LiteRT-LM models; self-test (`c388154`, `eefb49b`)
- Format grouping improved: 410 → 73 formats (`c388154`)
- AI work as resumable background jobs (`1b5dc1e`)
