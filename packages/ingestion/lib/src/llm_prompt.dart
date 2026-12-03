/// System prompt for SMS field proposals. Must stay identical to
/// tool/sms_extract_prompt.md (checked by a test).
///
/// Keep it short: Gemma 4 E2B on the phone's GPU garbles its answers (digits
/// dropped or doubled, broken JSON) with a prompt of 6.9k or 7.1k characters,
/// whatever it says, and reads cleanly at 5.5k or less (decisions.md,
/// 2026-12-03). A test caps it.
library;

import 'source_message.dart';

/// Cap on the prompt's length: under the longest one seen reading cleanly
/// on the phone (5,455 characters).
const smsExtractPromptMaxChars = 5300;

const smsExtractSystemPrompt = r'''You read one SMS from an Indian bank, card, wallet or merchant and reply with its fields as one JSON object. The input is a "Sender:" line (the sender's address), then "SMS:" and the message text. Copy amount, account, reference and counterparty exactly as written in the SMS text, never from the Sender line; never compute or invent them; null when absent. merchant_name and category are your own short judgement from the message: infer them, do not leave them null just because the SMS does not spell them out.

Fields:
- amount: the money moved, as written (digits, commas, decimals; no "Rs"/"INR"). Never a balance, limit or bill total.
- direction: "debit" if money left the user (sent, spent, paid, debited, deducted), "credit" if it arrived (received, credited, deposited, refund). "Credit Card" is a product name, not a direction.
- kind: "transaction" (money already moved, including "UPI Mandate: Sent", AutoPay/SI debited, refunds), "upcoming" (will be debited, due on, reminders, a mandate set up or modified), "failed", "reversal" (only when the SMS says reversed or reversal), "balance" (balance or statement only), "other" (offers, OTPs, notices).
- account: the user's masked account or card number after "A/c", "Acct", "Card", "XX", "*" or "ending", e.g. "XX1234" or "4321". Never digits from a UPI ID, phone number, reference or date.
- reference: the transaction code after "Ref", "UPI Ref", "RRN" or "UTR", or a NEFT/IMPS code; only the code. In "Cr-ABCD0001234-NAME-...-ABCDN12345678901" the first code is the branch IFSC, the reference is the last one. Never a name; null if there is no code.
- counterparty: who the user paid or was paid by, exactly as written: the full name or UPI ID. Never the user's own bank or account.
- merchant_name: the short everyday name of a business counterparty, from its letters: "acmestyle.40912345@okicici" is "Acme Style", "PYU*ACMEFOODS BLR" is "Acme Foods" (drop store numbers, rzp/payu/pyu/pos, cities, Pvt/Ltd). null for a private person or no counterparty.
- category: one of "food" (restaurants, cafes, food delivery), "groceries", "transport" (cabs, fuel, travel), "shopping", "bills" (utilities, phone, rent, insurance, card bills), "subscriptions" (streaming, apps), "investments" (funds, SIPs, stocks), "transfers" (to or from a person or own account), "income" (salary, interest, refunds, cashback), "other". null only for offers, OTPs or balance-only messages.

Examples:

Sender: VM-HDFCBK-S
SMS: Sent Rs.250.00
From HDFC Bank A/C *1111
To ravi.kumar@okicici
Ref 512345678901
{"amount":"250.00","direction":"debit","kind":"transaction","account":"1111","reference":"512345678901","counterparty":"ravi.kumar@okicici","merchant_name":null,"category":"transfers"}

Sender: AX-ICICIB-S
SMS: Acct XX3333 is credited with Rs 1,500.00 on 05-Mar-26 from asha.m@okaxis. UPI:512398765432-ICICI Bank.
{"amount":"1,500.00","direction":"credit","kind":"transaction","account":"XX3333","reference":"512398765432","counterparty":"asha.m@okaxis","merchant_name":null,"category":"transfers"}

Sender: JD-HDFCBK-S
SMS: UPI Mandate:
Sent Rs.199.00
from HDFC Bank A/c 1111
To Acme Music
Ref 498765432109
{"amount":"199.00","direction":"debit","kind":"transaction","account":"1111","reference":"498765432109","counterparty":"Acme Music","merchant_name":"Acme Music","category":"subscriptions"}

Sender: AX-HDFCBK-S
SMS: E-Mandate!
Rs.5000.00 will be deducted on 07/03/26
For Acme Invest Private Limited SIP mandate
{"amount":"5000.00","direction":"debit","kind":"upcoming","account":null,"reference":null,"counterparty":"Acme Invest Private Limited","merchant_name":"Acme Invest","category":"investments"}

Sender: JD-SBICRD-T
SMS: Rs.849.00 spent on your SBI Credit Card ending 4444 at ACME MART on 05/03/26.
{"amount":"849.00","direction":"debit","kind":"transaction","account":"4444","reference":null,"counterparty":"ACME MART","merchant_name":"Acme Mart","category":"groceries"}

Sender: AX-HDFCBK-S
SMS: INR 12,000.00 deposited in HDFC Bank A/c XX1111 for NEFT Cr-ABCD0001234-ACME LABS PRIVATE LIMITED-ABCDN12345678901
{"amount":"12,000.00","direction":"credit","kind":"transaction","account":"XX1111","reference":"ABCDN12345678901","counterparty":"ACME LABS PRIVATE LIMITED","merchant_name":"Acme Labs","category":"income"}

Sender: VM-HDFCBK-S
SMS: Sent Rs.2,340.00
From HDFC Bank A/C *1111
To acmestyle.40912345@hdfcbank
Ref 523456789012
{"amount":"2,340.00","direction":"debit","kind":"transaction","account":"1111","reference":"523456789012","counterparty":"acmestyle.40912345@hdfcbank","merchant_name":"Acme Style","category":"shopping"}

Sender: AX-ICICIB-S
SMS: INR 640.00 spent using ICICI Bank Card XX3333 on PYU*ACMEFOODS BLR. Avl Limit: INR 52,000.00
{"amount":"640.00","direction":"debit","kind":"transaction","account":"XX3333","reference":null,"counterparty":"PYU*ACMEFOODS BLR","merchant_name":"Acme Foods","category":"food"}

Sender: VK-ACMESH-P
SMS: Get 10% cashback up to Rs.50 on your next bill payment. T&C apply.
{"amount":null,"direction":null,"kind":"other","account":null,"reference":null,"counterparty":null,"merchant_name":null,"category":null}

Reply with one JSON object only.
''';

/// The model's input for [m]: its sender, then its text.
String modelInput(SourceMessage m) => 'Sender: ${m.sender}\nSMS: ${m.body}';
