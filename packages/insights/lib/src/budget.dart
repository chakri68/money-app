/// Budget math: what is left, the pace, thresholds crossed.
library;

import 'month_to_date.dart';
import 'payment.dart';
import 'period.dart';
import 'spend_query.dart';
import 'stats.dart';

/// A budget of [limitMinor] for [period] at a moment.
final class BudgetState {
  const BudgetState({
    required this.period,
    required this.limitMinor,
    required this.spentMinor,
    required this.daysLeft,
    required this.onPaceMinor,
    required this.crossed,
  });

  final Period period;
  final int limitMinor;
  final int spentMinor;

  /// Local days left in the period, today included (0 once it has ended).
  final int daysLeft;

  /// What spending evenly through the period would have spent by the end
  /// of today (the limit × days so far, today included ÷ days in the
  /// period, floored): where a progress bar's "today" marker sits. 0 before
  /// the period, the limit once it has ended.
  final int onPaceMinor;

  /// The thresholds (percent of the limit) spend has reached, ascending.
  final List<int> crossed;

  /// The limit minus spend; negative when over.
  int get leftMinor => limitMinor - spentMinor;

  bool get over => spentMinor > limitMinor;

  /// Spend as a whole percent of the limit, floored; above 100 when over
  /// (never clipped). On [shown] it is the percent of the figures on
  /// screen. 0 for a limit of 0 or less.
  int get usedPercent => limitMinor <= 0 ? 0 : spentMinor * 100 ~/ limitMinor;

  /// Spent more than [onPaceMinor]: at this rate the limit runs out early.
  bool get aheadOfPace => spentMinor > onPaceMinor;

  /// The highest threshold reached, or null.
  int? get highestCrossed => crossed.isEmpty ? null : crossed.last;

  /// This state as whole-rupee figures for display: the limit and spend
  /// floored to the rupee (as compact amounts show them), so what is left
  /// (limit − spent shown), the pace per day (left shown ÷ days left,
  /// floored) and what is over (spent shown − limit) are derived from the
  /// figures on screen and add up exactly. Thresholds, [crossed] and the
  /// pace marker stay the exact state's.
  ///
  /// So less than a rupee over is not [over] here: it reads "₹0 left",
  /// and a screen colouring a budget as over must ask this state, not the
  /// exact one (red only beside "₹X over"; T8 review nit, decided in T9).
  BudgetState get shown => BudgetState(
    period: period,
    limitMinor: floorToRupee(limitMinor),
    spentMinor: floorToRupee(spentMinor),
    daysLeft: daysLeft,
    onPaceMinor: onPaceMinor,
    crossed: crossed,
  );

  /// What may be spent per remaining day (floored) to stay within the
  /// limit; 0 when nothing is left or no day remains.
  int get perDayMinor => leftMinor > 0 && daysLeft > 0 ? leftMinor ~/ daysLeft : 0;

  /// Thresholds crossed now that were not crossed in [earlier] (what a
  /// budget alert says once). An [earlier] state of another period (last
  /// month's) hides nothing: all of [crossed].
  List<int> crossedSince(BudgetState earlier) => earlier.period != period
      ? crossed
      : [
          for (final t in crossed)
            if (!earlier.crossed.contains(t)) t,
        ];
}

/// The state of a budget of [limitMinor] (positive) over [period] with
/// [spentMinor] spent, at [now]. [thresholds] are whole percents of the
/// limit (80 = 80%), compared exactly in paise.
BudgetState budgetState({
  required Period period,
  required int limitMinor,
  required int spentMinor,
  required DateTime now,
  List<int> thresholds = const [80, 100],
}) {
  if (limitMinor <= 0) throw ArgumentError.value(limitMinor, 'limitMinor', 'must be positive');
  if (spentMinor < 0) throw ArgumentError.value(spentMinor, 'spentMinor', 'must be >= 0');
  now = now.toLocal();
  final daysLeft = now.isBefore(period.start)
      ? period.dayCount
      : !now.isBefore(period.end)
      ? 0
      : period.dayCount - period.dayIndex(now);
  final days = period.dayCount;
  // Days so far, today included.
  final done = now.isBefore(period.start)
      ? 0
      : !now.isBefore(period.end)
      ? days
      : period.dayIndex(now) + 1;
  return BudgetState(
    period: period,
    limitMinor: limitMinor,
    spentMinor: spentMinor,
    daysLeft: daysLeft,
    onPaceMinor: days == 0 ? limitMinor : limitMinor * done ~/ days,
    crossed: List.unmodifiable(
      {
        for (final t in thresholds)
          if (spentMinor * 100 >= limitMinor * t) t,
      }.toList()..sort(),
    ),
  );
}

/// A monthly budget: [limitMinor] paise (positive) for the month's whole
/// spend, or for one [category] key's.
final class MonthlyBudget {
  const MonthlyBudget({this.category, required this.limitMinor});

  /// A category key (the app uses its category's name); null: all spend.
  final String? category;
  final int limitMinor;

  /// A stable id: `total`, or `cat:<category>` (alert dedupe keys).
  String get id => category == null ? 'total' : 'cat:$category';

  @override
  bool operator ==(Object other) =>
      other is MonthlyBudget && other.category == category && other.limitMinor == limitMinor;
  @override
  int get hashCode => Object.hash(category, limitMinor);
}

/// A budget with where it stands.
typedef BudgetLine = ({MonthlyBudget budget, BudgetState state});

/// Each of [budgets] in [month] at [now]: the total against the month's
/// spend ([MonthToDate.spentMinor], what the Overview shows), a category's
/// against its group in [MonthToDate.byCategory] (0 when it has none).
/// The total comes first, then categories by key; a budget with a
/// non-positive limit, or a second one for the same id, is left out.
List<BudgetLine> monthlyBudgets(
  MonthToDate month,
  Iterable<MonthlyBudget> budgets, {
  required DateTime now,
  List<int> thresholds = const [80, 100],
}) {
  final seen = <String>{};
  final kept = [
    for (final b in budgets)
      if (b.limitMinor > 0 && seen.add(b.id)) b,
  ]..sort((a, b) => a.category == null ? -1 : (b.category == null ? 1 : a.category!.compareTo(b.category!)));
  final byCategory = {for (final g in month.byCategory) g.key: g.totalMinor};
  return [
    for (final b in kept)
      (
        budget: b,
        state: budgetState(
          period: month.month,
          limitMinor: b.limitMinor,
          spentMinor: b.category == null ? month.spentMinor : byCategory[b.category] ?? 0,
          now: now,
          thresholds: thresholds,
        ),
      ),
  ];
}

/// A starting figure for a monthly budget: last full calendar month's spend
/// (one [category]'s when given) rounded up to a multiple of [stepMinor]
/// (₹500 by default). Null when nothing was spent then, or when that month
/// was not tracked from its first day ([trackedFrom] after its start: a
/// partial month would suggest too little).
int? suggestedBudget(
  Iterable<Payment> payments, {
  required DateTime now,
  String? category,
  DateTime? trackedFrom,
  int stepMinor = 50000,
}) {
  if (stepMinor <= 0) throw ArgumentError.value(stepMinor, 'stepMinor', 'must be positive');
  final last = Period.month(now).previous();
  if (trackedFrom != null && trackedFrom.isAfter(last.start)) return null;
  final spent = evaluate(
    SpendQuery(period: last, flow: MoneyFlow.spend, categories: category == null ? null : {category}),
    payments,
  ).all.totalMinor;
  if (spent <= 0) return null;
  return (spent + stepMinor - 1) ~/ stepMinor * stepMinor;
}
