/// A parser's untrusted reading of one source message. Not a transaction:
/// reconciliation decides what (if anything) it becomes in the ledger.
library;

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

final class SmsObservation {
  final ObservationStatus status;
  final String parser;
  final int? amountMinor;
  final String currency;
  final Direction? direction;
  final String? accountLast4;
  final String? reference;
  final String? counterparty;

  /// Model-suggested display name; shown, never matched on until confirmed.
  final String? merchantSuggestion;
  final String? reason;

  const SmsObservation({
    required this.status,
    required this.parser,
    this.amountMinor,
    this.currency = 'INR',
    this.direction,
    this.accountLast4,
    this.reference,
    this.counterparty,
    this.merchantSuggestion,
    this.reason,
  });

  Map<String, Object?> toJson() => {
        'status': status.name,
        'parser': parser,
        'amountMinor': amountMinor,
        'currency': currency,
        'direction': direction?.name,
        'accountLast4': accountLast4,
        'reference': reference,
        'counterparty': counterparty,
        'merchantSuggestion': merchantSuggestion,
        'reason': reason,
      };

  factory SmsObservation.fromJson(Map<String, Object?> j) => SmsObservation(
        status: ObservationStatus.values.byName(j['status']! as String),
        parser: j['parser']! as String,
        amountMinor: j['amountMinor'] as int?,
        currency: (j['currency'] as String?) ?? 'INR',
        direction: j['direction'] == null
            ? null
            : Direction.values.byName(j['direction']! as String),
        accountLast4: j['accountLast4'] as String?,
        reference: j['reference'] as String?,
        counterparty: j['counterparty'] as String?,
        merchantSuggestion: j['merchantSuggestion'] as String?,
        reason: j['reason'] as String?,
      );
}
