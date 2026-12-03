/// Placeholder parser for the P0 capture spike.
///
/// Deliberately conservative: it extracts only what it can find without
/// ambiguity and sends everything else to review. Bank-specific rule parsers
/// built from the fixture corpus replace it in P1.
library;

import 'package:money_domain/money_domain.dart';

import 'direction_words.dart';
import 'observation.dart';
import 'region.dart';
import 'template.dart' show amountNumber, amountPrefix;

const genericParserId = 'generic-v0';

final _otp = RegExp(
    r'\b(otp|one[\s-]?time[\s-]?password|verification code|do not share)\b',
    caseSensitive: false);

final _amount = RegExp('$amountPrefix\\s*($amountNumber)(?![0-9])',
    caseSensitive: false);

final _malformedAmount = RegExp(
    '$amountPrefix\\s*[0-9][0-9,]*\\.[0-9]{3,}', caseSensitive: false);

final _debit = debitEvidence;
final _credit = creditEvidence;

final _account = RegExp(
    r'(?:a/?c|acct|account|card)(?:\s*(?:no\.?|number|ending(?:\s+with)?))?'
    r'\s*[:.]?\s*(?:[x*]+)?(\d{4})\b',
    caseSensitive: false);

final _reference = RegExp(
    r'(?:upi(?:\s*ref(?:erence)?)?|ref(?:erence)?(?:\s*no)?|rrn|txn(?:\s*id)?)'
    r'[\s:#.\-]*(?:no\.?\s*)?(\d{9,16})',
    caseSensitive: false);

RegExp _party(String keywords) => RegExp(
    '(?:$keywords)\\s+'
    r'([A-Za-z0-9@._\-]+(?:\s+[A-Z][A-Za-z0-9&._\-]*){0,3})',
    caseSensitive: false);

// Payee for debits, payer for credits. "From Bank A/C" style phrases name
// the user's own account, so "from" is only used for credits.
final _payee = _party(r'\bto\b|\bat\b|\bvpa\b');
final _payer = _party(r'\bfrom\b|\bby\b|\bvpa\b');

Observation parseGenericSms(String body) {
  // [checked]: the message has this one amount (not the first of several).
  Observation review(String reason,
          {int? amount,
          Direction? dir,
          ObservationKind kind = ObservationKind.transaction,
          bool checked = false}) =>
      Observation(
        status: ObservationStatus.needsReview,
        parser: genericParserId,
        kind: kind,
        amountMinor: amount,
        direction: dir,
        reason: reason,
        amountChecked: checked,
      );

  if (_otp.hasMatch(body)) {
    return const Observation(
        status: ObservationStatus.ignored,
        parser: genericParserId,
        kind: ObservationKind.other,
        reason: 'otp');
  }

  if (_malformedAmount.hasMatch(body)) return review('malformed amount');

  final amounts = _amount.allMatches(body).toList();
  if (amounts.isEmpty) {
    return const Observation(
        status: ObservationStatus.ignored,
        parser: genericParserId,
        kind: ObservationKind.other,
        reason: 'no amount');
  }

  // Provisional reading: the kind comes from the text, but only a validated
  // model reading takes a not-completed message out of review.
  final notPosted = textKind(body);
  if (notPosted != null) {
    return review('not a completed transaction', kind: notPosted);
  }

  final isDebit = _debit.hasMatch(body);
  final isCredit = _credit.hasMatch(body);
  final Direction? dir = isDebit == isCredit
      ? null
      : (isDebit ? Direction.debit : Direction.credit);

  int amount;
  try {
    amount = Money.parse(amounts.first.group(1)!, india.currency).minor;
  } on FormatException {
    return review('amount not parseable', dir: dir);
  } on AmountOutOfRange {
    return review('amount not parseable', dir: dir);
  }
  if (amount <= 0) return review('non-positive amount', dir: dir);

  // Several amounts (e.g. "Rs 500 debited ... Avl bal Rs 12,000") are common;
  // without a bank-specific rule we cannot be sure the first is the
  // transaction amount, so ask.
  if (amounts.length > 1) {
    return review('multiple amounts', amount: amount, dir: dir);
  }
  if (dir == null) return review('direction unclear', amount: amount, checked: true);

  return Observation(
    status: ObservationStatus.parsed,
    parser: genericParserId,
    amountChecked: true,
    amountMinor: amount,
    direction: dir,
    accountLast4: _account.firstMatch(body)?.group(1),
    reference: _reference.firstMatch(body)?.group(1),
    counterparty: (dir == Direction.debit ? _payee : _payer)
        .firstMatch(body)
        ?.group(1)
        ?.trim(),
  );
}
