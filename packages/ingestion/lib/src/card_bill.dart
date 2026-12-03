/// Card bills (T11): a credit card's statement or bill-due message read by
/// code, and a payment message that says it pays a card's bill.
///
/// ADR-003: the model reads every money message and leads on what it is (a
/// bill is "upcoming", or a statement); code reads and checks the money
/// fields and the date. The prompt is at its length cap
/// (`smsExtractPromptMaxChars`), so the due date and the minimum are read
/// here, never asked of the model: every value is verbatim in the message,
/// next to its label, and the due date is a date in the message on or after
/// the day the message came and at most [billDueWithin] later. The model's
/// kind and amount are cross-checked ([cardBillReading]): it must call the
/// message a non-transaction, and an amount it gives must be the bill's
/// total or minimum.
library;

import 'package:money_domain/money_domain.dart';

import 'observation.dart';
import 'proposal.dart';
import 'region.dart';
import 'template.dart';

/// A due date further than this after the message is not a bill's.
const billDueWithin = Duration(days: 60);

/// A credit card bill: the card, what is due, and by when.
final class CardBill {
  const CardBill({
    required this.card,
    required this.totalMinor,
    this.minimumMinor,
    required this.dueOn,
    this.checked = true,
  });

  /// The card's last four digits, as the message names it.
  final String card;
  final int totalMinor;

  /// The minimum due, when the message gives one (never above the total).
  final int? minimumMinor;

  /// The due date (a local calendar day, midnight).
  final DateTime dueOn;

  /// The model agreed it is a bill. False: read by code alone, because the
  /// model's answer was unusable or there is none yet (provisional; T11
  /// review M3). Stored as `"unchecked": true`, only when false.
  final bool checked;

  /// `2026-12-15`.
  String get dueKey => dayKeyOf(dueOn);

  Map<String, Object?> toJson() => {
    'card': card,
    'total': totalMinor,
    'min': ?minimumMinor,
    'due': dueKey,
    if (!checked) 'unchecked': true,
  };

  /// Null when [j] is not a bill this build reads.
  static CardBill? fromJson(Object? j) {
    if (j case {'card': final String card, 'total': final int total, 'due': final String due}) {
      final day = dayOfKey(due);
      final min = j['min'];
      if (day == null || total <= 0) return null;
      return CardBill(
        card: card,
        totalMinor: total,
        minimumMinor: min is int ? min : null,
        dueOn: day,
        checked: j['unchecked'] != true,
      );
    }
    return null;
  }

  @override
  bool operator ==(Object o) =>
      o is CardBill &&
      o.card == card &&
      o.totalMinor == totalMinor &&
      o.minimumMinor == minimumMinor &&
      o.dueOn == dueOn &&
      o.checked == checked;
  @override
  int get hashCode => Object.hash(card, totalMinor, minimumMinor, dueOn, checked);
  @override
  String toString() => 'CardBill(••$card, $totalMinor, min $minimumMinor, due $dueKey)';
}

/// A payment message says it pays a credit card's bill: from the bank ("…
/// towards Credit Card XX1234 payment") or on the card ("Payment … received
/// towards your Credit Card"). [card] is the card's last four digits when
/// the text names them.
final class CardPayment {
  const CardPayment({this.card});
  final String? card;

  Map<String, Object?> toJson() => {'card': ?card};

  static CardPayment? fromJson(Object? j) => j is Map ? CardPayment(card: j['card'] is String ? j['card'] as String : null) : null;

  @override
  bool operator ==(Object o) => o is CardPayment && o.card == card;
  @override
  int get hashCode => card.hashCode;
}

