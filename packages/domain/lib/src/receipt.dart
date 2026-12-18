/// A receipt's reading (F2, splitting a payment by its items): the lines a
/// reader found (the local model looking at the photo, or text recognition
/// with the model or a line parser), read strictly; the checks every
/// reading must pass before it can split anything (ADR-003: code validates,
/// the model never decides money); and the split of a balanced reading
/// between people by the items each had, the rest (tax, service, tip,
/// discount, rounding) in proportion to each person's items.
///
/// Every amount is in paise. Nothing here invents a line: a reading that
/// does not add up is reported line by line and never split.
library;

import 'dart:convert';

import 'allocation.dart';
import 'money.dart';

/// Rounding a check tolerates: one rupee (receipts round, readers drop a
/// paisa).
const receiptToleranceMinor = 100;

/// The most items a reading keeps (more is not a receipt to split by hand).
const receiptMaxItems = 100;

/// The longest name kept for an item or a charge.
const receiptMaxName = 80;

/// What an extra line on a receipt is.
enum ReceiptExtraKind {
  tax('Tax'),
  service('Service charge'),
  tip('Tip'),
  discount('Discount'),

  /// Delivery, packaging, round off and other charges.
  other('Charge');

  const ReceiptExtraKind(this.label);
  final String label;
}

/// One item: its name as printed, the quantity and unit price when printed,
/// and the line's amount.
final class ReceiptItem {
  const ReceiptItem({required this.name, required this.amountMinor, this.qtyMilli, this.unitMinor});

  final String name;

  /// The quantity in thousandths (2 → 2000, 0.5 kg → 500), when printed.
  final int? qtyMilli;

  /// The unit price, when printed.
  final int? unitMinor;
  final int amountMinor;

  /// The same item with a new name or amount. An amount typed by the owner
  /// that differs, or one they [confirmed] (a flagged line looked at and
  /// kept), drops the printed quantity and price: they no longer explain it.
  ReceiptItem edited({String? name, int? amountMinor, bool confirmed = false}) {
    final keep = !confirmed && (amountMinor == null || amountMinor == this.amountMinor);
    return ReceiptItem(
      name: name ?? this.name,
      amountMinor: amountMinor ?? this.amountMinor,
      qtyMilli: keep ? qtyMilli : null,
      unitMinor: keep ? unitMinor : null,
    );
  }

  Map<String, Object?> toJson() => {'name': name, 'amount': amountMinor, 'qty': ?qtyMilli, 'unit': ?unitMinor};

  static ReceiptItem? fromJson(Object? j) {
    if (j is! Map) return null;
    final (name, amount, qty, unit) = (j['name'], j['amount'], j['qty'], j['unit']);
    if (name is! String || amount is! int) return null;
    return ReceiptItem(
      name: name,
      amountMinor: amount,
      qtyMilli: qty is int ? qty : null,
      unitMinor: unit is int ? unit : null,
    );
  }

  @override
  bool operator ==(Object o) =>
      o is ReceiptItem && o.name == name && o.amountMinor == amountMinor && o.qtyMilli == qtyMilli && o.unitMinor == unitMinor;
  @override
  int get hashCode => Object.hash(name, amountMinor, qtyMilli, unitMinor);
  @override
  // Never the name: logs must not carry receipt content.
  String toString() => 'ReceiptItem(…)';
}

/// A tax, charge, tip or discount line. Signed: a discount is negative; a
/// round off may be either.
final class ReceiptExtra {
  const ReceiptExtra({required this.kind, required this.amountMinor, this.name = ''});
  final ReceiptExtraKind kind;
  final String name;
  final int amountMinor;

  String get label => name.trim().isEmpty ? kind.label : name;

  Map<String, Object?> toJson() => {'kind': kind.name, 'name': name, 'amount': amountMinor};

  static ReceiptExtra? fromJson(Object? j) {
    if (j is! Map) return null;
    final (kind, name, amount) = (j['kind'], j['name'], j['amount']);
    final k = kind is String ? ReceiptExtraKind.values.asNameMap()[kind] : null;
    if (k == null || amount is! int) return null;
    return ReceiptExtra(kind: k, name: name is String ? name : '', amountMinor: amount);
  }

