/// A period in a few typed figures (the app writes the words).
library;

import 'payment.dart';
import 'period.dart';
import 'spend_query.dart';
import 'stats.dart';

final class Digest {
  const Digest({
    required this.period,
    required this.totalMinor,
    required this.count,
    required this.topCategory,
    required this.biggest,
    required this.usualMinor,
  });

  final Period period;
  final int totalMinor;
  final int count;

  /// The category with the most spend, if any.
  final Total? topCategory;

  /// The largest payment (ties: the earliest, then by id), if any.
  final Payment? biggest;

  /// The median total of the previous periods of the same kind that were
  /// fully tracked; null when there are none.
  final int? usualMinor;

  /// [totalMinor] against [usualMinor] in whole percent, if known.
  int? get changePercent => usualMinor == null ? null : percentChange(totalMinor, usualMinor!);
}

/// The digest of [period] for [flow]. "Usual" looks back at up to
/// [lookback] previous periods that start at or after [trackedFrom] (by
/// default the day of the earliest payment given).
Digest digestOf(
  Iterable<Payment> payments,
  Period period, {
  MoneyFlow flow = MoneyFlow.spend,
  DateTime? trackedFrom,
  int lookback = 3,
}) {
  final all = payments.toList()..sort(byTime);
  final result = evaluate(SpendQuery(period: period, flow: flow), all);
  Payment? biggest;
  for (final p in result.payments.reversed) {
    if (biggest == null || p.amountMinor > biggest.amountMinor) biggest = p;
  }
  final from = trackedFrom ?? (all.isEmpty ? null : DateTime(all.first.at.year, all.first.at.month, all.first.at.day));
  final usual = <int>[];
  var p = period.previous();
  for (var i = 0; i < lookback && from != null && !p.start.isBefore(from); i++, p = p.previous()) {
    usual.add(evaluate(SpendQuery(period: p, flow: flow), all).totalMinor);
  }
  return Digest(
    period: period,
    totalMinor: result.totalMinor,
    count: result.count,
    topCategory: result.byCategory.firstOrNull,
    biggest: biggest,
    usualMinor: usual.isEmpty ? null : medianOf(usual),
  );
}
