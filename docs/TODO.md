# To do

Ordered. Move items to **Done** with the commit hash when finished. The rules
in [`docs/architecture/decisions.md`](architecture/decisions.md) apply to all of
them; in particular, long work goes in a background job ([ADR-002](architecture/adr-002-background-work.md)).

## Next

1. **Payee quality**: HDFC writes some UPI IDs with a space instead of '@'
   ("me10000001 mairtel"); show them as one VPA. PayZapp wallet debits name
   the wallet as the payee.
2. **Upcoming charges**: E-Mandate "will be deducted" reminders are held back
   as not completed; keep them as upcoming items for the Overview instead of
   only ignoring them.
3. **Transfers between own accounts** (card → PayZapp wallet → merchant) must
   not count twice once the ledger exists.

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
- Activity opens fast: envelope encryption, 15.1 s -> 0.37 s for 690 rows (`1604fd2`)
- Verify each format on a second message, preview, "Apply all verified", undo per rule,
  re-parse stored messages on app start; card wording and "will be deducted" handled
  in code (`1e82e4a`)
- Fix a reading (pick fields from the message, live preview, pre-filled from the AI),
  ignore formats (single or bulk "not payments" checklist), links no longer split
  formats (versioned signatures; legacy rules re-keyed; saved readings kept) (this commit)
