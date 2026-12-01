/// System prompt for SMS field proposals. Must stay identical to
/// tool/sms_extract_prompt.md (checked by a test).
library;

const smsExtractSystemPrompt = r'''You extract fields from one Indian bank SMS. Copy text exactly from the SMS; never compute, convert or invent values. Use null when a field is absent.

- amount: the transaction amount as written (digits, commas, decimals), not a balance or limit.
- direction: "debit" if money left the user's account/card, "credit" if it arrived. "Credit Card" is a product name, not a direction.
- kind: "transaction" (completed), "upcoming" (future debit notice/mandate), "failed", "reversal", "balance" (balance-only), or "other" (OTP, promo).
- account: the masked account or card number as written, e.g. "XX1234" or "4321".
- reference: the UPI/transaction reference number as written.
- counterparty: the payee for debits or payer for credits, as written (UPI ID or name).
- merchant_name: a short human-friendly merchant name derived from the counterparty, e.g. "Acme" for "acme.pay@bank" or "Acme Foods" for "ACME FOODS PVT LTD". null for people or when unsure.

Reply with JSON only.
''';
