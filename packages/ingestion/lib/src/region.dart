/// Country-level message conventions: currency, how amounts are written,
/// boilerplate words and direction phrases common to every bank there.
///
/// Phrases are regex sources (case-insensitive when compiled). Bank-specific
/// words and phrases live in the institution registry (institutions.dart).
library;

final class Region {
  final String currency;

  /// Regex source for the text before an amount number ("Rs.", "INR", "₹").
  final String amountPrefix;

  /// Regex source for an amount number ("1,23,456.50").
  final String amountNumber;

  /// Lower-case words that stay literal in signatures.
  final Set<String> vocabulary;

  final List<String> debitPhrases;
  final List<String> creditPhrases;

  /// Not a completed transaction: future debits, reminders, failures.
  final List<String> notPostedPhrases;

  /// Broad hints that money has not moved yet (due, reminder, request...).
  /// Weaker than [notPostedPhrases]: they make a message upcoming only when
  /// it has no payment verb.
  final List<String> futurePhrases;

  /// Among not-posted wording: the payment failed or was declined.
  final List<String> failedPhrases;

  /// Among not-posted wording: the payment was undone.
  final List<String> reversalPhrases;

  /// The money moved through a mandate, AutoPay or a standing instruction
  /// (`Observation.viaMandate`).
  final List<String> mandatePhrases;

  /// An invitation to set one up (a footer), which is not a mandate debit.
  final List<String> mandateSetupPhrases;

  /// A reference code: digits, or letters and digits; never a bank IFSC.
  final RegExp referenceShape;

  /// A bank branch code ("ABCD0123456").
  final RegExp ifscShape;

  const Region({
    required this.currency,
    required this.amountPrefix,
    required this.amountNumber,
    required this.vocabulary,
    required this.debitPhrases,
    required this.creditPhrases,
    required this.notPostedPhrases,
    required this.futurePhrases,
    required this.failedPhrases,
    required this.reversalPhrases,
    this.mandatePhrases = const [],
    this.mandateSetupPhrases = const [],
    required this.referenceShape,
    required this.ifscShape,
  });
}

/// India. Boilerplate of Indian bank/UPI messages, lower-case; "A/C" is
/// tokenized as one word.
final india = Region(
  currency: 'INR',
  amountPrefix: r'(?:[Rr][Ss]\.?|INR|inr|₹)',
  amountNumber: r'[0-9][0-9,]*(?:\.[0-9]{1,2})?',
  vocabulary: const {
    // direction and status: must never become wildcards
    'sent', 'spent', 'paid', 'debited', 'deducted', 'withdrawn', 'purchase',
    'credited', 'received', 'deposited', 'refunded', 'refund', 'reversed',
    'reversal', 'failed', 'declined', 'will', 'be', 'to', 'from', 'by',
    'mandate', 'emandate', 'autopay', 'sip', 'standing', 'instruction',
    'collect', 'request', 'due', 'bill', 'payment', 'towards', 'otp',
    // structure
    'on', 'at', 'for', 'in', 'of', 'is', 'the', 'has', 'been', 'your', 'you',
    'ur', 'an', 'and', 'or', 'if', 'not', 'do', 'with', 'via', 'now', 'here',
    'ref', 'no', 'rrn', 'utr', 'id', 'umn', 'vpa', 'info', 'txn',
    'transaction', 'avl', 'bal', 'balance', 'available', 'limit', 'amount',
    'acct', 'account', 'ac', 'card', 'credit', 'debit', 'ending', 'upi', 'neft',
    'imps', 'rtgs', 'atm', 'pos', 'cr', 'dr', 'rs', 'inr', 'bank',
    'netbanking', 'net', 'banking', 'mobile', 'call', 'sms',
    'block', 'dear', 'customer', 'alert', 'update', 'thank', 'thanks', 'team',
    'regards', 'valid', 'share', 'min', 'total', 'statement', 'generated',
    'date', 'dt', 'successfully', 'visit', 'click', 'mins', 'minutes', 'security', 'reasons', 'never', 'anyone',
    'a/c', 'e-mandate', 'a', 'i',
  },
  debitPhrases: const [
    r'\b(?:debited|spent|sent|paid|withdrawn|deducted|purchase)\b',
    // "AutoPay (E-mandate) Successful! ... Txn Amt: INR199.00"
    r'\bautopay\b[^\n]{0,30}?\bsuccess(?:ful)?\b',
  ],
  creditPhrases: const [
    r'\b(?:credited|received|deposited|refunded|refund)\b',
  ],
  notPostedPhrases: const [
    r'\b(?:will be (?:debited|deducted|charged)|to be (?:debited|deducted)|reminder|'
        r'failed|declined|reversed|reversal|'
        r'if debited|mandate (?:registered|created))\b',
  ],
  futurePhrases: const [
    r'\b(?:will|shall|due|dues|scheduled|upcoming|reminder|set ?up|registered|created|modified|'
        r'mandate set|pending|request(?:ed)?|collect)\b',
  ],
  failedPhrases: const [r'\b(?:failed|declined)\b'],
  reversalPhrases: const [r'\b(?:reversed|reversal)\b'],
  mandatePhrases: const [
    // "UPI Mandate: Sent Rs.199.00", "E-Mandate debit", "SI debited".
    r'\b(?:upi[ -]?)?e?-?mandate\b',
    // "AutoPay (E-mandate) Successful!"
    r'\bauto ?pay\b[^\n]{0,30}?\bsuccess(?:ful)?\b',
    r'\bstanding instruction\b',
  ],
  mandateSetupPhrases: const [
    r'\b(?:set ?up|register|enable|activate)\b[^\n]{0,20}?\b(?:auto ?pay|e?-?mandate|standing instruction)\b',
  ],
  referenceShape: RegExp(r'^(?![A-Za-z]{4}0[A-Za-z0-9]{6}$)(?=[A-Za-z]*[0-9])[A-Za-z0-9]{6,24}$'),
  ifscShape: RegExp(r'^[A-Za-z]{4}0[A-Za-z0-9]{6}$'),
);
