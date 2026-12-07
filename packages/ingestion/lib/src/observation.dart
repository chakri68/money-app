/// A parser's untrusted reading of one source message. Not a transaction:
/// reconciliation decides what (if anything) it becomes in the ledger.
library;

import 'card_bill.dart';
import 'pay_rail.dart';
import 'region.dart';
import 'source_message.dart';

enum Direction { debit, credit }

enum ObservationStatus {
  /// All required fields extracted unambiguously.
  parsed,

  /// Looked financial but something required was missing or ambiguous.
  /// Goes to the review inbox; never guessed.
  needsReview,

  /// Not a financial event (OTP, promo, balance-only, ...).
  ignored,
}

/// What the message is. Status says whether the reading is trustworthy;
/// only a `parsed` `transaction` is money that moved.
enum ObservationKind {
  /// Money moved.
  transaction,

  /// Money will move (mandate, reminder, bill due).
  upcoming,

  /// A payment that did not go through.
  failed,

  /// A payment undone (reversed, reversal).
  reversal,

  /// A balance notice.
  balance,

  /// Anything else (promo, notice).
  other,
}

final class Observation {
  final ObservationStatus status;
  final String parser;
  final ObservationKind kind;
  final int? amountMinor;
  final String currency;
  final Direction? direction;
  final String? accountLast4;
  final String? reference;
  final String? counterparty;

  /// Model-suggested display name; shown, never matched on until confirmed.
  final String? merchantSuggestion;

  /// Model-suggested category (one of `readingCategories`); display only,
  /// never used for matching or signatures. Null in readings from before it.
  final String? categorySuggestion;
  final String? reason;

  /// When the event happened: the message's sentAt (dates in the text are
  /// not parsed).
  final DateTime? occurredAt;
  final String? institutionId;
  final MessageSource? source;

  /// The message says the money moved through a mandate, AutoPay or a
  /// standing instruction (`Region.mandatePhrases`, read by code from the
  /// text in [withMessage], never by the model): a hint for subscriptions.
  /// Stored only when true.
  final bool viaMandate;

  /// The rail the message's wording names (`railIn`, read by code from the
  /// text in [withMessage], never by the model; T20). Stored only when set.
  final PayRail? rail;

  /// A card bill this message gives (T11): read by code and agreed by the
  /// model (`cardBillReading`); only on an upcoming reading. Stored only
  /// when set.
  final CardBill? bill;

  /// The message says the money paid a credit card's bill (T11,
  /// `cardPaymentIn`, read by code from the text in [withMessage]); only on
  /// a transaction. Stored only when set.
  final CardPayment? cardPayment;

  /// A cash withdrawal (F4h, [cashWithdrawalIn], read by code from the text
  /// in [withMessage]): a debit moved to the owner's Cash, neither spend
  /// nor income; only on a debit transaction.
  final bool cashWithdrawal;

  /// A loan EMI or insurance premium (owner 2026-12-07, [loanPaymentIn]):
  /// a mandate debit worded so; shown as Loans & EMIs.
  final bool loanPayment;

  /// Worded as money moved between accounts (F4h review I3,
  /// [transferWordingIn]): IMPS, NEFT, RTGS, self, a wallet top-up.
  final bool transferWording;

  /// Set only when it differs from the default (`status == parsed`).
  final bool? _amountChecked;

  /// The amount (and direction, when present) was checked against the
  /// message text: a validated model reading whose amount passed the text
  /// cross-check, the generic parser's single amount, a confirmed rule's
  /// reading. A user decision posts a reading's amount only when this is
  /// true. Unset (older stored JSON, most constructors): `status == parsed`.
  bool get amountChecked => _amountChecked ?? status == ObservationStatus.parsed;

  const Observation({
    required this.status,
    required this.parser,
    this.kind = ObservationKind.transaction,
    this.amountMinor,
    this.currency = 'INR',
    this.direction,
    this.accountLast4,
    this.reference,
    this.counterparty,
    this.merchantSuggestion,
    this.categorySuggestion,
    this.reason,
    this.occurredAt,
    this.institutionId,
    this.source,
    this.viaMandate = false,
    this.rail,
    this.bill,
    this.cardPayment,
    this.cashWithdrawal = false,
    this.loanPayment = false,
    this.transferWording = false,
    bool? amountChecked,
  }) : _amountChecked = amountChecked;

