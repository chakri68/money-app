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
import 'region.dart';
import 'template.dart';

enum Field { amount, account, reference, counterparty }

/// The categories a model may pick for a reading (the prompt lists them; the
/// app's category list has the same names). Display only: never evidence,
/// never matched on.
const readingCategories = [
  'food',
  'groceries',
  'transport',
  'shopping',
  'bills',
  'subscriptions',
  'investments',
  'transfers',
  'income',
  'other',
];

/// Raw proposal as returned by a model: strings copied from the message.
final class FieldProposal {
  final String? amount;
  final String? direction; // "debit" | "credit"

  /// Model's message type. Can only make a message a non-transaction
  /// (see [validateProposal]); never makes one a transaction.
  final String? kind;
  final String? account;
  final String? reference;
  final String? counterparty;

  /// Display-name suggestion (e.g. "Zomato" for zomato.payu@...). Not
  /// evidence: never used for matching until the user confirms it.
  final String? merchantName;

  /// The model's category, one of [readingCategories] (display only).
  final String? category;

  const FieldProposal({
    this.amount,
    this.direction,
    this.kind,
    this.account,
    this.reference,
    this.counterparty,
    this.merchantName,
    this.category,
  });

  factory FieldProposal.fromJson(Map<String, Object?> j) {
    String? s(String k) {
      final v = j[k];
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty || t.toLowerCase() == 'null' ? null : t;
    }

    // A bare number is taken as written (450.00 arrives as 450.0); it is
    // checked against the message like any amount.
    final rawAmount = j['amount'];
    return FieldProposal(
      amount: rawAmount is num ? rawAmount.toString() : s('amount'),
      direction: s('direction')?.toLowerCase(),
      kind: s('kind')?.toLowerCase(),
      account: s('account'),
      reference: s('reference'),
      counterparty: s('counterparty'),
      merchantName: s('merchant_name') ?? s('merchantName'),
      category: s('category')?.toLowerCase(),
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
  final Observation observation;
  final Map<Field, FieldSpan> spans;
  final List<String> dropped; // fields rejected by validation, for diagnostics

  /// The model gave no amount that is in the message (none, unparseable
  /// output, too long, or not one of its amounts) and did not call it
  /// anything but a transaction: it read nothing usable, so it is no
  /// evidence against another reader's reading (see `resolveReading`).
  /// False when the model says failed, reversal, balance or other, or
  /// upcoming while the text has future wording (without it the validator
  /// overrules "upcoming" anyway): that doubt stays.
  final bool amountRejected;

  /// A transaction whose amount checked out but the model gave no direction
  /// (null, or neither "debit" nor "credit"): no evidence against a reading
  /// with the same amount (see `resolveReading`). A "debit" or "credit" the
  /// text does not back is a disagreement, not this.
  final bool directionMissing;
  const ValidatedProposal(this.observation, this.spans, this.dropped,
      {this.amountRejected = false, this.directionMissing = false});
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
/// Any hint that money has not moved yet; keeps the model's "upcoming".
final _futureWords = futureEvidence;

/// A reference code (see [Region.referenceShape]).
final _referenceShape = india.referenceShape;

String _alnum(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

final _leadingPrefix = RegExp('^$amountPrefix\\s*');
final _amountShape = RegExp('^$amountNumber\$');
final _merchantShape = RegExp(r"^[A-Za-z0-9][A-Za-z0-9 &.'\-]{0,39}$");

/// Whether [name] may be shown as the payee of [counterparty]: a short
/// name-like text whose letters and digits appear in it (a display name is
/// never invented, only shortened).
bool merchantGrounded(String name, String counterparty) =>
    _merchantShape.hasMatch(name) && _alnum(name).length >= 2 && _alnum(counterparty).contains(_alnum(name));

/// [text] in minor units, or null when it is not an amount [Money.parse]
/// accepts (too long, malformed).
int? _minorOrNull(String text) {
  try {
    return Money.parse(text, india.currency).minor;
  } on FormatException {
    return null;
  } on AmountOutOfRange {
    return null;
  }
}

ValidatedProposal validateProposal(
  String body,
  FieldProposal p, {
  required String parserId,
}) {
  final spans = <Field, FieldSpan>{};
  final dropped = <String>[];

  FieldSpan? locate(String? text) {
    if (text == null) return null;
    final i = body.indexOf(text);
    return i < 0 ? null : FieldSpan(i, i + text.length);
  }

  // [checked]: the amount passed the text cross-check below.
  Observation review(String reason,
          {int? amount,
          Direction? dir,
          ObservationKind kind = ObservationKind.transaction,
          bool checked = false}) =>
      Observation(
        status: ObservationStatus.needsReview,
        parser: parserId,
        kind: kind,
        amountMinor: amount,
        direction: dir,
        reason: reason,
        amountChecked: checked,
      );

  // OTPs are never transactions, whatever the model says.
  final generic = parseGenericSms(body);
  if (generic.status == ObservationStatus.ignored && generic.reason == 'otp') {
    return ValidatedProposal(
        const Observation(
            status: ObservationStatus.ignored,
            parser: genericParserId,
            kind: ObservationKind.other,
            reason: 'otp'),
        const {},
        dropped);
  }

  // Kind. Text "not completed" wording sets it (failed, reversal, else
  // upcoming); so does the model's non-transaction kind. Neither can make a
  // non-transaction a transaction. The model saying "upcoming" is overruled
  // only when the text is plainly a completed payment: no future, reminder
  // or setup wording anywhere (small models wobble on "mandate").
  // Future wording with no payment verb at all ("is due") is upcoming too,
  // unless the model calls it balance/other (both are non-transactions).
  final strongKind = notPostedKind(body);
  final weakKind = strongKind ?? textKind(body);
  final modelKind = switch (p.kind) {
    'failed' => ObservationKind.failed,
    'reversal' => ObservationKind.reversal,
    'upcoming' when _futureWords.hasMatch(body) => ObservationKind.upcoming,
    'balance' => ObservationKind.balance,
    'other' => ObservationKind.other,
    _ => null,
  };
  // The model's failed/reversal stands only when the text has failed/declined
  // or reversed/reversal wording; on its own it would hide a real payment, so
  // the text's kind stays and a person settles it.
  final modelNotPosted = modelKind == ObservationKind.failed || modelKind == ObservationKind.reversal;
  final textNotPosted = strongKind == ObservationKind.failed || strongKind == ObservationKind.reversal;
  final modelDisputed = modelNotPosted && !textNotPosted;
  final kind = modelNotPosted
      ? (textNotPosted ? modelKind! : weakKind ?? ObservationKind.transaction)
      : strongKind ?? modelKind ?? weakKind ?? ObservationKind.transaction;
  // Only the model says "not a payment" while the text has payment wording:
  // a person settles it (never ignored, never taken out of review).
  final modelOnly = !modelDisputed &&
      weakKind == null &&
      modelKind != null &&
      (_debitWords.hasMatch(body) || _creditWords.hasMatch(body));
  if ((kind == ObservationKind.balance || kind == ObservationKind.other) && !modelOnly) {
    return ValidatedProposal(
        Observation(
            status: ObservationStatus.ignored, parser: parserId, kind: kind, reason: 'model: ${kind.name}'),
        const {},
        dropped);
  }

  // Amount: numeric part must appear verbatim and parse exactly.
  int? amount;
  final rawAmount = p.amount?.replaceFirst(_leadingPrefix, '');
  if (rawAmount != null && _amountShape.hasMatch(rawAmount)) {
    // Prefer the occurrence inside an "Rs.<n>" token, so a matching digit
    // run elsewhere (a reference, a date) is never mistaken for the amount.
    // An amount that does not parse (e.g. digits doubled past any real
    // amount) is no usable amount.
    final wanted = _minorOrNull(rawAmount);
    FieldSpan? span;
    if (wanted != null) {
      for (final t in tokenize(body)) {
        if (t.kind != TokenKind.amount) continue;
        final num = t.text.replaceFirst(_leadingPrefix, '');
        if (!_amountShape.hasMatch(num)) continue;
        if (_minorOrNull(num) == wanted) {
          span = FieldSpan(t.end - num.length, t.end);
          break;
        }
      }
      span ??= locate(rawAmount);
    }
    if (span != null && wanted! > 0) {
      amount = wanted;
      spans[Field.amount] = span;
    }
  }
  if (amount == null) {
    dropped.add('amount');
    return ValidatedProposal(review('model amount not verifiable', kind: kind), spans, dropped,
        amountRejected: modelKind == null);
  }

  // Direction: must be backed by a keyword in the message.
  Direction? dir;
  if (p.direction == 'debit' && _debitWords.hasMatch(body)) dir = Direction.debit;
  if (p.direction == 'credit' && _creditWords.hasMatch(body)) dir = Direction.credit;

  // Cross-check with the amounts actually written in the message.
  final allAmounts = RegExp('$amountPrefix\\s*($amountNumber)(?![0-9])')
      .allMatches(body)
      .map((m) => _minorOrNull(m.group(1)!))
      .whereType<int>()
      .toSet();
  if (allAmounts.isNotEmpty && !allAmounts.contains(amount)) {
    return ValidatedProposal(
        review('model amount disagrees with text', amount: amount, dir: dir, kind: kind),
        spans,
        dropped,
        amountRejected: modelKind == null);
  }

  if (modelDisputed) {
    return ValidatedProposal(
        review('model says ${p.kind}, text does not', amount: amount, dir: dir, kind: kind, checked: true), spans, dropped);
  }

  // Upcoming only from the weak signal (future words, no payment verb) while
  // the model says transaction: verb lists are narrow ("processed"), so a
  // person checks instead of it silently leaving review.
  if (kind == ObservationKind.upcoming && strongKind == null && modelKind == null) {
    return ValidatedProposal(
        review('not a completed transaction (upcoming)', amount: amount, dir: dir, kind: kind, checked: true),
        spans,
        dropped);
  }

  if (modelOnly) {
    return ValidatedProposal(
        review('model says ${p.kind}, text reads as a payment', amount: amount, dir: dir, kind: kind, checked: true),
        spans,
        dropped);
  }

  // A transaction needs a backed direction. A non-transaction keeps one only
  // if backed; its verified amount is enough to leave review (it is never
  // posted). A message with a payment verb is a transaction unless "not
  // completed" wording or the model says otherwise, so an unbacked model
  // direction there is a direction problem, not an upcoming item.
  if (kind == ObservationKind.transaction && dir == null) {
    dropped.add('direction');
    return ValidatedProposal(
        review('model direction not supported by text', amount: amount, checked: true), spans, dropped,
        directionMissing: p.direction != 'debit' && p.direction != 'credit');
  }

  // Optional fields: kept only if verbatim and well-formed.
  String? account;
  final accSpan = locate(p.account);
  final accDigits = p.account == null ? null : RegExp(r'(\d{4})$').firstMatch(p.account!);
  if (accSpan != null && accDigits != null && accountInContext(body, accSpan)) {
    account = accDigits.group(1);
    spans[Field.account] = accSpan;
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
    spans[Field.reference] = refSpan;
  } else if (p.reference != null) {
    dropped.add('reference');
  }

  String? counterparty;
  final cpSpan = locate(p.counterparty);
  if (cpSpan != null && p.counterparty!.length <= 80) {
    counterparty = p.counterparty;
    spans[Field.counterparty] = cpSpan;
  } else if (p.counterparty != null) {
    dropped.add('counterparty');
  }

  // Display name (display only, never matched on): grounded in the accepted
  // counterparty text, letters and digits compared.
  final name = p.merchantName;
  final merchant = name != null && counterparty != null && merchantGrounded(name, counterparty) ? name : null;
  if (name != null && merchant == null) dropped.add('merchant_name');

  // Category: display only, kept when it is one of the list.
  final category = readingCategories.contains(p.category) ? p.category : null;
  if (p.category != null && category == null) dropped.add('category');

  return ValidatedProposal(
    Observation(
      status: ObservationStatus.parsed,
      parser: parserId,
      kind: kind,
      amountChecked: true,
      amountMinor: amount,
      direction: dir,
      reason: kind == ObservationKind.transaction ? null : 'not a completed transaction (${kind.name})',
      accountLast4: account,
      reference: reference,
      counterparty: counterparty,
      merchantSuggestion: merchant,
      categorySuggestion: category,
    ),
    spans,
    dropped,
  );
}