  @override
  bool operator ==(Object o) => o is ReceiptExtra && o.kind == kind && o.name == name && o.amountMinor == amountMinor;
  @override
  int get hashCode => Object.hash(kind, name, amountMinor);
  @override
  String toString() => 'ReceiptExtra(${kind.name})';
}

/// What a receipt says: its items, its extra lines, and the subtotal and
/// total as printed (null: not printed, or not read). [currency] as written
/// (null: not said; rupees assumed).
final class ReceiptReading {
  const ReceiptReading({this.items = const [], this.extras = const [], this.subtotalMinor, this.totalMinor, this.currency});

  final List<ReceiptItem> items;
  final List<ReceiptExtra> extras;
  final int? subtotalMinor;
  final int? totalMinor;
  final String? currency;

  int get itemsMinor => items.fold(0, (a, i) => a + i.amountMinor);
  int get extrasMinor => extras.fold(0, (a, x) => a + x.amountMinor);

  /// Items and extras together: what the lines come to.
  int get linesMinor => itemsMinor + extrasMinor;

  /// Rupees: no currency said, or INR in any of its spellings.
  bool get inRupees {
    final c = currency?.trim().toLowerCase().replaceAll('.', '');
    return c == null ||
        c.isEmpty ||
        const {'inr', '₹', 'rs', 'rupees', 'rupee', 'indian rupee', 'indian rupees', 'inr ₹', '₹ inr'}.contains(c);
  }

  ReceiptReading copyWith({
    List<ReceiptItem>? items,
    List<ReceiptExtra>? extras,
    int? Function()? subtotalMinor,
    int? Function()? totalMinor,
    String? Function()? currency,
  }) => ReceiptReading(
    items: items ?? this.items,
    extras: extras ?? this.extras,
    subtotalMinor: subtotalMinor == null ? this.subtotalMinor : subtotalMinor(),
    totalMinor: totalMinor == null ? this.totalMinor : totalMinor(),
    currency: currency == null ? this.currency : currency(),
  );

  Map<String, Object?> toJson() => {
    'items': [for (final i in items) i.toJson()],
    'extras': [for (final x in extras) x.toJson()],
    'subtotal': ?subtotalMinor,
    'total': ?totalMinor,
    'currency': ?currency,
  };

  /// A saved reading ([toJson]); null when it is not one.
  static ReceiptReading? fromJson(Object? j) {
    if (j is! Map || j['items'] is! List) return null;
    final items = <ReceiptItem>[];
    for (final i in j['items'] as List) {
      items.add(ReceiptItem.fromJson(i) ?? (throw const FormatException('item')));
    }
    final extras = <ReceiptExtra>[];
    for (final x in (j['extras'] as List?) ?? const []) {
      extras.add(ReceiptExtra.fromJson(x) ?? (throw const FormatException('extra')));
    }
    final (subtotal, total, currency) = (j['subtotal'], j['total'], j['currency']);
    return ReceiptReading(
      items: items,
      extras: extras,
      subtotalMinor: subtotal is int ? subtotal : null,
      totalMinor: total is int ? total : null,
      currency: currency is String ? currency : null,
    );
  }