/// `2026-12-05` for [d]'s calendar day.
String dayKeyOf(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The day a [dayKeyOf] key names (local midnight), or null.
DateTime? dayOfKey(String key) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(key);
  if (m == null) return null;
  return _date(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
}

/// The card bill in [body], read by code, or null when it is not one: a
/// card number after card wording, a total after a total label ("Total
/// amount due Rs.12,340.00"), an optional minimum after a minimum label
/// (at most the total), and one due date on or after [sentAt]'s day and
/// within [billDueWithin] (a date after due wording wins when there are
/// several). Every amount is an amount token of the message.
CardBill? readCardBill(String body, {required DateTime sentAt, Region? region}) {
  final r = region ?? india;
  final x = _regExps(r);
  final card = _cardIn(body);
  if (card == null) return null;

  final amounts = [
    for (final t in tokenize(body))
      if (t.kind == TokenKind.amount)
        if (_minor(t.text.replaceFirst(_prefix(r), '')) case final v?) (t.start, t.end, v),
  ];
  if (amounts.isEmpty) return null;

  /// The amount right after each match of [labels] (within 25 characters,
  /// no other number between), outside [skip].
  List<(int, int, int)> after(List<RegExp> labels, {List<(int, int)> skip = const []}) {
    final out = <(int, int, int)>[];
    for (final l in labels) {
      for (final m in l.allMatches(body)) {
        if (skip.any((s) => m.start < s.$2 && m.end > s.$1)) continue;
        for (final a in amounts) {
          if (a.$1 < m.end) continue;
          final gap = body.substring(m.end, a.$1);
          if (gap.length <= 25 && !gap.contains(RegExp(r'[0-9]'))) out.add(a);
          break;
        }
      }
    }
    return out;
  }

  final minLabels = [for (final l in x.minimum) ...l.allMatches(body).map((m) => (m.start, m.end))];
  final minimums = {for (final a in after(x.minimum)) a.$3};
  final minAt = {for (final a in after(x.minimum)) a.$1};
  final totals = {
    for (final a in after(x.total, skip: minLabels))
      if (!minAt.contains(a.$1)) a.$3,
  };
  if (totals.length != 1 || minimums.length > 1) return null;
  final total = totals.single;
  final minimum = minimums.firstOrNull;
  if (total <= 0 || (minimum != null && (minimum <= 0 || minimum > total))) return null;

  final due = _dueDate(body, sentAt, x.due);
  if (due == null) return null;
  return CardBill(card: card, totalMinor: total, minimumMinor: minimum, dueOn: due);
}

/// [body] says it pays a credit card's bill ([Region.cardPaymentPhrases],
/// and none of [Region.notCardPaymentPhrases]): the card named after card
/// wording, if any. Read by code from the text, like `mandateIn`.
CardPayment? cardPaymentIn(String body, {Region? region}) {
  final x = _regExps(region ?? india);
  if (!x.payment.any((p) => p.hasMatch(body)) || x.notPayment.any((p) => p.hasMatch(body))) return null;
  return CardPayment(card: _cardIn(body));
}

/// [reading], the reading of [body] that the model's answer [ai] gave, as
/// a card bill when code reads one in [body] ([readCardBill]) and the model
/// agrees: it calls the message upcoming or a statement ("balance"), and
/// the amount it gave, if any, is the bill's total or minimum. The bill's
/// reading is a checked upcoming item for the total, with the card as its
/// account and [CardBill] attached; never a payment. Null when there is no
/// bill or the model disagrees (then [reading] stands).
///
/// With no usable model answer ([ai] null, or no kind: garbled, or not
/// read yet), code's bill stands as a provisional one ([CardBill.checked]
/// false) unless [reading] is a payment; an answer that says anything else
/// (a transaction, failed, other) still hides it (T11 review M3).
Observation? cardBillReading(Observation reading, String body, FieldProposal? ai, {required DateTime sentAt}) {
  final agreed = ai?.kind != null;
  if (agreed) {
    if (ai!.kind != 'upcoming' && ai.kind != 'balance') return null;
    if (reading.kind != ObservationKind.upcoming && reading.kind != ObservationKind.balance) return null;
  } else if (reading.movesMoney) {
    return null;
  }
  final read = readCardBill(body, sentAt: sentAt);
  if (read == null) return null;
  final bill = agreed
      ? read
      : CardBill(
          card: read.card,
          totalMinor: read.totalMinor,
          minimumMinor: read.minimumMinor,
          dueOn: read.dueOn,
          checked: false,
        );
  final said = ai?.amount;
  if (agreed && said != null) {
    final v = _minor(said.replaceFirst(_prefix(india), ''));
    if (v != bill.totalMinor && v != bill.minimumMinor) return null;
  }
  return Observation(
    status: ObservationStatus.parsed,
    parser: reading.parser,
    kind: ObservationKind.upcoming,
    amountMinor: bill.totalMinor,
    amountChecked: true,
    accountLast4: bill.card,
    counterparty: reading.counterparty,
    merchantSuggestion: reading.merchantSuggestion,
    categorySuggestion: reading.categorySuggestion ?? 'bills',
    reason: 'not a completed transaction (upcoming)',
    occurredAt: reading.occurredAt,
    institutionId: reading.institutionId,
    source: reading.source,
    bill: bill,
  );
}

// --- reading the text ----------------------------------------------------------

final class _RegExps {
  _RegExps(Region r)
    : total = _all(r.billTotalPhrases),
      minimum = _all(r.billMinimumPhrases),
      due = _all(r.billDuePhrases),
      payment = _all(r.cardPaymentPhrases),
      notPayment = _all(r.notCardPaymentPhrases);
  final List<RegExp> total, minimum, due, payment, notPayment;
  static List<RegExp> _all(List<String> ps) => [for (final p in ps) RegExp(p, caseSensitive: false)];
}

final _cache = Expando<_RegExps>('card bill phrases');
_RegExps _regExps(Region r) => _cache[r] ??= _RegExps(r);

RegExp _prefix(Region r) => _prefixes[r] ??= RegExp('^${r.amountPrefix}\\s*');
final _prefixes = Expando<RegExp>('amount prefix');

/// Card wording, then the card's digits ("Card XX2391", "card ending 2391",
/// "Card no. XXXX2391", "Card XX 2391", "Card 4XXX XXXX XXXX 2391", "Card
/// Account 4xxx2391", an Amex-like 5-digit ending): the last four.
final _card = RegExp(
  r'\bcard\b(?:\s*(?:no\.?|number|member|account|a/c))?(?:\s*(?:ending|ending with|ending in))?\s*[:.]?\s*'
  r'(?:\d{0,6}[x*]+[\s-]?)*\d?(\d{4})(?![0-9])',
  caseSensitive: false,
);

String? _cardIn(String body) {
  final cards = {for (final m in _card.allMatches(body)) m.group(1)!};
  return cards.length == 1 ? cards.single : null;
}

int? _minor(String text) {
  try {
    final v = Money.parse(text, india.currency).minor;
    return v > 0 ? v : null;
  } on FormatException {
    return null;
  } on AmountOutOfRange {
    return null;
  }
}

const _monthNames = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
const _mon = r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?';

/// Month names a year-less date may use (whole words only: "15 declined"
/// is no date).
const _monWord =
    r'(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec|january|february|march|april|june|july|august|'
    r'september|october|november|december)\.?';

/// Each pattern reads a date from a match; a year-less one ("15 Dec",
/// "15/12") is its next occurrence on or after `from` (the message's day).
final _datePatterns = <(RegExp, DateTime? Function(Match, DateTime))>[
  // 2026-12-15
  (RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b'), (m, _) => _date(_int(m, 1), _int(m, 2), _int(m, 3))),
  // 15-12-2026, 15/12/26, 15.12.26
  (
    RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})\b'),
    (m, _) => _date(_year(m.group(3)!), _int(m, 2), _int(m, 1)),
  ),
  // 15-Dec-26, 15 Dec 2026, 15th December, 2026, 15DEC26
  (
    RegExp('\\b(\\d{1,2})(?:st|nd|rd|th)?[-/ ]?$_mon[-/ ,]*(\\d{4}|\\d{2})\\b', caseSensitive: false),
    (m, _) => _date(_year(m.group(3)!), _month(m.group(2)!), _int(m, 1)),
  ),
  // Dec 15, 2026
  (
    RegExp('\\b$_mon\\s+(\\d{1,2})(?:st|nd|rd|th)?,?\\s+(\\d{4})\\b', caseSensitive: false),
    (m, _) => _date(_int(m, 3), _month(m.group(1)!), _int(m, 2)),
  ),
  // 15 Dec, 15th December, 15-Dec (no year)
  (
    RegExp('\\b(\\d{1,2})(?:st|nd|rd|th)?[- ]?$_monWord(?![a-z0-9])', caseSensitive: false),
    (m, from) => _next(from, _month(m.group(2)!), _int(m, 1)),
  ),
  // Dec 15 (no year)
  (
    RegExp('\\b$_monWord\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b(?![,.]?\\s*\\d)', caseSensitive: false),
    (m, from) => _next(from, _month(m.group(1)!), _int(m, 2)),
  ),
  // 15/12, 15-12 (no year; never part of a longer number or date)
  (
    RegExp(r'(?<![0-9.,/-])\b(\d{1,2})[-/](\d{1,2})\b(?![0-9,/-]|\.\d)'),
    (m, from) => _next(from, _int(m, 2), _int(m, 1)),
  ),
];

