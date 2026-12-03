/// Budget math: what is left, the pace, thresholds crossed.
library;

import 'period.dart';

/// A budget of [limitMinor] for [period] at a moment.
final class BudgetState {
  const BudgetState({
    required this.period,
    required this.limitMinor,
    required this.spentMinor,
    required this.daysLeft,
    required this.crossed,
  });

  final Period period;
  final int limitMinor;
  final int spentMinor;

  /// Local days left in the period, today included (0 once it has ended).
  final int daysLeft;

  /// The thresholds (percent of the limit) spend has reached, ascending.
  final List<int> crossed;

  /// The limit minus spend; negative when over.
  int get leftMinor => limitMinor - spentMinor;

  bool get over => spentMinor > limitMinor;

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
  return BudgetState(
    period: period,
    limitMinor: limitMinor,
    spentMinor: spentMinor,
    daysLeft: daysLeft,
    crossed: List.unmodifiable(
      {
        for (final t in thresholds)
          if (spentMinor * 100 >= limitMinor * t) t,
      }.toList()..sort(),
    ),
  );
}