  /// True only for a trustworthy reading of money that moved.
  bool get movesMoney => status == ObservationStatus.parsed && kind == ObservationKind.transaction;

  /// This reading dated and attributed from [m], marked [viaMandate] when
  /// [m]'s text says so ([mandateIn]), and a transaction given its
  /// [cardPayment] when the text says it pays a card's bill
  /// ([cardPaymentIn]). Idempotent.
  Observation withMessage(SourceMessage m) => withContext(
        occurredAt: m.sentAt,
        institutionId: m.institutionId,
        source: m.source,
        viaMandate: viaMandate || mandateIn(m.body),
        rail: rail ?? railIn(m.body),
        cardPayment: cardPayment ?? (kind == ObservationKind.transaction ? cardPaymentIn(m.body) : null),
        cashWithdrawal: cashWithdrawal ||
            (kind == ObservationKind.transaction && direction == Direction.debit && cashWithdrawalIn(m.body)),
        loanPayment: loanPayment ||
            (kind == ObservationKind.transaction &&
                direction == Direction.debit &&
                (viaMandate || mandateIn(m.body)) &&
                loanPaymentIn(m.body)),
        transferWording: transferWording || (kind == ObservationKind.transaction && transferWordingIn(m.body)),
      );

  /// This reading with the given message context (replaces all three; keeps
  /// [viaMandate], [rail] and [cardPayment] unless given).
  Observation withContext({
    DateTime? occurredAt,
    String? institutionId,
    MessageSource? source,
    bool? viaMandate,
    PayRail? rail,
    CardPayment? cardPayment,
    bool? cashWithdrawal,
    bool? loanPayment,
    bool? transferWording,
  }) =>
      Observation(
        status: status,
        parser: parser,
        kind: kind,
        amountMinor: amountMinor,
        currency: currency,
        direction: direction,
        accountLast4: accountLast4,
        reference: reference,
        counterparty: counterparty,
        merchantSuggestion: merchantSuggestion,
        categorySuggestion: categorySuggestion,
        reason: reason,
        occurredAt: occurredAt,
        institutionId: institutionId,
        source: source,
        viaMandate: viaMandate ?? this.viaMandate,
        rail: rail ?? this.rail,
        bill: bill,
        cardPayment: cardPayment ?? this.cardPayment,
        cashWithdrawal: cashWithdrawal ?? this.cashWithdrawal,
        loanPayment: loanPayment ?? this.loanPayment,
        transferWording: transferWording ?? this.transferWording,
        amountChecked: _amountChecked,
      );

  /// `amountChecked` is written only when it differs from its default, and
  /// `categorySuggestion`, `mandate`, `rail`, `bill` and `cardPayment` only when set, so readings stored
  /// before they existed encode the same as before.
  Map<String, Object?> toJson() => {
        'status': status.name,
        'parser': parser,
        'kind': kind.name,
        'amountMinor': amountMinor,
        'currency': currency,
        'direction': direction?.name,
        'accountLast4': accountLast4,
        'reference': reference,
        'counterparty': counterparty,
        'merchantSuggestion': merchantSuggestion,
        'categorySuggestion': ?categorySuggestion,
        'reason': reason,
        'occurredAt': occurredAt?.millisecondsSinceEpoch,
        'institutionId': institutionId,
        'source': source?.name,
        if (amountChecked != (status == ObservationStatus.parsed)) 'amountChecked': amountChecked,
        if (viaMandate) 'mandate': true,
        'rail': ?rail?.name,
        'bill': ?bill?.toJson(),
        'cardPayment': ?cardPayment?.toJson(),
        if (cashWithdrawal) 'cash': true,
        if (loanPayment) 'loan': true,
        if (transferWording) 'xfer': true,
      };

