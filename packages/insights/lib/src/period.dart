/// Time windows in local calendar terms.
library;

import 'stats.dart';

enum PeriodKind { day, week, month, quarter, year, custom }

/// A half-open window `[start, end)` in local time (UTC inputs are
/// converted). Day, week, month, quarter and year periods start and end at
/// local midnight; they are built from date fields (never by adding hours),
/// so they hold in any zone, with or without DST. A custom period may be
/// empty (`start == end`).
final class Period {
  Period._(this.kind, DateTime start, DateTime end) : start = start.toLocal(), end = end.toLocal() {
    if (this.end.isBefore(this.start)) {
      throw ArgumentError('a period must not end before it starts: ${this.start}, ${this.end}');
    }
  }

  /// Any window `[start, end)`.
  Period.custom(DateTime start, DateTime end) : this._(PeriodKind.custom, start, end);

  /// The local day of [t].
  factory Period.day(DateTime t) {
    t = t.toLocal();
    return Period._(PeriodKind.day, DateTime(t.year, t.month, t.day), DateTime(t.year, t.month, t.day + 1));
  }

  /// The week of [t], starting on [firstDay] (`DateTime.monday` by default).
  factory Period.week(DateTime t, {int firstDay = DateTime.monday}) {
    t = t.toLocal();
    final back = (t.weekday - firstDay) % 7;
    final start = DateTime(t.year, t.month, t.day - back);
    return Period._(PeriodKind.week, start, DateTime(start.year, start.month, start.day + 7));
  }

  /// The calendar month of [t].
  factory Period.month(DateTime t) {
    t = t.toLocal();
    return Period._(PeriodKind.month, DateTime(t.year, t.month), DateTime(t.year, t.month + 1));
  }

  /// The calendar quarter of [t] (January to March is Q1).
  factory Period.quarter(DateTime t) {
    t = t.toLocal();
    final first = (t.month - 1) ~/ 3 * 3 + 1;
    return Period._(PeriodKind.quarter, DateTime(t.year, first), DateTime(t.year, first + 3));
  }

  /// The calendar year of [t].
  factory Period.year(DateTime t) {
    t = t.toLocal();
    return Period._(PeriodKind.year, DateTime(t.year), DateTime(t.year + 1));
  }

  final PeriodKind kind;

  /// Inclusive.
  final DateTime start;

  /// Exclusive.
  final DateTime end;

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  /// Local calendar days the period touches (a partial last day counts; an
  /// empty period has none).
  int get dayCount {
    if (start == end) return 0;
    return daysBetween(start, end) + (_atMidnight(end) ? 0 : 1);
  }

  /// The local day of [t] counted from the period's first day (0-based).
  int dayIndex(DateTime t) => daysBetween(start, t.toLocal());

  /// The period of the same kind just before this one. A custom period
  /// shifts back by its own length: in whole months when it runs from a day
  /// of one month to the same day of another (1 Jan 2025 to 1 Jan 2026 gives
  /// all of 2024, leap day included), else in calendar days when it starts
  /// and ends at midnight, else by its duration.
  Period previous() => switch (kind) {
    PeriodKind.day => Period.day(DateTime(start.year, start.month, start.day - 1)),
    PeriodKind.week => Period._(PeriodKind.week, DateTime(start.year, start.month, start.day - 7), start),
    PeriodKind.month => Period.month(DateTime(start.year, start.month - 1)),
    PeriodKind.quarter => Period.quarter(DateTime(start.year, start.month - 3)),
    PeriodKind.year => Period.year(DateTime(start.year - 1)),
    PeriodKind.custom => _previousCustom(),
  };

  Period _previousCustom() {
    if (_atMidnight(start) && _atMidnight(end)) {
      if (start.day == end.day && start.day <= 28) {
        final months = (end.year - start.year) * 12 + end.month - start.month;
        return Period.custom(DateTime(start.year, start.month - months, start.day), start);
      }
      final days = daysBetween(start, end);
      return Period.custom(DateTime(start.year, start.month, start.day - days), start);
    }
    return Period.custom(start.subtract(end.difference(start)), start);
  }

  /// Like for like: the period [back] periods before this one (1: the
  /// previous one) up to the same point as [now] in this one, clamped to its
  /// end. With [now] past this period, all of that period.
  ///
  /// Months, quarters and years compare the same month offset, day of month
  /// and time; a day past that month's end means all of that month (on 31
  /// March, all of February). Days, weeks and custom periods compare the
  /// same day index and time of day.
  Period likeForLike(DateTime now, {int back = 1}) {
    now = now.toLocal();
    if (now.isBefore(start)) throw ArgumentError.value(now, 'now', 'is before the period');
    if (back < 1) throw ArgumentError.value(back, 'back', 'must be >= 1');
    var before = this;
    for (var i = 0; i < back; i++) {
      before = before.previous();
    }
    if (!now.isBefore(end)) return before;
    final at = _samePoint(before, now);
    // At 00:00 on the first day the window is empty.
    return Period.custom(before.start, at.isBefore(before.end) ? at : before.end);
  }

  DateTime _samePoint(Period before, DateTime now) {
    DateTime on(int y, int m, int d) =>
        DateTime(y, m, d, now.hour, now.minute, now.second, now.millisecond, now.microsecond);
    switch (kind) {
      case PeriodKind.month || PeriodKind.quarter || PeriodKind.year:
        final offset = (now.year - start.year) * 12 + now.month - start.month;
        final target = DateTime(before.start.year, before.start.month + offset);
        if (now.day > daysInMonth(target.year, target.month)) return DateTime(target.year, target.month + 1);
        return on(target.year, target.month, now.day);
      case PeriodKind.day || PeriodKind.week || PeriodKind.custom when _atMidnight(start):
        return on(before.start.year, before.start.month, before.start.day + dayIndex(now));
      case _:
        return before.start.add(now.difference(start));
    }
  }

  /// A short, stable description: `2026-12-03`, `week of 2026-11-30`,
  /// `2026-12`, `2026 Q4`, `2026`, or `2026-12-01 to 2026-12-03` (end
  /// exclusive; times shown when not midnight).
  String describe() => switch (kind) {
    PeriodKind.day => _date(start),
    PeriodKind.week => 'week of ${_date(start)}',
    PeriodKind.month => '${start.year}-${_two(start.month)}',
    PeriodKind.quarter => '${start.year} Q${(start.month - 1) ~/ 3 + 1}',
    PeriodKind.year => '${start.year}',
    PeriodKind.custom => '${_stamp(start)} to ${_stamp(end)}',
  };

  @override
  bool operator ==(Object other) => other is Period && other.kind == kind && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(kind, start, end);

  @override
  String toString() => 'Period(${describe()})';
}

bool _atMidnight(DateTime t) => t == DateTime(t.year, t.month, t.day);

String _two(int n) => n.toString().padLeft(2, '0');

String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

String _stamp(DateTime t) => _atMidnight(t)
    ? _date(t)
    : '${_date(t)} ${_two(t.hour)}:${_two(t.minute)}'
          '${t.second == 0 && t.millisecond == 0 && t.microsecond == 0 ? '' : ':${_two(t.second)}'}';
