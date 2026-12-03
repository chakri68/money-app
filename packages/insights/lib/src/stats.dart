/// Small integer statistics.
library;

/// The median of [values] (the mean of the middle two, floored, for an even
/// count). Throws on an empty list.
int medianOf(Iterable<int> values) {
  final s = values.toList()..sort();
  if (s.isEmpty) throw ArgumentError('median of nothing');
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : (s[mid - 1] + s[mid]) ~/ 2;
}

/// The median absolute deviation from [median].
int madOf(Iterable<int> values, int median) => medianOf(values.map((v) => (v - median).abs()));

/// [now] against [before] in whole percent, rounded half away from zero
/// (as `double.round` does); null when [before] is not positive (no fair
/// comparison).
int? percentChange(int now, int before) {
  if (before <= 0) return null;
  final n = (now - before) * 100;
  final q = (2 * n.abs() + before) ~/ (2 * before);
  return n < 0 ? -q : q;
}

/// Calendar days from [a]'s local date to [b]'s local date (no zone offset
/// or DST assumed: only the date fields are used).
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Days in [month] of [year].
int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

/// [minor] paise floored to a whole rupee (as compact amounts show it): the
/// one rounding rule for every figure shown in whole rupees (budgets, Net,
/// digests), so figures derived from each other add up.
int floorToRupee(int minor) => minor ~/ 100 * 100;
