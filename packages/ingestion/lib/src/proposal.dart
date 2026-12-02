/// Validation of model (or user) field proposals against the source text.
///
/// The model only points at text. Everything that matters is decided here,
/// in code: verbatim presence, amount parsing, direction evidence, and
/// agreement with the generic parser.
library;

import 'package:money_domain/money_domain.dart';

import 'direction_words.dart';
import 'generic_sms_parser.dart';
import 'observation.dart';
import 'template.dart';

enum SmsField { amount, account, reference, counterparty }

/// Raw proposal as returned by a model: strings copied from the message.
final class FieldProposal {
  final String? amount;
  final String? direction; // "debit" | "credit"

  /// Model's message type. Only ever used to *downgrade* to review.
  final String? kind;
  final String? account;
  final String? reference;
  final String? counterparty;

  /// Display-name suggestion (e.g. "Zomato" for zomato.payu@...). Not
  /// evidence: never used for matching until the user confirms it.
  final String? merchantName;

  const FieldProposal({
    this.amount,
    this.direction,
    this.kind,
    this.account,
    this.reference,
    this.counterparty,
    this.merchantName,
  });

  factory FieldProposal.fromJson(Map<String, Object?> j) {
    String? s(String k) {
      final v = j[k];
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty || t.toLowerCase() == 'null' ? null : t;
    }

    return FieldProposal(
      amount: s('amount'),
      direction: s('direction')?.toLowerCase(),
      kind: s('kind')?.toLowerCase(),
      account: s('account'),
      reference: s('reference'),
      counterparty: s('counterparty'),
      merchantName: s('merchant_name') ?? s('merchantName'),
    );
  }
}

/// Character range of an accepted field in the message.
final class FieldSpan {
  final int start, end;
  const FieldSpan(this.start, this.end);
  @override
  bool operator ==(Object o) => o is FieldSpan && o.start == start && o.end == end;
  @override
  int get hashCode => Object.hash(start, end);
  @override
  String toString() => '[$start,$end)';
}

final class ValidatedProposal {
  final SmsObservation observation;
  final Map<SmsField, FieldSpan> spans;
  final List<String> dropped; // fields rejected by validation, for diagnostics
  const ValidatedProposal(this.observation, this.spans, this.dropped);
}

/// An account/card number must follow account wording ("A/c", "Card x",
/// "DC", "A/C *"), so digits inside a UPI ID or reference never become one.
final _accountContext = RegExp(
    r'\b(?:a/?c|acct|account|card|dc|cc)(?:\s*(?:no\.?|number|ending(?:\s+with)?))?'
    r'\s*[:.]?\s*[x*]*$',
    caseSensitive: false);

/// True when [span] follows account wording (see [_accountContext]).
bool accountInContext(String body, FieldSpan span) {
  final before = body.substring(span.start < 30 ? 0 : span.start - 30, span.start);
  return _accountContext.hasMatch(before);
}

final _debitWords = debitEvidence;
final _creditWords = creditEvidence;
// Not completed transactions: future debits, failures, reversals.
final _notPostedWords = notPostedEvidence;
const _notPostedKinds = {'upcoming', 'failed', 'reversal', 'balance', 'other'};

/// Any hint that money has not moved yet; keeps the model's "upcoming".
final _futureWords = RegExp(
  r'\b(?:will|shall|due|dues|scheduled|upcoming|reminder|set ?up|registered|created|modified|'
  r'mandate set|pending|request(?:ed)?|collect)\b',
  caseSensitive: false,
);

/// A reference code: digits, or letters and digits (NEFT/IMPS "HSBCN1234…").
/// Never a bank branch IFSC ("ABCD0123456").
final _referenceShape = RegExp(r'^(?![A-Za-z]{4}0[A-Za-z0-9]{6}$)(?=[A-Za-z]*[0-9])[A-Za-z0-9]{6,24}$');

