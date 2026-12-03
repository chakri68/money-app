/// What a payee's payments say about them: how many, first and last, the
/// usual amount. Payee memory (F2) stores only what the user chose; these
/// facts come from history, here.
library;

import 'payment.dart';
import 'stats.dart';

/// One payee's payments in one flow.
final class PayeeFacts {
  const PayeeFacts({
    required this.count,
    required this.firstAt,
    required this.lastAt,
    required this.usualMinor,
    required this.lastMinor,
  });

  final int count;
  final DateTime firstAt;
  final DateTime lastAt;

  /// The median amount.
  final int usualMinor;

  /// The newest payment's amount.
  final int lastMinor;

  @override
  bool operator ==(Object o) =>
      o is PayeeFacts &&
      o.count == count &&
      o.firstAt == firstAt &&
      o.lastAt == lastAt &&
      o.usualMinor == usualMinor &&
      o.lastMinor == lastMinor;

  @override
  int get hashCode => Object.hash(count, firstAt, lastAt, usualMinor, lastMinor);

  @override
  String toString() => 'PayeeFacts($count, $firstAt..$lastAt, usual $usualMinor, last $lastMinor)';
}

/// [PayeeFacts] per (flow, [Payment.payeeKey]) over [payments] (those
/// without a payee key are left out). Independent of input order (ties in
/// time broken by id, as [byTime]).
Map<(MoneyFlow, String), PayeeFacts> payeeFacts(Iterable<Payment> payments) {
  final by = <(MoneyFlow, String), List<Payment>>{};
  for (final p in payments) {
    if (p.payeeKey case final k?) (by[(p.flow, k)] ??= []).add(p);
  }
  return {
    for (final MapEntry(:key, value: ps) in by.entries)
      key: () {
        ps.sort(byTime);
        return PayeeFacts(
          count: ps.length,
          firstAt: ps.first.at,
          lastAt: ps.last.at,
          usualMinor: medianOf(ps.map((p) => p.amountMinor)),
          lastMinor: ps.last.amountMinor,
        );
      }(),
  };
}
