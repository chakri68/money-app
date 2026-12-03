/// Time windows in local calendar terms.
library;

import 'stats.dart';

enum PeriodKind { day, week, month, custom }

/// A half-open window `[start, end)` in local time (a custom one may be
/// empty: `start == end`). Day, week and month
/// periods start and end at local midnight; they are built from date fields
/// (never by adding hours), so they hold in any zone, with or without DST.
final class Period {
  Period._(this.kind, this.start, this.end) {
    if (end.isBefore(start)) throw ArgumentError('a period must not end before it starts: $start, $end');
  }

  /// Any window `[start, end)`.
  Period.custom(DateTime start, DateTime end) : this._(PeriodKind.custom, start, end);

  /// The local day of [t].
  factory Period.day(DateTime t) =>
      Period._(PeriodKind.day, DateTime(t.year, t.month, t.day), DateTime(t.year, t.month, t.day + 1));

  /// The week of [t], starting on [firstDay] (`DateTime.monday` by default).
  factory Period.week(DateTime t, {int firstDay = DateTime.monday}) {
    final back = (t.weekday - firstDay) % 7;
    final start = DateTime(t.year, t.month, t.day - back);
    return Period._(PeriodKind.week, start, DateTime(start.year, start.month, start.day + 7));
  }

  /// The calendar month of [t].
  factory Period.month(DateTime t) =>
      Period._(PeriodKind.month, DateTime(t.year, t.month), DateTime(t.year, t.month + 1));

  final PeriodKind kind;

  /// Inclusive.
  final DateTime start;

  /// Exclusive.
  final DateTime end;

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  /// Local calendar days the period touches (a partial last day counts).
  int get dayCount {
    final midnight = end == DateTime(end.year, end.month, end.day);
    return daysBetween(start, end) + (midnight ? 0 : 1);
  }

  /// The local day of [t] counted from the period's first day (0-based).
  int dayIndex(DateTime t) => daysBetween(start, t);

  /// The period of the same kind just before this one. A custom period
  /// shifts back by its own length (in calendar days when it starts and ends
  /// at midnight).
  Period previous() => switch (kind) {
    PeriodKind.day => Period.day(DateTime(start.year, start.month, start.day - 1)),
    PeriodKind.week => Period._(PeriodKind.week, DateTime(start.year, start.month, start.day - 7), start),
    PeriodKind.month => Period.month(DateTime(start.year, start.month - 1)),
    PeriodKind.custom => _previousCustom(),
  };

  Period _previousCustom() {
    bool atMidnight(DateTime t) => t == DateTime(t.year, t.month, t.day);
    if (atMidnight(start) && atMidnight(end)) {
      final days = daysBetween(start, end);
      return Period.custom(DateTime(start.year, start.month, start.day - days), start);
    }
    return Period.custom(start.subtract(end.difference(start)), start);
  }

  /// Like for like: the previous period up to the same point as [now] in
  /// this one (same day index and time of day), clamped to its end. With
  /// [now] past this period, all of the previous one. For a month: last
  /// month up to the same day and time, all of it when this month's day is
  /// past its last day (on 31 March, all of February).
  Period likeForLike(DateTime now) {
    if (now.isBefore(start)) throw ArgumentError.value(now, 'now', 'is before the period');
    final before = previous();
    if (!now.isBefore(end)) return before;
    final at = DateTime(
      before.start.year,
      before.start.month,
      before.start.day + dayIndex(now),
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
      now.microsecond,
    );
    // At 00:00 on the first day the window is empty.
    return Period.custom(before.start, at.isBefore(before.end) ? at : before.end);
  }

  @override
  bool operator ==(Object other) => other is Period && other.kind == kind && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(kind, start, end);

  @override
  String toString() => 'Period(${kind.name}, $start, $end)';
}
