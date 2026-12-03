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

  /// [leftMinor] from whole-rupee figures as shown (income and spend each
  /// floored to the rupee), so the three figures on screen add up.
  int get leftShownMinor => floorToRupee(incomeMinor) - floorToRupee(spentMinor);

  /// Spend last month up to the same day and time ([Period.likeForLike]);
  /// null when last month was not tracked from its first day.
  final int? spentBeforeMinor;

  /// [spentMinor] against [spentBeforeMinor] in whole percent, if known.
  int? get changePercent => spentBeforeMinor == null ? null : percentChange(spentMinor, spentBeforeMinor!);

  /// Spend per day from the 1st to today, index 0 = the 1st.
  final List<int> daily;

  /// Spend by category in the month, largest first (ties by key).
  final List<Group> byCategory;

  /// The sum of [byCategory] (the category bar's whole).
  int get byCategoryTotalMinor => byCategory.fold(0, (a, g) => a + g.totalMinor);
}

/// The month of [now] so far over [payments]. Payments before [trackedFrom]
/// (when given) are not counted, and the comparison with last month is
/// null unless last month was tracked from its first day.
MonthToDate monthToDate(Iterable<Payment> payments, {required DateTime now, DateTime? trackedFrom}) {
  now = now.toLocal();
  final tracked = trackedFrom == null ? payments.toList() : [...payments.where((p) => !p.at.isBefore(trackedFrom))];
  final month = Period.month(now);
  final daily = evaluate(SpendQuery(period: month, groupBy: GroupBy.day), tracked);
  final byCategory = evaluate(SpendQuery(period: month, groupBy: GroupBy.category), tracked);
  final income = evaluate(SpendQuery(period: month, flow: MoneyFlow.income), tracked);
  final before = month.likeForLike(now);
  // A partly tracked month would make the comparison look like a drop.
  final fair = trackedFrom == null || !trackedFrom.isAfter(before.start);
  return MonthToDate(
    month: month,
    spentMinor: daily.all.totalMinor,
    incomeMinor: income.all.totalMinor,
    spentBeforeMinor: fair ? evaluate(SpendQuery(period: before), tracked).all.totalMinor : null,
    daily: List.unmodifiable(daily.series.take(month.dayIndex(now) + 1)),
    byCategory: byCategory.groups,
  );
}
