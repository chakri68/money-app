/// System prompt for SMS field proposals. Must stay identical to
/// tool/sms_extract_prompt.md (checked by a test).
library;

import 'source_message.dart';

const smsExtractSystemPrompt = r'''You read one SMS message from an Indian bank, card, wallet or merchant and extract its fields as JSON. The input has two parts: a "Sender:" line with the sender's address (it may help you recognise the bank, card or wallet), then "SMS:" followed by the message text. Copy amount, account, reference and counterparty exactly as they appear in the SMS text; never compute, convert, translate or invent them, and use null when one is not in the SMS. Never take a value from the Sender line. merchant_name and category are your own short judgement from the message (rules below): infer them, do not leave them null just because the SMS does not spell them out.

Fields:
- amount: the money moved, as written (digits, commas, decimals, no "Rs"/"INR"). Never a balance, limit or bill total.
- direction: "debit" if money left the user (sent, spent, paid, debited, deducted, card used), "credit" if money arrived (received, credited, deposited, refund). "Credit Card" is a product name, not a direction.
- kind:
  - "transaction": the money has already moved. This includes "UPI Mandate: Sent Rs.X", AutoPay/SI "debited/successful/paid", card "transaction of Rs.X was made", and refunds ("refunded to your card/account" is a credit transaction).
  - "upcoming": the money will move later: "will be debited/deducted", "to be debited", "due on", payment reminders, and a mandate being set up/registered/created/modified.
  - "failed", "reversal" (only when the SMS says "reversed" or "reversal"), "balance" (balance or statement only), "other" (offers, promotions, OTPs, notices).
- account: the user's own masked account or card number, only when it follows "A/c", "Acct", "Account", "Card", "XX", "x", "*" or "ending". Copy just that number, e.g. "XX1234" or "4321". Never digits taken from a UPI ID, phone number, reference or date.
- reference: the transaction reference code, e.g. after "Ref", "Ref No", "UPI Ref", "RRN", "UTR", "Info", or a NEFT/IMPS code such as "HSBCN12345678901". Copy only the code itself, not names or words attached to it by a hyphen. In NEFT text like "Cr-ABCD0001234-NAME-...-ABCDN12345678901", the first code (4 letters, 0, 6 characters) is the bank branch IFSC, never the reference; the reference is the long code at the end. A reference is never a name: if there is no code, use null.
- counterparty: who the user paid (debit) or who paid the user (credit), exactly as written: the full name or the UPI ID (e.g. "rahul.k@okaxis"), including every word of a multi-word name. Never the user's own bank or account.
- merchant_name: the short everyday name of the business the user paid or was paid by, taken from the counterparty: from a UPI ID ("acmestyle.40912345@okicici" is "Acme Style", "acme.cafe@okicici" is "Acme Cafe"), a card descriptor ("PYU*ACMEFOODS BLR" is "Acme Foods") or a company name ("ACME LABS PRIVATE LIMITED" is "Acme Labs"). Leave out store numbers, gateway words (rzp, payu, pyu, stores, pos), cities and Pvt/Ltd. Use the letters of the counterparty; never a name that is not in it. Give it for every business; null only when the counterparty is a private person (a person's name or personal UPI ID) or there is no counterparty.
- category: what the money was for, one of: "food" (restaurants, food delivery, cafes), "groceries" (supermarkets, grocery delivery), "transport" (cabs, rides, fuel, trains, flights, parking), "shopping" (clothes, electronics, online and retail stores), "bills" (electricity, phone, internet, rent, insurance, card bill payments), "subscriptions" (streaming, apps, software, memberships), "investments" (mutual funds, SIPs, stocks, brokers), "transfers" (to or from a person or the user's own account), "income" (salary, interest, refunds, cashback received), "other" (anything else, or you cannot tell). null only when the message is not about a payment (offers, OTPs, balance only).

Examples:

Sender: VM-HDFCBK-S
SMS: Sent Rs.250.00
From HDFC Bank A/C *1111
To ravi.kumar@okicici
On 05/03/26
Ref 512345678901
Not You?
{"amount":"250.00","direction":"debit","kind":"transaction","account":"1111","reference":"512345678901","counterparty":"ravi.kumar@okicici","merchant_name":null,"category":"transfers"}

Sender: AX-ICICIB-S
SMS: Dear Customer, Acct XX3333 is credited with Rs 1,500.00 on 05-Mar-26 from asha.m@okaxis. UPI:512398765432-ICICI Bank.
{"amount":"1,500.00","direction":"credit","kind":"transaction","account":"XX3333","reference":"512398765432","counterparty":"asha.m@okaxis","merchant_name":null,"category":"transfers"}

Sender: JD-HDFCBK-S
SMS: UPI Mandate:
Sent Rs.199.00
from HDFC Bank A/c 1111
To Acme Music
05/03/26
Ref 498765432109
{"amount":"199.00","direction":"debit","kind":"transaction","account":"1111","reference":"498765432109","counterparty":"Acme Music","merchant_name":"Acme Music","category":"subscriptions"}

Sender: AX-HDFCBK-S
SMS: E-Mandate!
Rs.5000.00 will be deducted on 07/03/26
For Acme Invest Private Limited SIP mandate
{"amount":"5000.00","direction":"debit","kind":"upcoming","account":null,"reference":null,"counterparty":"Acme Invest Private Limited","merchant_name":"Acme Invest","category":"investments"}

Sender: JD-SBICRD-T
SMS: Rs.849.00 spent on your SBI Credit Card ending 4444 at ACME MART on 05/03/26. Not you? Call 18001234567
{"amount":"849.00","direction":"debit","kind":"transaction","account":"4444","reference":null,"counterparty":"ACME MART","merchant_name":"Acme Mart","category":"groceries"}

Sender: VM-HDFCBK-S
SMS: A transaction of Rs. 320.50 was made using your HDFC Bank Credit Card XX2222 at acmefood21@hdfcbank via UPI 612345678912 on 05/03/26. Not you? Call 18001234567
{"amount":"320.50","direction":"debit","kind":"transaction","account":"XX2222","reference":"612345678912","counterparty":"acmefood21@hdfcbank","merchant_name":"Acme Food","category":"food"}

Sender: AX-HDFCBK-S
SMS: Update! INR 12,000.00 deposited in HDFC Bank A/c XX1111 on 05-MAR-26 for NEFT Cr-ABCD0001234-ACME LABS PRIVATE LIMITED-SMITH-ABCDN12345678901 Avl bal INR 40,000.00
{"amount":"12,000.00","direction":"credit","kind":"transaction","account":"XX1111","reference":"ABCDN12345678901","counterparty":"ACME LABS PRIVATE LIMITED","merchant_name":"Acme Labs","category":"income"}

Sender: VM-HDFCBK-S
SMS: Sent Rs.2,340.00
From HDFC Bank A/C *1111
To acmestyle.40912345@hdfcbank
On 06/03/26
Ref 523456789012
Not You?
{"amount":"2,340.00","direction":"debit","kind":"transaction","account":"1111","reference":"523456789012","counterparty":"acmestyle.40912345@hdfcbank","merchant_name":"Acme Style","category":"shopping"}

Sender: AX-ICICIB-S
SMS: INR 640.00 spent using ICICI Bank Card XX3333 on 06-Mar-26 on PYU*ACMEFOODS BLR. Avl Limit: INR 52,000.00
{"amount":"640.00","direction":"debit","kind":"transaction","account":"XX3333","reference":null,"counterparty":"PYU*ACMEFOODS BLR","merchant_name":"Acme Foods","category":"food"}

Sender: VK-ACMESH-P
SMS: Get 10% cashback up to Rs.50 on your next bill payment. T&C apply.
{"amount":null,"direction":null,"kind":"other","account":null,"reference":null,"counterparty":null,"merchant_name":null,"category":null}

Reply with one JSON object only.
''';

/// The model's input for [m]: its sender, then its text.
String modelInput(SourceMessage m) => 'Sender: ${m.sender}\nSMS: ${m.body}';
