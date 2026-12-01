# Fixtures

- `raw/` — **git-ignored.** Drop unredacted HDFC SMS (one per `.txt`), Gmail `.eml` exports and statements here. Never commit.
- `sms/`, `email/` — redacted copies that are safe to commit. Each fixture gets a sibling `.expected.json` with the observation the parser must produce.

## Redaction rules
Replace, keeping length and format so parsers still see realistic shapes:
- Account / card numbers: keep the last 4 if the original already masks the rest (`XX1234` → `XX9876`).
- UPI reference / RRN: replace digits with different digits of the same length.
- VPAs of people: `name@okhdfcbank` → `person1@okhdfcbank`. Keep merchant VPAs.
- Names, phone numbers, email addresses, addresses: replace with placeholders.
- Amounts and dates may stay as they are or be changed consistently.

## Wanted for P0
SMS (~30–50): savings UPI debit/credit, Acme debit card POS + online, ACME RuPay UPI, ACME Visa, card bill payment, refund, failed/reversed UPI, ATM, AutoPay/mandate pre-debit, one OTP (must be rejected).
Email (~10 each): HDFC alerts, Zomato, Swiggy, Uber, Rapido, Amazon (Gmail: ⋮ → Download message).
Statements: one each for savings (NetBanking XLS/CSV) and both ACME cards (PDF).