  @override
  bool operator ==(Object o) =>
      o is ReceiptReading &&
      _listEq(o.items, items) &&
      _listEq(o.extras, extras) &&
      o.subtotalMinor == subtotalMinor &&
      o.totalMinor == totalMinor &&
      o.currency == currency;
  @override
  int get hashCode => Object.hash(Object.hashAll(items), Object.hashAll(extras), subtotalMinor, totalMinor, currency);
  @override
  String toString() => 'ReceiptReading(${items.length} items, ${extras.length} extras)';
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// An amount as a reader wrote it, in paise: a number (1180, 1180.5) or
/// text ("1,180.00", "₹ 1,180", "Rs.1180", "-50", "(50.00)"). Null when it is
/// not an amount (empty, words, more than two decimals, out of range).
int? receiptAmount(Object? v) {
  // Guarded before multiplying: a huge int must not wrap into range.
  if (v is int) return v.abs() > maxAbsMinor ~/ 100 ? null : v * 100;
  if (v is double) {
    if (!v.isFinite) return null;
    final fixed = v.toStringAsFixed(2);
    // More than two decimals written is not an amount as printed.
    if ((v * 100 - double.parse(fixed) * 100).abs() > 1e-6) return null;
    return receiptAmount(fixed);
  }
  if (v is! String) return null;
  var s = v.trim();
  var negative = false;
  var bracketed = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    bracketed = true;
    s = s.substring(1, s.length - 1).trim();
  }
  // "₹1,180", "INR1180", "Rs.1180", "1180/-" (Indian receipts' "only").
  s = s.replaceAll(RegExp(r'/-$'), '');
  s = s.replaceAll(RegExp(r'(?:₹|INR|Rs\.?|[\s,])', caseSensitive: false), '');
  if (s.startsWith('-') || s.startsWith('−')) {
    negative = true;
    s = s.substring(1);
  }
  // "(50)" and "(-50)" are both taken off: the sign is said once.
  negative = negative || bracketed;
  final m = RegExp(r'^(\d{1,13})(?:\.(\d{1,2}))?$').firstMatch(s) ?? RegExp(r'^()\.(\d{1,2})$').firstMatch(s);
  if (m == null) return null;
  final whole = m.group(1)!.isEmpty ? 0 : int.parse(m.group(1)!);
  final minor = whole * 100 + int.parse((m.group(2) ?? '').padRight(2, '0'));
  return _inRange(negative ? -minor : minor);
}

/// Words a receipt prints for a charge it did not take ("Delivery FREE").
final _waived = RegExp(r'^\s*(free|waived|nil|n/?a)\s*$', caseSensitive: false);

/// A price as the model copied it from a receipt line: like [receiptAmount],
/// but a struck-through price printed before the one charged ("₹15 ₹10",
/// "350.00 300.00": app receipts show both) gives the last, the amount
/// charged; [receiptAmount] alone would join them ("₹1,510"). Only two or
/// more amounts each marked as money (a currency sign, or paise) count;
/// "1 180" stays one amount. What it picks is still checked against the
/// payment ([checkReceipt]), never trusted.
int? receiptCharged(Object? v) {
  if (v is String) {
    final marked = RegExp(r'(?:₹|INR|Rs\.?)\s*-?[\d,]+(?:\.\d{1,2})?|-?[\d,]+\.\d{1,2}', caseSensitive: false)
        .allMatches(v)
        .toList();
    if (marked.length >= 2 && v.replaceAll(RegExp(r'(?:₹|INR|Rs\.?|[\s\d,.\-])', caseSensitive: false), '').isEmpty) {
      return receiptAmount(marked.last.group(0));
    }
  }
  return receiptAmount(v);
}

int? _inRange(int minor) => minor.abs() > maxAbsMinor ? null : minor;

/// A quantity as written ("2", 2, "0.5", "1.250") in thousandths; null when
/// it is not one (zero or negative included).
int? receiptQuantity(Object? v) {
  final s = switch (v) {
    int i => '$i',
    double d when d.isFinite => d.toStringAsFixed(3),
    String s => s.trim(),
    _ => null,
  };
  if (s == null) return null;
  final m = RegExp(r'^(\d{1,6})(?:\.(\d{1,3}))?$').firstMatch(s);
  if (m == null) return null;
  final q = int.parse(m.group(1)!) * 1000 + int.parse((m.group(2) ?? '').padRight(3, '0'));
  return q > 0 ? q : null;
}

String _name(Object? v) {
  if (v is! String) return '';
  final s = v.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > receiptMaxName ? s.substring(0, receiptMaxName) : s;
}

