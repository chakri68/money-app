/// The month so far: the Overview's figures.
library;

import 'payment.dart';
import 'period.dart';
import 'spend_query.dart';
import 'stats.dart';

/// The calendar month of `now` so far.
final class MonthToDate {
  const MonthToDate({
    required this.month,
    required this.spentMinor,
    required this.incomeMinor,
    required this.spentBeforeMinor,
    required this.daily,
    required this.byCategory,
  });

  final Period month;

  /// Spend in the month (all of it, also any dated later than `now`).
  final int spentMinor;
  final int incomeMinor;

  /// Income minus spend; negative when spend passed income.
  int get leftMinor => incomeMinor - spentMinor;

  /// Spend last month up to the same day and time ([Period.likeForLike]);
  /// null when last month was not tracked from its first day.
  final int? spentBeforeMinor;

  /// [spentMinor] against [spentBeforeMinor] in whole percent, if known.
  int? get changePercent => spentBeforeMinor == null ? null : percentChange(spentMinor, spentBeforeMinor!);

  /// Spend per day from the 1st to today, index 0 = the 1st.
  final List<int> daily;

  /// Spend by category in the month, largest first.
  final List<Total> byCategory;
}

/// The month of [now] so far over [payments]. Payments before [trackedFrom]
/// (when given) are not counted, and the comparison with last month is
/// null unless last month was tracked from its first day.
MonthToDate monthToDate(Iterable<Payment> payments, {required DateTime now, DateTime? trackedFrom}) {
  final tracked = trackedFrom == null ? payments : payments.where((p) => !p.at.isBefore(trackedFrom));
  final month = Period.month(now);
  final spend = evaluate(SpendQuery(period: month), tracked);
  final income = evaluate(SpendQuery(period: month, flow: MoneyFlow.income), tracked);
  final before = month.likeForLike(now);
  // A partly tracked month would make the comparison look like a drop.
  final fair = trackedFrom == null || !trackedFrom.isAfter(before.start);
  return MonthToDate(
    month: month,
    spentMinor: spend.totalMinor,
    incomeMinor: income.totalMinor,
    spentBeforeMinor: fair ? evaluate(SpendQuery(period: before), tracked).totalMinor : null,
    daily: List.unmodifiable(spend.daily.take(month.dayIndex(now) + 1)),
    byCategory: spend.byCategory,
  );
}
