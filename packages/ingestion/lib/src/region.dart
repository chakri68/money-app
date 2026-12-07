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

  /// A mandate debit that bounced, or the bank's charge for it ("NACH RTN
  /// CHGS"): not money the mandate moved.
  final List<String> mandateFailedPhrases;

  /// A cash withdrawal (F4h): money taken out as cash at an ATM or a branch
  /// ("withdrawn at ATM", "ATM WDL", "cash withdrawal"). Read by code from
  /// the message's own wording, as [mandatePhrases] are; a match makes the
  /// debit a move to Cash, not spend.
  final List<String> cashWithdrawalPhrases;

  /// Not a withdrawal though it names one (F4h review I2): the bank's
  /// charges, fees and GST for one, and a merchant's cash-back.
  final List<String> notCashWithdrawalPhrases;

  /// A loan EMI or an insurance premium (owner, 2026-12-07): on a mandate
  /// debit, the payment is Loans & EMIs, not a subscription.
  final List<String> loanPaymentPhrases;

  /// Money moved between accounts, not paid to a shop (F4h review I3): an
  /// IMPS, NEFT or RTGS transfer, a self or own-account transfer, a wallet
  /// top-up. Only a leg with such wording (or none with a payee) can be
  /// asked about as a move.
  final List<String> transferPhrases;

  /// A card bill (T11, `card_bill.dart`): the label before the bill's total
  /// ("Total amount due"), before its minimum ("Min. amt due"), and the
  /// wording before its due date ("due by", "pay by"). Read by code; the
  /// model only says the message is a bill (upcoming or a statement).
  final List<String> billTotalPhrases;
  final List<String> billMinimumPhrases;
  final List<String> billDuePhrases;

  /// Money paid to a credit card's bill ("Payment ... received towards your
  /// Credit Card", "towards Credit Card XX1234 payment"), and the words that
  /// make such wording something else (a purchase, a refund).
  final List<String> cardPaymentPhrases;
  final List<String> notCardPaymentPhrases;

  /// A reference code: digits, or letters and digits; never a bank IFSC.
  final RegExp referenceShape;

  /// A bank branch code ("ABCD0123456").
  final RegExp ifscShape;

  /// Statement column header words (F4a, `packages/statements`), by column
  /// role name (`date`, `valueDate`, `narration`, `reference`, `moneyOut`,
  /// `moneyIn`, `amount`, `drCr`, `balance`): regex sources matched against
  /// the header cell lower-cased with whitespace collapsed, tried in this
  /// order. They only suggest a mapping; the owner confirms it.
  final Map<String, List<String>> statementHeaders;

  /// Words in a statement line that give the opening or closing balance
  /// ("Opening balance"), not a payment.
  final List<String> statementOpeningPhrases;
  final List<String> statementClosingPhrases;

  /// Words a statement's total or footer line starts with ("Total",
  /// "Grand total"): such a line is never a payment row.
  final List<String> statementTotalPhrases;

  /// Numeric dates whose parts are all 12 or less are read day first
  /// (`DD/MM/YYYY`) when this is true.
  final bool datesDayFirst;

  /// The region's offset from UTC in minutes (India: +05:30). A statement
  /// time with a zone ("…T20:00:00Z") is dated on the region's day, not the
  /// device's, so a row's key does not depend on where the phone is.
  final int utcOffsetMinutes;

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
    this.mandateFailedPhrases = const [],
    this.cashWithdrawalPhrases = const [],
    this.notCashWithdrawalPhrases = const [],
    this.loanPaymentPhrases = const [],
    this.transferPhrases = const [],
    this.billTotalPhrases = const [],
    this.billMinimumPhrases = const [],
    this.billDuePhrases = const [],
    this.cardPaymentPhrases = const [],
    this.notCardPaymentPhrases = const [],
    required this.referenceShape,
    required this.ifscShape,
    this.statementHeaders = const {},
    this.statementOpeningPhrases = const [],
    this.statementClosingPhrases = const [],
    this.statementTotalPhrases = const [],
    this.datesDayFirst = true,
    this.utcOffsetMinutes = 0,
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
    // NACH, ACH and ECS debits run on a registered mandate (a UMRN). One
    // list for SMS and statement narrations (F4c, Q1). NACH, with e-NACH,
    // eNACH, ENACH and a glued or underscored DR ("NACH_DR", "NACHDR"):
    // a word of its own, so names like "Nachiket" or "Ganache" are not.
    r'(?<![a-z0-9])e?-?nach(?:_?(?:dr|db))?(?![a-z0-9])',
    // ACH and ECS are also shop names ("ECS Computers", "ACH Store"): only
    // with a debit marker after them ("ACH D-", "ECS DR", "ACH_DR",
    // "ECS/ACME", "ECS debit") or "via/towards/through/by" before them.
    r'(?<![a-z0-9])(?:ach|ecs)(?=\s?d-|\s?(?:dr|db|debit)\b|_|/)',
    r'\b(?:via|towards|through|by)\s+(?:ach|ecs)\b',
  ],
  mandateFailedPhrases: const [
    // "NACH RTN CHGS", "ACH DEBIT RETURN CHARGES", "ECS bounce charges",
    // "NACH dishonoured", "returned unpaid".
    r'\b(?:rtn|return(?:ed)?|bounced?|dishono(?:u)?red|unpaid)\b',
  ],
  mandateSetupPhrases: const [
    r'\b(?:set ?up|register|enable|activate)\b[^\n]{0,20}?\b(?:auto ?pay|e?-?mandate|standing instruction)\b',
  ],
  billTotalPhrases: const [
    r'\btotal\s+(?:amount\s+|amt\.?\s+)?(?:due|outstanding|payable)\b',
    r'\btotal\s+dues?\b',
    r'\b(?:statement|bill)\s+(?:amount|amt\.?|balance|outstanding)\b',
    r'\bbill\s+(?:of|for)\b',
    r'\b(?:outstanding|o/s)\s+(?:amount|amt\.?|balance)\b',
    r'\b(?:amount|amt\.?)\s+due\b',
  ],
  billMinimumPhrases: const [
    r'\bmin(?:imum|\.)?\s*(?:amount\s+|amt\.?\s*)?(?:due|payable|payment)\b',
    r'\bMAD\b',
  ],
  billDuePhrases: const [
    r'\b(?:due|payable|pay|paid)\s+(?:date\s*)?(?:by|on|before)?\b',
    r'\bdue\s+date\b',
    r'\bpayment\s+date\b',
  ],
  cashWithdrawalPhrases: const [
    // "Rs.2000 withdrawn at ATM", "ATM WDL", "ATM cash withdrawal",
    // "withdrawn from ATM", "NFS/ATM" (the network's withdrawal code).
    // A withdrawal verb near "ATM" (never "cash" alone: "ATM CAFE … Cash
    // back" is a purchase).
    r'\batm\b[^\n]{0,40}?\b(?:withdrawn|withdrawal|wdl|wdrl|cwdr)\b',
    r'\b(?:withdrawn|withdrawal|wdl|wdrl|cwdr)\b[^\n]{0,40}?\b(?:at|from|on|via)\s+(?:an?\s+)?atm\b',
    r'\bcash\s+withdrawal\b',
    r'\bnfs\s*/\s*cwdr\b',
  ],
  // Only next to the withdrawal words (F4h re-review): a "Charges may
  // apply" footer or "TAX" in a place name never cancels a withdrawal.
  notCashWithdrawalPhrases: const [
    // "withdrawal charges", "WDL CHGS", "withdrawal fee", "cash withdrawal
    // service charge".
    r'\b(?:withdrawals?|wdl|wdrl|cwdr)\b\W{0,3}(?:[a-z]+\W{1,3})?(?:charges?|chgs|chrgs?|fees?|commission)\b',
    // "fee for ATM withdrawal", "charges on cash withdrawal".
    r'\b(?:charges?|chgs|chrgs?|fees?|commission)\b\W{1,3}(?:for|on|towards)\b[^\n]{0,20}?\b(?:withdrawals?|wdl)\b',
  ],
  // "Premium" only beside an insurance or policy word (F4h re-review):
  // "YouTube Premium" and "Spotify Premium" are subscriptions.
  loanPaymentPhrases: const [
    r'\b(?:loans?|emi|insurance)\b',
    r'\blic\b',
    r'\b(?:policy|ins|life|health|term)\b\.?\W{0,3}prem(?:ium)?\b',
    r'\bprem(?:ium)?\b\W{0,3}(?:for\s+(?:your\s+)?)?(?:policy|insurance)\b',
  ],
  transferPhrases: const [
    r'\b(?:imps|neft|rtgs)\b',
    r'\bself\b[^\n]{0,20}?\b(?:transfer|trf|tfr)\b|\b(?:transfer|trf|tfr)\b[^\n]{0,20}?\bself\b',
    r'\bown\s+(?:a/?c|acc(?:oun)?t)\b',
    // A wallet top-up: "added to your wallet", "wallet loaded", "load money".
    r'\b(?:added|loaded|load(?:ed)?\s+money|top[ -]?up|topped\s+up)\b[^\n]{0,40}?\bwallet\b',
    r'\bwallet\b[^\n]{0,40}?\b(?:top[ -]?up|topped\s+up|loaded|load)\b',
  ],
  cardPaymentPhrases: const [
    // "Payment of Rs.X received towards your ... Credit Card XX1234"
    r'\bpayment\b[^\n]{0,40}?\b(?:received|credited|successful|processed)\b[^\n]{0,40}?\bcard\b',
    // "debited ... towards Credit Card XX1234 payment", "credit card bill payment"
    r'\bcredit\s*card\b[^\n]{0,25}?\b(?:bill\s+)?(?:payment|pmt)\b',
    r'\bcc\s*(?:bill\s*)?(?:payment|pmt)\b',
    // "paid towards your credit card"
    r'\b(?:paid|payment)\b[^\n]{0,30}?\btowards\b[^\n]{0,30}?\bcredit\s*card\b',
    // "Rs X paid from A/c XX1111 to Acme Credit Card XX2391"
    r'\bpaid\b[^\n]{0,40}?\bto\b[^\n]{0,30}?\bcredit\s*card\b',
  ],
  notCardPaymentPhrases: const [
    r'\b(?:using|spent|purchase|refund(?:ed)?|cashback|revers(?:ed|al)|failed|declined)\b',
    // A bill or notice ("is due on", "will be debited"), not "Total due is now".
    r'\b(?:is|are)\s+due\b|\bdue\s+(?:on|by|date)\b|\bwill\s+be\s+(?:debited|charged|paid)\b',
    // A purchase on the card: "debited from your Acme RuPay Credit Card",
    // "debited on your Credit Card"; a UPI payment from it.
    r'\bdebited\s+(?:from|on|to)\s+(?:your\s+)?(?:[a-z]+\s+){0,4}credit\s*card\b',
    r'\bupi\s+payment\b',
  ],
  referenceShape: RegExp(r'^(?![A-Za-z]{4}0[A-Za-z0-9]{6}$)(?=[A-Za-z]*[0-9])[A-Za-z0-9]{6,24}$'),
  ifscShape: RegExp(r'^[A-Za-z]{4}0[A-Za-z0-9]{6}$'),
  statementHeaders: const {
    // Checked first: "Value Dt" is not the transaction date.
    'valueDate': [r'\bvalue\s*(?:date|dt)\b'],
    'date': [r'\b(?:txn|tran|transaction|posting|post|book(?:ing)?)?\s*(?:date|dt)\b'],
    'balance': [r'\bbalance\b', r'\bbal\b'],
    'reference': [r'\bchq', r'\bcheque', r'\bref(?:erence)?\b', r'\butr\b', r'\binstrument\b'],
    'narration': [r'\bnarration\b', r'\bparticulars\b', r'\bdescription\b', r'\bdetails\b', r'\bremarks\b'],
    // Not a bare "Type": that is often the rail (UPI, NEFT). A Dr/Cr
    // column must also hold Dr/Cr words to be taken as one.
    'drCr': [r'^(?:dr\s*/\s*cr|cr\s*/\s*dr|d\s*/\s*c|c\s*/\s*d|debit\s*/\s*credit|credit\s*/\s*debit)\.?$'],
    'moneyOut': [r'\bwithdrawals?\b', r'\bdebits?\b', r'\bpaid out\b', r'\bmoney out\b', r'^dr\b\.?(?:\s*(?:amt|amount)\b\.?)?$'],
    'moneyIn': [r'\bdeposits?\b', r'\bcredits?\b', r'\bpaid in\b', r'\bmoney in\b', r'^cr\b\.?(?:\s*(?:amt|amount)\b\.?)?$'],
    'amount': [r'\bamount\b', r'\bamt\b'],
  },
  statementOpeningPhrases: const [r'\bopening\s+bal(?:ance)?\b', r'\bbalance\s+(?:b/f|brought\s+forward)\b', r'\bb/f\b'],
  statementClosingPhrases: const [r'\bclosing\s+bal(?:ance)?\b', r'\bbalance\s+(?:c/f|carried\s+forward)\b', r'\bc/f\b'],
  statementTotalPhrases: const [
    r'\b(?:grand\s+|sub[\s-]?)?totals?\b',
    r'\b(?:statement\s+)?summary\b',
    r'\b(?:dr|cr|debit|credit)\s+count\b',
  ],
  utcOffsetMinutes: 330,
);