/// The model's answer read strictly: a JSON object (fenced in ``` or not)
/// with `items` [{name, qty, unit_price, amount}], `subtotal`,
/// `tax_lines` [{name, amount}], `service_charge`, `tip`, `discount`,
/// `total` and `currency`, amounts as written. An item without a readable
/// amount makes the whole reading unusable (a line silently dropped would
/// split the bill wrongly); one without a name keeps an empty name. A
/// discount is taken off whatever sign it was written with. Null when the
/// answer is not such an object, has no items, or has too many. Never
/// throws.
ReceiptReading? readReceiptAnswer(String raw) {
  Object? j;
  try {
    var s = raw.trim();
    final fenced = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(s);
    if (fenced != null) s = fenced.group(1)!.trim();
    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    j = jsonDecode(s.substring(start, end + 1));
  } on FormatException {
    return null;
  }
  if (j is! Map) return null;
  final rawItems = j['items'];
  if (rawItems is! List || rawItems.isEmpty || rawItems.length > receiptMaxItems) return null;
  final items = <ReceiptItem>[];
  for (final i in rawItems) {
    if (i is! Map) return null;
    final amount = receiptCharged(i['amount']);
    if (amount == null) return null;
    items.add(
      ReceiptItem(
        name: _name(i['name']),
        amountMinor: amount,
        qtyMilli: receiptQuantity(i['qty']),
        unitMinor: receiptCharged(i['unit_price']),
      ),
    );
  }
  final extras = <ReceiptExtra>[];
  // An optional line: absent, null, empty, zero or waived ("FREE") is no
  // line; a value that is not an amount makes the reading unusable.
  bool add(ReceiptExtraKind kind, Object? v, {String name = '', bool takeOff = false}) {
    if (v == null || (v is String && (v.trim().isEmpty || _waived.hasMatch(v)))) return true;
    final a = receiptCharged(v);
    if (a == null) return false;
    if (a != 0) extras.add(ReceiptExtra(kind: kind, name: name, amountMinor: takeOff ? -a.abs() : a));
    return true;
  }

  final taxes = j['tax_lines'];
  if (taxes != null && taxes is! List) return null;
  for (final t in (taxes as List?) ?? const []) {
    if (t is! Map) return null;
    final name = _name(t['name']);
    final kind = RegExp(r'round', caseSensitive: false).hasMatch(name) ? ReceiptExtraKind.other : ReceiptExtraKind.tax;
    if (!add(kind, t['amount'], name: name)) return null;
  }
  if (!add(ReceiptExtraKind.service, j['service_charge'])) return null;
  if (!add(ReceiptExtraKind.tip, j['tip'])) return null;
  if (!add(ReceiptExtraKind.discount, j['discount'], takeOff: true)) return null;
  final subtotal = j['subtotal'];
  final total = j['total'];
  final s = subtotal == null ? null : receiptCharged(subtotal);
  final t = total == null ? null : receiptCharged(total);
  if ((subtotal != null && subtotal != '' && s == null) || (total != null && total != '' && t == null)) return null;
  final currency = j['currency'];
  return ReceiptReading(
    items: items,
    extras: extras,
    subtotalMinor: s,
    totalMinor: t,
    currency: currency is String && currency.trim().isNotEmpty ? currency.trim() : null,
  );
}

/// What does not add up in a reading. [item]: the item's index for
/// [ReceiptIssueKind.itemMath] and [ReceiptIssueKind.badItem].
enum ReceiptIssueKind {
  /// No items read.
  noItems,

  /// An item's amount is negative.
  badItem,

  /// Quantity × unit price is not the item's amount.
  itemMath,

  /// The items do not come to the printed subtotal.
  subtotal,

  /// The items and extras do not come to the printed total.
  total,

  /// The receipt's total (printed, or what its lines come to) is not the
  /// payment's amount.
  payment,

  /// Not in rupees.
  currency,
}

final class ReceiptIssue {
  const ReceiptIssue(this.kind, {this.item, this.expectedMinor, this.foundMinor});
  final ReceiptIssueKind kind;
  final int? item;

  /// What the line should have come to, and what it says.
  final int? expectedMinor;
  final int? foundMinor;

