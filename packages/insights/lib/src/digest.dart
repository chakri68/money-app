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
    required this.topCategories,
    required this.biggest,
    required this.usualMinor,
  });

  final Period period;
  final int totalMinor;
  final int count;

  /// The categories with the most spend, largest first (ties by key), at
  /// most the `top` asked for.
  final List<Group> topCategories;

  /// The category with the most spend, if any.
  Group? get topCategory => topCategories.firstOrNull;

  /// Nothing in the period (a digest says nothing).
  bool get isEmpty => count == 0;

  /// The largest payment (ties: the earliest, then by id), if any.
  final Payment? biggest;

  /// The median total of the previous periods of the same kind that were
  /// fully tracked (each up to the same point when the period is still
  /// running); null when there are none.
  final int? usualMinor;

  /// [totalMinor] against [usualMinor] in whole percent, if known.
  int? get changePercent => usualMinor == null ? null : percentChange(totalMinor, usualMinor!);

  /// [totalMinor] floored to the rupee, as compact amounts show it.
  int get totalShownMinor => _rupee(totalMinor);

  /// [usualMinor] floored to the rupee, if known.
  int? get usualShownMinor => usualMinor == null ? null : _rupee(usualMinor!);

  /// The difference from [usualMinor] as shown: [totalShownMinor] −
  /// [usualShownMinor] (positive: more), so "₹8,450 · ₹910 more than last
  /// week (₹7,540)" adds up on screen. Null when usual is unknown.
  int? get changeShownMinor => usualShownMinor == null ? null : totalShownMinor - usualShownMinor!;
}

int _rupee(int minor) => minor ~/ 100 * 100;

/// The digest of [period] for [flow]. "Usual" looks back at up to
/// [lookback] previous periods that start at or after [trackedFrom] (by
/// default the day of the earliest payment given). With [now] inside
/// [period] (a digest of today at 21:00), the period counts up to [now] and
/// each earlier one up to the same point ([Period.likeForLike]), so a
/// partial period is never compared with whole ones. [top] categories are
/// kept (at least one).
Digest digestOf(
  Iterable<Payment> payments,
  Period period, {
  MoneyFlow flow = MoneyFlow.spend,
  DateTime? trackedFrom,
  DateTime? now,
  int lookback = 3,
  int top = 1,
}) {
  if (top < 1) throw ArgumentError.value(top, 'top', 'must be >= 1');
  final all = payments.toList()..sort(byTime);
  final running = now != null && period.contains(now.toLocal());
  final current = running ? Period.custom(period.start, now.toLocal()) : period;
  final result = evaluate(SpendQuery(period: current, flow: flow, groupBy: GroupBy.category, top: top), all);
  Payment? biggest;
  for (final p in result.payments.reversed) {
    if (biggest == null || p.amountMinor > biggest.amountMinor) biggest = p;
  }
  final from = trackedFrom ?? (all.isEmpty ? null : DateTime(all.first.at.year, all.first.at.month, all.first.at.day));
  final usual = <int>[];
  for (var back = 1; back <= lookback && from != null; back++) {
    final earlier = running ? period.likeForLike(now, back: back) : _back(period, back);
    if (earlier.start.isBefore(from)) break;
    usual.add(evaluate(SpendQuery(period: earlier, flow: flow), all).all.totalMinor);
  }
  return Digest(
    period: period,
    totalMinor: result.all.totalMinor,
    count: result.all.count,
    topCategories: result.groups,
    biggest: biggest,
    usualMinor: usual.isEmpty ? null : medianOf(usual),
  );
}

Period _back(Period p, int n) {
  for (var i = 0; i < n; i++) {
    p = p.previous();
  }
  return p;
}
