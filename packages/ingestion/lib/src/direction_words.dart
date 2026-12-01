/// Text evidence for the direction of money, shared by the generic parser and
/// the LLM proposal validator so they can never disagree.
///
/// Verbs and fixed phrases only: bare "credit"/"debit" appear in
/// "Credit Card"/"Debit Card" and say nothing about direction.
library;

final debitEvidence = RegExp(
  r'\b(?:debited|spent|sent|paid|withdrawn|deducted|purchase)\b'
  // HDFC card/UPI-on-card: "A transaction of Rs. 766.00 was made using your
  // HDFC Bank ... Credit Card at <merchant>".
  r'|\btransaction of\b[^\n]{0,40}?\bwas made using your\b'
  // "Rs 199.00 used on HDFC Bank ACME Card at AMAZON ..."
  r'|\bused on\b[^\n]{0,40}?\bcard\b'
  // "AutoPay (E-mandate) Successful! ... Txn Amt: INR199.00"
  r'|\bautopay\b[^\n]{0,30}?\bsuccess(?:ful)?\b',
  caseSensitive: false,
);

final creditEvidence = RegExp(
  r'\b(?:credited|received|deposited|refunded|refund)\b',
  caseSensitive: false,
);

/// Not a completed transaction: future debits, reminders, failures, reversals.
final notPostedEvidence = RegExp(
  r'\b(?:will be (?:debited|deducted|charged)|to be (?:debited|deducted)|reminder|'
  r'failed|declined|reversed|reversal|'
  r'if debited|mandate (?:registered|created))\b',
  caseSensitive: false,
);