  @override
  bool operator ==(Object o) =>
      o is ReceiptIssue && o.kind == kind && o.item == item && o.expectedMinor == expectedMinor && o.foundMinor == foundMinor;
  @override
  int get hashCode => Object.hash(kind, item, expectedMinor, foundMinor);
  @override
  String toString() => 'ReceiptIssue(${kind.name}, item: $item)';
}

/// A reading checked against the payment it is for.
final class ReceiptCheck {
  const ReceiptCheck({required this.issues, required this.paymentMinor, required this.linesMinor});
  final List<ReceiptIssue> issues;
  final int paymentMinor;

  /// What the items and extras come to.
  final int linesMinor;

  /// Everything adds up (within a rupee): it can be split.
  bool get balanced => issues.isEmpty;

  /// What the payment has beyond the lines (a rounding of at most a rupee
  /// when balanced), shared in proportion with the extras.
  int get roundingMinor => paymentMinor - linesMinor;

  /// The issues about item [index].
  Iterable<ReceiptIssue> about(int index) => issues.where((i) => i.item == index);
  bool has(ReceiptIssueKind kind) => issues.any((i) => i.kind == kind);
}

/// Checks [r] against a payment of [paymentMinor] (ADR-003):
/// - at least one item, none negative;
/// - each item's quantity × unit price is its amount, when both are
///   printed (within a rupee);
/// - the items come to the printed subtotal (within a rupee);
/// - items and extras come to the printed total (within a rupee);
/// - the receipt's total (printed, else its lines) is the payment, and so
///   are its lines (within a rupee; the difference is shared in
///   proportion);
/// - in rupees.
ReceiptCheck checkReceipt(ReceiptReading r, int paymentMinor) {
  final issues = <ReceiptIssue>[];
  if (!r.inRupees) issues.add(const ReceiptIssue(ReceiptIssueKind.currency));
  if (r.items.isEmpty) issues.add(const ReceiptIssue(ReceiptIssueKind.noItems));
  for (final (i, item) in r.items.indexed) {
    if (item.amountMinor < 0) {
      issues.add(ReceiptIssue(ReceiptIssueKind.badItem, item: i, foundMinor: item.amountMinor));
      continue;
    }
    if ((item.qtyMilli, item.unitMinor) case (final q?, final u?)) {
      // Exact in paise: qty in thousandths, rounded half up.
      final expected = (q * u + 500) ~/ 1000;
      if ((expected - item.amountMinor).abs() > receiptToleranceMinor) {
        issues.add(ReceiptIssue(ReceiptIssueKind.itemMath, item: i, expectedMinor: expected, foundMinor: item.amountMinor));
      }
    }
  }
  final items = r.itemsMinor;
  final lines = r.linesMinor;
  if (r.subtotalMinor case final s? when (s - items).abs() > receiptToleranceMinor) {
    issues.add(ReceiptIssue(ReceiptIssueKind.subtotal, expectedMinor: s, foundMinor: items));
  }
  if (r.totalMinor case final t? when (t - lines).abs() > receiptToleranceMinor) {
    issues.add(ReceiptIssue(ReceiptIssueKind.total, expectedMinor: t, foundMinor: lines));
  }
  final stated = r.totalMinor ?? lines;
  if ((stated - paymentMinor).abs() > receiptToleranceMinor) {
    issues.add(ReceiptIssue(ReceiptIssueKind.payment, expectedMinor: paymentMinor, foundMinor: stated));
  } else if ((lines - paymentMinor).abs() > receiptToleranceMinor && !issues.any((i) => i.kind == ReceiptIssueKind.total)) {
    // The printed total is near both, but the lines and the payment are
    // more than a rupee apart.
    issues.add(ReceiptIssue(ReceiptIssueKind.payment, expectedMinor: paymentMinor, foundMinor: lines));
  }
  return ReceiptCheck(issues: issues, paymentMinor: paymentMinor, linesMinor: lines);
}

/// Who had what, and what each pays: [byPerson] in [participants] order,
/// summing exactly to the payment; [itemsByPerson] their items alone.
final class ItemShares {
  const ItemShares(this.byPerson, this.itemsByPerson);
  final Map<String, int> byPerson;
  final Map<String, int> itemsByPerson;
}