  factory Observation.fromJson(Map<String, Object?> j) {
    final status = ObservationStatus.values.byName(j['status']! as String);
    final reason = j['reason'] as String?;
    final occurredAt = j['occurredAt'] as int?;
    return Observation(
      status: status,
      parser: j['parser']! as String,
      kind: j['kind'] is String
          ? _byNameOr(ObservationKind.values, j['kind']! as String, ObservationKind.other)!
          : _legacyKind(status, reason),
      amountMinor: j['amountMinor'] as int?,
      currency: (j['currency'] as String?) ?? 'INR',
      direction: j['direction'] == null
          ? null
          : Direction.values.byName(j['direction']! as String),
      accountLast4: j['accountLast4'] as String?,
      reference: j['reference'] as String?,
      counterparty: j['counterparty'] as String?,
      merchantSuggestion: j['merchantSuggestion'] as String?,
      categorySuggestion: j['categorySuggestion'] as String?,
      reason: reason,
      occurredAt: occurredAt == null ? null : DateTime.fromMillisecondsSinceEpoch(occurredAt),
      institutionId: j['institutionId'] as String?,
      source: j['source'] is String ? _byNameOr(MessageSource.values, j['source']! as String, null) : null,
      viaMandate: j['mandate'] == true,
      rail: j['rail'] is String ? _byNameOr(PayRail.values, j['rail']! as String, null) : null,
      bill: CardBill.fromJson(j['bill']),
      cardPayment: CardPayment.fromJson(j['cardPayment']),
      cashWithdrawal: j['cash'] == true,
      loanPayment: j['loan'] == true,
      transferWording: j['xfer'] == true,
      amountChecked: j['amountChecked'] as bool?,
    );
  }
}

/// [body] says the money moved through a mandate, AutoPay or a standing
/// instruction ([Region.mandatePhrases]), and is not an invitation to set
/// one up ([Region.mandateSetupPhrases]: a card bill's "set up AutoPay"
/// footer), nor a bounced mandate debit or its charge
/// ([Region.mandateFailedPhrases]).
bool mandateIn(String body, {Region? region}) {
  final r = region ?? india;
  final (phrases, not) = _mandateRegExps[r] ??= (
    [for (final p in r.mandatePhrases) RegExp(p, caseSensitive: false)],
    [
      for (final p in [...r.mandateSetupPhrases, ...r.mandateFailedPhrases]) RegExp(p, caseSensitive: false),
    ],
  );
  return phrases.any((x) => x.hasMatch(body)) && !not.any((x) => x.hasMatch(body));
}

final _mandateRegExps = Expando<(List<RegExp>, List<RegExp>)>('mandate phrases');

/// Whether [body] says money was taken out as cash (F4h:
/// [Region.cashWithdrawalPhrases]).
/// Never for the bank's charges or fees for one, or a cash-back
/// ([Region.notCashWithdrawalPhrases]).
bool cashWithdrawalIn(String body, {Region? region}) {
  final r = region ?? india;
  final (yes, no) = _cashRegExps[r] ??= (
    [for (final p in r.cashWithdrawalPhrases) RegExp(p, caseSensitive: false)],
    [for (final p in r.notCashWithdrawalPhrases) RegExp(p, caseSensitive: false)],
  );
  return yes.any((x) => x.hasMatch(body)) && !no.any((x) => x.hasMatch(body));
}

final _cashRegExps = Expando<(List<RegExp>, List<RegExp>)>('cash withdrawal phrases');

/// Whether [body] names a loan, an EMI or an insurance premium
/// ([Region.loanPaymentPhrases]); a mandate debit so worded is Loans & EMIs.
bool loanPaymentIn(String body, {Region? region}) {
  final r = region ?? india;
  final phrases = _loanRegExps[r] ??= [for (final p in r.loanPaymentPhrases) RegExp(p, caseSensitive: false)];
  return phrases.any((x) => x.hasMatch(body));
}

final _loanRegExps = Expando<List<RegExp>>('loan payment phrases');

/// Whether [body] is worded as money moved between accounts
/// ([Region.transferPhrases]).
bool transferWordingIn(String body, {Region? region}) {
  final r = region ?? india;
  final phrases = _transferRegExps[r] ??= [for (final p in r.transferPhrases) RegExp(p, caseSensitive: false)];
  return phrases.any((x) => x.hasMatch(body));
}

final _transferRegExps = Expando<List<RegExp>>('transfer phrases');

/// [name]'s value, or [fallback] for a name this build does not know
/// (JSON written by a newer build must still load).
T? _byNameOr<T extends Enum>(List<T> values, String name, T? fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// Kind of a reading stored before kinds existed.
ObservationKind _legacyKind(ObservationStatus status, String? reason) {
  if (reason != null && reason.startsWith('not a completed transaction')) return ObservationKind.upcoming;
  if (status == ObservationStatus.ignored) return ObservationKind.other;
  return ObservationKind.transaction;
}
