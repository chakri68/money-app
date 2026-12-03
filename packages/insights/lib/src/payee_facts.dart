/// What a payee's payments say about them: how many, first and last, the
/// usual amount, the category and account they were last on. Payee memory
/// (F2) stores only what the user chose; these facts come from history, here.
library;

import 'payment.dart';
import 'stats.dart';

/// How many of a payee's newest payments [PayeeFacts.steadyMinor] looks at.
const steadyLookback = 5;

/// The fewest of them that must agree for an amount to be steady.
const steadyMinCount = 3;

/// One payee's payments in one flow.
final class PayeeFacts {
  const PayeeFacts({
    required this.count,
    required this.firstAt,
    required this.lastAt,
    required this.usualMinor,
    required this.lastMinor,
    this.steadyMinor,
    this.lastCategory,
    this.lastAccount,
  });

  final int count;
  final DateTime firstAt;
  final DateTime lastAt;

  /// The median amount.
  final int usualMinor;

  /// The newest payment's amount.
  final int lastMinor;

  /// The amount they are usually paid, when it is steady enough to suggest:
  /// the median of their newest [steadyLookback] payments when there are at
  /// least [steadyMinCount], the spread is small (the median absolute
  /// deviation is at most a tenth of the median, so one odd amount among
  /// the older ones, or a few paise of drift, still counts) and the newest
  /// payment is within a tenth of the median too (after a price change the
  /// old price is never offered). Null otherwise.
  final int? steadyMinor;

  /// The newest payment's category key.
  final String? lastCategory;

  /// The account of the newest payment that names one.
  final String? lastAccount;

  @override
  bool operator ==(Object o) =>
      o is PayeeFacts &&
      o.count == count &&
      o.firstAt == firstAt &&
      o.lastAt == lastAt &&
      o.usualMinor == usualMinor &&
      o.lastMinor == lastMinor &&
      o.steadyMinor == steadyMinor &&
      o.lastCategory == lastCategory &&
      o.lastAccount == lastAccount;

  @override
  int get hashCode =>
      Object.hash(count, firstAt, lastAt, usualMinor, lastMinor, steadyMinor, lastCategory, lastAccount);

  @override
  String toString() =>
      'PayeeFacts($count, $firstAt..$lastAt, usual $usualMinor, last $lastMinor, steady $steadyMinor, '
      '$lastCategory, $lastAccount)';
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
          steadyMinor: steadyAmountOf(ps.map((p) => p.amountMinor)),
          lastCategory: ps.last.category,
          lastAccount: ps.reversed.map((p) => p.account).nonNulls.firstOrNull,
        );
      }(),
  };
}

/// The steady amount of [amounts], oldest first (see
/// [PayeeFacts.steadyMinor]); null when there is none.
int? steadyAmountOf(Iterable<int> amounts) {
  final all = amounts.toList();
  final recent = all.length > steadyLookback ? all.sublist(all.length - steadyLookback) : all;
  if (recent.length < steadyMinCount) return null;
  final median = medianOf(recent);
  if (median <= 0) return null;
  if (madOf(recent, median) * 10 > median) return null;
  // The newest payment must agree: a price that just changed is not usual.
  return (recent.last - median).abs() * 10 <= median ? median : null;
}