/// Why a balanced reading cannot be split as assigned.
class ItemSplitRefused implements Exception {
  const ItemSplitRefused(this.message);
  final String message;
  @override
  String toString() => 'ItemSplitRefused($message)';
}

/// Splits a payment of [paymentMinor] by the items of [r]: item i goes to
/// [assigned][i] (participant keys, equal parts between several), and
/// every extra and the rounding in proportion to each person's items, so
/// each person's exact part is `payment × their items ÷ all items`. The
/// owner, [participants].first, paid: every other person pays the floor of
/// their exact part and the owner the rest (the manual-split rule: the
/// owner never asks anyone for a rounding paisa). The parts add up to the
/// payment exactly. Throws [ItemSplitRefused] when the reading is not
/// balanced ([checkReceipt]), an item has nobody, or a part would be
/// negative.
ItemShares splitByItems(
  ReceiptReading r,
  int paymentMinor, {
  required List<String> participants,
  required List<Set<String>> assigned,
}) {
  final check = checkReceipt(r, paymentMinor);
  if (!check.balanced) throw const ItemSplitRefused('the receipt does not add up');
  if (participants.isEmpty || participants.toSet().length != participants.length) {
    throw const ItemSplitRefused('participants');
  }
  if (assigned.length != r.items.length) throw const ItemSplitRefused('every item needs someone');
  for (final (i, who) in assigned.indexed) {
    if (who.isEmpty) throw ItemSplitRefused('item $i has nobody');
    if (!who.every(participants.contains)) throw ItemSplitRefused('item $i: unknown person');
  }
  final itemsSum = r.itemsMinor;
  if (itemsSum <= 0) throw const ItemSplitRefused('the items come to nothing');
  // Each person's items exactly, as a fraction over the lcm of the item
  // group sizes: itemsTimesL[p] / l.
  var l = BigInt.one;
  for (final a in assigned) {
    final n = BigInt.from(a.length);
    l = l * n ~/ l.gcd(n);
  }
  final itemsTimesL = {for (final p in participants) p: BigInt.zero};
  for (final (i, item) in r.items.indexed) {
    final each = BigInt.from(item.amountMinor) * l ~/ BigInt.from(assigned[i].length);
    for (final p in assigned[i]) {
      itemsTimesL[p] = itemsTimesL[p]! + each;
    }
  }
  final owner = participants.first;
  final payment = BigInt.from(paymentMinor);
  final total = BigInt.from(itemsSum) * l;
  final by = <String, int>{};
  final items = <String, int>{};
  var others = 0;
  var othersItems = 0;
  for (final p in participants.skip(1)) {
    // Floors: the owner gets what is left.
    by[p] = (payment * itemsTimesL[p]! ~/ total).toInt();
    items[p] = (itemsTimesL[p]! ~/ l).toInt();
    others += by[p]!;
    othersItems += items[p]!;
  }
  final ownerPart = paymentMinor - others;
  if (ownerPart < 0 || by.values.any((v) => v < 0)) throw const ItemSplitRefused('a part would be negative');
  return ItemShares(
    {owner: ownerPart, for (final p in participants.skip(1)) p: by[p]!},
    {owner: itemsSum - othersItems, for (final p in participants.skip(1)) p: items[p]!},
  );
}

/// Equal parts of [amountMinor] between [n] (the remainder paise to the
/// first ones), for showing what an item costs each.
List<int> itemParts(int amountMinor, int n) => n <= 0 ? const [] : allocateEqually(amountMinor, n);

