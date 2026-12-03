/// Which payees to suggest first when the user adds a payment by hand: the
/// ones they pay often and lately.
library;

import 'dart:math' as math;

import 'payment.dart';
import 'stats.dart';

/// Payments older than this many days (before `now`'s local date) do not
/// add to a payee's [PayeeRank.score].
const rankWindowDays = 90;

/// A payment this many days old counts half as much as one today.
const rankHalfLifeDays = 30;

/// One payee's place among the payees of a flow.
final class PayeeRank {
  const PayeeRank({required this.key, required this.name, required this.score, required this.lastAt});

  /// [Payment.payeeKey].
  final String key;

  /// The newest payment's [Payment.payee] (else [key]).
  final String name;

  /// Each payment in the last [rankWindowDays] days counts
  /// `0.5 ^ (age in days / rankHalfLifeDays)`: frequency, with recent
  /// payments counting more. 0 when none is in the window.
  final double score;

  /// When they were last paid.
  final DateTime lastAt;

  @override
  bool operator ==(Object o) =>
      o is PayeeRank && o.key == key && o.name == name && o.score == score && o.lastAt == lastAt;
  @override
  int get hashCode => Object.hash(key, name, score, lastAt);
  @override
  String toString() => 'PayeeRank($key, $name, $score, $lastAt)';
}

/// Every payee of [flow] in [payments] (those with a [Payment.payeeKey] not
/// in [exclude], such as payees the user hid), highest [PayeeRank.score]
/// first; ties (in practice payees outside the window, all 0) by the most
/// recently paid, then name, then key.
/// Payments after [now] are not counted. Independent of input order: scores
/// are summed oldest first ([byTime]).
List<PayeeRank> rankPayees(
  Iterable<Payment> payments, {
  required MoneyFlow flow,
  required DateTime now,
  Set<String> exclude = const {},
}) {
  final today = now.toLocal();
  final ps = [
    for (final p in payments)
      if (p.flow == flow && p.payeeKey != null && !exclude.contains(p.payeeKey) && !p.at.isAfter(today)) p,
  ]..sort(byTime);
  final score = <String, double>{};
  final last = <String, Payment>{};
  for (final p in ps) {
    final key = p.payeeKey!;
    final age = daysBetween(p.at, today);
    score[key] = (score[key] ?? 0) + (age < rankWindowDays ? math.pow(0.5, age / rankHalfLifeDays).toDouble() : 0);
    last[key] = p;
  }
  final out = [
    for (final MapEntry(:key, value: p) in last.entries)
      PayeeRank(key: key, name: p.payee ?? key, score: score[key]!, lastAt: p.at),
  ];
  out.sort((a, b) {
    var c = b.score.compareTo(a.score);
    if (c != 0) return c;
    c = b.lastAt.compareTo(a.lastAt);
    if (c != 0) return c;
    c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return c != 0 ? c : a.key.compareTo(b.key);
  });
  return out;
}