String _alnum(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

final _leadingPrefix = RegExp('^$amountPrefix\\s*');
final _amountShape = RegExp('^$amountNumber\$');
final _merchantShape = RegExp(r"^[A-Za-z0-9][A-Za-z0-9 &.'\-]{0,39}$");

ValidatedProposal validateProposal(
  String body,
  FieldProposal p, {
  required String parserId,
}) {
  final spans = <SmsField, FieldSpan>{};
  final dropped = <String>[];

  FieldSpan? locate(String? text) {
    if (text == null) return null;
    final i = body.indexOf(text);
    return i < 0 ? null : FieldSpan(i, i + text.length);
  }

  SmsObservation review(String reason, {int? amount, Direction? dir}) =>
      SmsObservation(
        status: ObservationStatus.needsReview,
        parser: parserId,
        amountMinor: amount,
        direction: dir,
        reason: reason,
      );

  // OTPs are never transactions, whatever the model says.
  final generic = parseGenericSms(body);
  if (generic.status == ObservationStatus.ignored && generic.reason == 'otp') {
    return ValidatedProposal(
        const SmsObservation(
            status: ObservationStatus.ignored, parser: genericParserId, reason: 'otp'),
        const {},
        dropped);
  }

  // Amount: numeric part must appear verbatim and parse exactly.
  int? amount;
  final rawAmount = p.amount?.replaceFirst(_leadingPrefix, '');
  if (rawAmount != null && _amountShape.hasMatch(rawAmount)) {
    // Prefer the occurrence inside an "Rs.<n>" token, so a matching digit
    // run elsewhere (a reference, a date) is never mistaken for the amount.
    FieldSpan? span;
    final wanted = Money.parse(rawAmount, 'INR').minor;
    for (final t in tokenize(body)) {
      if (t.kind != TokenKind.amount) continue;
      final num = t.text.replaceFirst(_leadingPrefix, '');
      if (!_amountShape.hasMatch(num)) continue;
      if (Money.parse(num, 'INR').minor == wanted) {
        span = FieldSpan(t.end - num.length, t.end);
        break;
      }
    }
    span ??= locate(rawAmount);
    if (span != null) {
      try {
        final v = Money.parse(rawAmount, 'INR').minor;
        if (v > 0) {
          amount = v;
          spans[SmsField.amount] = span;
        }
      } on FormatException {
        // fall through to dropped
      }
    }
  }
  if (amount == null) {
    dropped.add('amount');
    return ValidatedProposal(review('model amount not verifiable'), spans, dropped);
  }

  // Direction: must be backed by a keyword in the message.
  Direction? dir;
  if (p.direction == 'debit' && _debitWords.hasMatch(body)) dir = Direction.debit;
  if (p.direction == 'credit' && _creditWords.hasMatch(body)) dir = Direction.credit;

  // Never post something that is not a completed transaction. Either the
  // text or the model saying so is enough; neither can upgrade. Checked
  // before direction so a held message says why it is held.
  // The model saying "upcoming" is overruled only when the text is plainly a
  // completed payment: no future, reminder or setup wording anywhere. Small
  // models wobble on "mandate".
  final modelHolds = _notPostedKinds.contains(p.kind) && !(p.kind == 'upcoming' && !_futureWords.hasMatch(body));
  if (_notPostedWords.hasMatch(body) || modelHolds || (dir == null && _futureWords.hasMatch(body))) {
    return ValidatedProposal(
        review('not a completed transaction (${p.kind ?? 'text'})', amount: amount, dir: dir),
        spans,
        dropped);
  }

  if (dir == null) {
    dropped.add('direction');
    return ValidatedProposal(
        review('model direction not supported by text', amount: amount), spans, dropped);
  }

  // Cross-check with the amounts actually written in the message.
  final allAmounts = RegExp('$amountPrefix\\s*($amountNumber)(?![0-9])')
      .allMatches(body)
      .map((m) => Money.parse(m.group(1)!, 'INR').minor)
      .toSet();
  if (allAmounts.isNotEmpty && !allAmounts.contains(amount)) {
    return ValidatedProposal(
        review('model amount disagrees with text', amount: amount, dir: dir),
        spans,
        dropped);
  }

  // Optional fields: kept only if verbatim and well-formed.
  String? account;
  final accSpan = locate(p.account);
  final accDigits = p.account == null ? null : RegExp(r'(\d{4})$').firstMatch(p.account!);
  if (accSpan != null && accDigits != null && accountInContext(body, accSpan)) {
    account = accDigits.group(1);
    spans[SmsField.account] = accSpan;
  } else if (p.account != null) {
    dropped.add('account');
  }

  // The model sometimes copies a whole "IFSC-NAME-...-CODE" chain: keep its
  // last code-like piece.
  String? refText = p.reference;
  if (refText != null && !_referenceShape.hasMatch(refText)) {
    refText = refText.split(RegExp(r'[\s\-:]+')).lastWhere(_referenceShape.hasMatch, orElse: () => refText!);
  }
  String? reference;
  final refSpan = locate(refText);
  if (refSpan != null && _referenceShape.hasMatch(refText!)) {
    reference = refText;
    spans[SmsField.reference] = refSpan;
  } else if (p.reference != null) {
    dropped.add('reference');
  }

  String? counterparty;
  final cpSpan = locate(p.counterparty);
  if (cpSpan != null && p.counterparty!.length <= 80) {
    counterparty = p.counterparty;
    spans[SmsField.counterparty] = cpSpan;
  } else if (p.counterparty != null) {
    dropped.add('counterparty');
  }

  // Display name must be grounded in the accepted counterparty text.
  final name = p.merchantName;
  final merchant = name != null &&
          counterparty != null &&
          _merchantShape.hasMatch(name) &&
          _alnum(name).length >= 2 &&
          _alnum(counterparty).contains(_alnum(name))
      ? name
      : null;
  if (name != null && merchant == null) dropped.add('merchant_name');

  return ValidatedProposal(
    SmsObservation(
      status: ObservationStatus.parsed,
      parser: parserId,
      amountMinor: amount,
      direction: dir,
      accountLast4: account,
      reference: reference,
      counterparty: counterparty,
      merchantSuggestion: merchant,
    ),
    spans,
    dropped,
  );
}