/// A receipt's recognised text read line by line, without the model (text
/// recognition only, no model installed): a line ending in an amount is an
/// item until the subtotal or total, or an extra by its words (GST, CGST,
/// SGST, VAT, tax; service charge; tip; discount, savings; round off;
/// delivery, packing); payment and change lines (cash, card, UPI, paid,
/// change, balance, tendered) are skipped. "2 x 120.00 240.00" and
/// "Name 2 120.00 240.00" give a quantity and a unit price. Null when no
/// item is found.
ReceiptReading? parseReceiptText(String text) {
  final amountAtEnd = RegExp(r'(-|−)?(?:₹|Rs\.?|INR)?\s*(\d{1,3}(?:,\d{2,3})+|\d+)(?:\.(\d{1,2}))?\s*$', caseSensitive: false);
  final items = <ReceiptItem>[];
  final extras = <ReceiptExtra>[];
  int? subtotal;
  int? total;
  var afterItems = false;
  for (final rawLine in const LineSplitter().convert(text)) {
    final line = rawLine.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.isEmpty) continue;
    final m = amountAtEnd.firstMatch(line);
    if (m == null) continue;
    final amount = receiptAmount('${m.group(1) ?? ''}${m.group(2)}${m.group(3) == null ? '' : '.${m.group(3)}'}');
    if (amount == null) continue;
    var head = line.substring(0, m.start).trim();
    final words = head.toLowerCase();
    if (!RegExp('[a-z]').hasMatch(words)) continue;
    bool says(String pattern) => RegExp(pattern).hasMatch(words);
    if (says(r'\b(cash|card|upi|paid|change|balance|tender|tendered|visa|mastercard|rupay|gstin|phone|tel|bill no|invoice|date|time|table|token|order no)\b')) {
      continue;
    }
    if (says(r'\b(sub ?total|item ?total|total before|taxable)\b')) {
      subtotal = amount;
      afterItems = true;
    } else if (says(r'\b(round(ed)? ?off|rounding)\b')) {
      extras.add(ReceiptExtra(kind: ReceiptExtraKind.other, name: _name(head), amountMinor: amount));
      afterItems = true;
    } else if (says(r'\b(grand total|net total|net amount|total amount|amount payable|bill amount|total)\b')) {
      total = amount;
      afterItems = true;
    } else if (says(r'\b(c ?gst|s ?gst|i ?gst|u ?gst|gst|vat|tax|cess)\b')) {
      extras.add(ReceiptExtra(kind: ReceiptExtraKind.tax, name: _name(head), amountMinor: amount.abs()));
      afterItems = true;
    } else if (says(r'\b(service charge|service chg|svc)\b')) {
      extras.add(ReceiptExtra(kind: ReceiptExtraKind.service, name: _name(head), amountMinor: amount.abs()));
      afterItems = true;
    } else if (says(r'\b(tip|gratuity)\b')) {
      extras.add(ReceiptExtra(kind: ReceiptExtraKind.tip, name: _name(head), amountMinor: amount.abs()));
      afterItems = true;
    } else if (says(r'\b(discount|disc|savings|you saved|offer|coupon|promo)\b')) {
      extras.add(ReceiptExtra(kind: ReceiptExtraKind.discount, name: _name(head), amountMinor: -amount.abs()));
      afterItems = true;
    } else if (says(r'\b(delivery|packing|packaging|platform fee|convenience)\b')) {
      extras.add(ReceiptExtra(kind: ReceiptExtraKind.other, name: _name(head), amountMinor: amount.abs()));
      afterItems = true;
    } else if (!afterItems && items.length < receiptMaxItems) {
      int? qty;
      int? unit;
      // "Name 2 x 120.00" or "Name 2 120.00" before the amount.
      final qu = RegExp(r'(\d{1,4}(?:\.\d{1,3})?)\s*(?:x|×|\*)?\s*(\d+(?:\.\d{1,2})?)\s*$', caseSensitive: false).firstMatch(head);
      if (qu != null && RegExp('[a-z]', caseSensitive: false).hasMatch(head.substring(0, qu.start))) {
        final q = receiptQuantity(qu.group(1));
        final u = receiptAmount(qu.group(2));
        if (q != null && u != null) {
          (qty, unit) = (q, u);
          head = head.substring(0, qu.start).trim();
        }
      }
      items.add(ReceiptItem(name: _name(head), amountMinor: amount, qtyMilli: qty, unitMinor: unit));
    }
  }
  if (items.isEmpty) return null;
  return ReceiptReading(items: items, extras: extras, subtotalMinor: subtotal, totalMinor: total);
}