/// The day [m]-[d] on or after [from] (this year or next), or null.
DateTime? _next(DateTime from, int m, int d) {
  final x = _date(from.year, m, d);
  if (x == null) return m == 2 && d == 29 ? _date(from.year + 1, m, d) : null;
  return x.isBefore(from) ? _date(from.year + 1, m, d) : x;
}

int _int(Match m, int g) => int.parse(m.group(g)!);
int _year(String y) => y.length == 2 ? 2000 + int.parse(y) : int.parse(y);
int _month(String name) => _monthNames.indexOf(name.substring(0, 3).toLowerCase()) + 1;

/// The date, or null when it is not a real one (31-02, month 13).
DateTime? _date(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final x = DateTime(y, m, d);
  return x.year == y && x.month == m && x.day == d ? x : null;
}

/// The one due date in [body]: dates on or after [sentAt]'s day and at most
/// [billDueWithin] later; when they differ, the one nearest after due
/// wording ([dueWords], within 40 characters before the date, no digit
/// between); null unless exactly one date is left.
DateTime? _dueDate(String body, DateTime sentAt, List<RegExp> dueWords) {
  final local = sentAt.toLocal();
  final from = DateTime(local.year, local.month, local.day);
  final until = DateTime(from.year, from.month, from.day + billDueWithin.inDays);
  // Each date, and how far after due wording it is (null: none before it).
  final found = <(DateTime, int?)>[];
  final taken = <(int, int)>[];
  for (final (re, read) in _datePatterns) {
    for (final m in re.allMatches(body)) {
      if (taken.any((t) => m.start < t.$2 && m.end > t.$1)) continue;
      taken.add((m.start, m.end));
      final d = read(m, from);
      if (d == null || d.isBefore(from) || d.isAfter(until)) continue;
      final start = m.start < 40 ? 0 : m.start - 40;
      final before = body.substring(start, m.start);
      int? gap;
      for (final w in dueWords) {
        for (final x in w.allMatches(before)) {
          // "Total Amt Due Rs.12,340 for 25-11-26" labels the amount, not
          // the date: nothing numeric may stand between.
          if (before.substring(x.end).contains(RegExp('[0-9]'))) continue;
          final g = before.length - x.end;
          if (gap == null || g < gap) gap = g;
        }
      }
      found.add((d, gap));
    }
  }
  final all = {for (final f in found) f.$1};
  if (all.length == 1) return all.single;
  final labelled = [
    for (final f in found)
      if (f.$2 != null) f,
  ]..sort((a, b) => a.$2!.compareTo(b.$2!));
  if (labelled.isEmpty) return null;
  final nearest = labelled.first;
  // Two different dates equally near due wording: unclear.
  if (labelled.any((f) => f.$1 != nearest.$1 && f.$2 == nearest.$2)) return null;
  return nearest.$1;
}
