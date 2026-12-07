/// Cell values: amounts to `int` paise, dates to local calendar days, and
/// Dr/Cr markers. Code only; nothing here guesses or rounds.
library;

import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart' show Region, india;

import 'grid.dart';

/// A Dr/Cr marker written with an amount or in its own column.
enum DrCr { dr, cr }

/// An amount cell read. [minor] is signed paise (parentheses or a minus make
/// it negative; a Dr/Cr marker does not, it is kept in [marker]).
final class AmountValue {
  final int minor;
  final DrCr? marker;
  const AmountValue(this.minor, [this.marker]);

  /// [minor] with the marker applied (Dr negative), as a balance reads.
  int get signedByMarker => marker == DrCr.dr ? -minor.abs() : (marker == DrCr.cr ? minor.abs() : minor);

  @override
  bool operator ==(Object o) => o is AmountValue && o.minor == minor && o.marker == marker;
  @override
  int get hashCode => Object.hash(minor, marker);
  /// Redacted: a value from a statement is never printed or logged.
  @override
  String toString() => 'AmountValue';
}

/// What reading an amount cell gave: a value, nothing (blank, `-`), or a
/// cell that is not an amount.
sealed class AmountRead {
  const AmountRead();
}

final class AmountOk extends AmountRead {
  final AmountValue value;
  const AmountOk(this.value);
}

final class AmountBlank extends AmountRead {
  const AmountBlank();
}

final class AmountBad extends AmountRead {
  const AmountBad();
}

final _prefix = RegExp(r'^(?:rs\.?|inr|₹)\s*', caseSensitive: false);
final _suffixMarker = RegExp(r'\s*\(?\s*(dr|cr)\.?\s*\)?$', caseSensitive: false);
final _prefixMarker = RegExp(r'^(dr|cr)\.?\s+', caseSensitive: false);
final _digits = RegExp(r'^(\d+(?:,\d+)*)(?:\.(\d+))?$');
final _western = RegExp(r'^\d{1,3}(?:,\d{3})+$');
final _indian = RegExp(r'^\d{1,2}(?:,\d{2})*,\d{3}$');

/// [text] as an amount: Indian (`1,23,456.78`) or western grouping, an
/// optional `Rs`/`Rs.`/`INR`/`₹` prefix, a trailing or separate `Dr`/`Cr`,
/// parentheses or a leading or trailing minus as negative. Blank and `-`
/// are [AmountBlank]; `0.00` is a zero value (a balance can be zero; a
/// payment column treats it as blank). More than two decimals are bad
/// unless the extra digits are zeros: never rounded.
AmountRead parseAmountText(String text) {
  var s = text.replaceAll(' ', ' ').trim();
  if (s.isEmpty || RegExp(r'^[-–—]+$').hasMatch(s)) return const AmountBlank();
  DrCr? marker;
  var m = _suffixMarker.firstMatch(s);
  if (m != null && m.start > 0) {
    marker = m.group(1)!.toLowerCase() == 'dr' ? DrCr.dr : DrCr.cr;
    s = s.substring(0, m.start).trim();
  } else if ((m = _prefixMarker.firstMatch(s)) != null) {
    marker = m!.group(1)!.toLowerCase() == 'dr' ? DrCr.dr : DrCr.cr;
    s = s.substring(m.end).trim();
  }
  var negative = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    negative = true;
    s = s.substring(1, s.length - 1).trim();
  }
  if (s.startsWith('-') || s.startsWith('+')) {
    negative = negative || s.startsWith('-');
    s = s.substring(1).trim();
  }
  s = s.replaceFirst(_prefix, '');
  if (s.startsWith('-') || s.startsWith('+')) {
    negative = negative || s.startsWith('-');
    s = s.substring(1).trim();
  }
  if (s.endsWith('-')) {
    negative = true;
    s = s.substring(0, s.length - 1).trim();
  }
  final d = _digits.firstMatch(s);
  if (d == null) return const AmountBad();
  final whole = d.group(1)!;
  if (whole.contains(',') && !_western.hasMatch(whole) && !_indian.hasMatch(whole)) return const AmountBad();
  var frac = d.group(2) ?? '';
  if (frac.length > 2) {
    if (frac.substring(2).replaceAll('0', '').isNotEmpty) return const AmountBad();
    frac = frac.substring(0, 2);
  }
  try {
    final minor = Money.parse(frac.isEmpty ? whole : '$whole.$frac', 'INR').minor;
    return AmountOk(AmountValue(negative ? -minor : minor, marker));
  } on FormatException {
    return const AmountBad();
  } on AmountOutOfRange {
    return const AmountBad();
  }
}

/// A spreadsheet number as paise: only when `x * 100` is within 1e-6 of an
/// integer (else null: the row is an error, never rounded).
int? amountFromNumber(num x) {
  // Range first: `x * 100` on a huge int wraps silently.
  if (x is int) return x.abs() <= maxAbsMinor ~/ 100 ? x * 100 : null;
  if (!x.isFinite) return null;
  final y = x * 100;
  if (y.abs() > maxAbsMinor) return null;
  final r = y.round();
  return (y - r).abs() <= 1e-6 ? r : null;
}

/// Any cell as an amount ([NumberCell] exactly, text as [parseAmountText]).
AmountRead readAmount(Cell c) => switch (c) {
      NumberCell(:final value) => switch (amountFromNumber(value)) {
          null => const AmountBad(),
          final v => AmountOk(AmountValue(v)),
        },
      DateCell() => const AmountBad(),
      TextCell() => parseAmountText(c.text),
    };

/// A Dr/Cr column's value ("Dr", "DR.", "Debit", "D", "W", "Withdrawal" /
/// "Cr", "Credit", "C", "Deposit"), else null.
DrCr? parseDrCr(String text) {
  final s = text.trim().toLowerCase().replaceAll('.', '');
  const dr = {'dr', 'd', 'debit', 'w', 'wd', 'withdrawal', 'out'};
  const cr = {'cr', 'c', 'credit', 'dep', 'deposit', 'in'};
  if (dr.contains(s)) return DrCr.dr;
  if (cr.contains(s)) return DrCr.cr;
  return null;
}

// ---------------------------------------------------------------------------
// Dates

/// How a numeric date's first two parts are read. Dates with a month name
/// or a four-digit year first are read the same either way.
enum DateOrder { dayFirst, monthFirst }

/// A local calendar day.
final class Day implements Comparable<Day> {
  final int year, month, day;
  const Day(this.year, this.month, this.day);

  /// Null when the parts are not a real date.
  static Day? of(int year, int month, int day) {
    if (year < 1900 || year > 2199 || month < 1 || month > 12 || day < 1) return null;
    final d = DateTime.utc(year, month, day);
    return d.month == month && d.day == day ? Day(year, month, day) : null;
  }

  /// Local noon of this day: where a statement row is dated (plan §4).
  DateTime get noon => DateTime(year, month, day, 12);

  /// `YYYY-MM-DD`.
  String get iso => '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  @override
  int compareTo(Day o) => year != o.year ? year - o.year : (month != o.month ? month - o.month : day - o.day);

  bool isAfter(Day o) => compareTo(o) > 0;

  @override
  bool operator ==(Object o) => o is Day && o.year == year && o.month == month && o.day == day;
  @override
  int get hashCode => Object.hash(year, month, day);
  /// Redacted: a statement's dates are never printed or logged.
  @override
  String toString() => 'Day';
}

const _months = {
  'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3, //
  'apr': 4, 'april': 4, 'may': 5, 'jun': 6, 'june': 6, 'jul': 7, 'july': 7,
  'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9, 'oct': 10,
  'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
};

final _iso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$');
final _numeric = RegExp(r'^(\d{1,2})([-/.])(\d{1,2})\2(\d{2}|\d{4})$');
final _named = RegExp(r'^(\d{1,2})[-/. ]+([A-Za-z]{3,9})\.?[-/., ]+(\d{2}|\d{4})$');
final _namedMonthFirst = RegExp(r'^([A-Za-z]{3,9})\.?[ -]+(\d{1,2}),?[ -]+(\d{4})$');

/// An optional time after the date ("10:15", "10:15:30", "10:15 AM",
/// "T10:15:30Z", "10:15:30+05:30"): group 1 the date part, then hours,
/// minutes, seconds, AM/PM and the zone.
final _withTime = RegExp(
  r'^(.*?)(?:[ T]+(\d{1,2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?\s*([AaPp])?\.?(?:[Mm]\.?)?\s*(Z|[+-]\d{2}:?\d{2})?)?$',
);

/// The two numeric parts of [text] when it is a `A/B/Y` date, else null.
(int, int)? numericDateParts(String text) {
  final w = _withTime.firstMatch(text.trim());
  if (w == null) return null;
  final m = _numeric.firstMatch(w.group(1)!.trim());
  return m == null ? null : (int.parse(m.group(1)!), int.parse(m.group(3)!));
}

int _year(String y) => y.length == 2 ? 2000 + int.parse(y) : int.parse(y);

/// [text] as a day: `DD/MM/YY`, `DD/MM/YYYY`, `DD-MM-YYYY`, `DD.MM.YYYY`,
/// `DD-MMM-YYYY`, `DD MMM YY`, `MMM DD, YYYY`, `YYYY-MM-DD`, each with or
/// without a time. A time without a zone is dropped; with a zone (`Z`,
/// `+05:30`) the day is that instant's day in [region]'s time
/// (`Region.utcOffsetMinutes`), never the device's: keys must not depend
/// on where the phone is. Two-digit years are 2000 + YY. Numeric parts
/// are read by [order]. Null when not a real date.
Day? parseDateText(String text, {DateOrder order = DateOrder.dayFirst, Region? region}) {
  final t = text.trim();
  if (t.isEmpty || t.length > 40) return null;
  final w = _withTime.firstMatch(t);
  if (w == null) return null;
  final date = _dateOnly(w.group(1)!.trim(), order);
  final zone = w.group(6);
  if (date == null || zone == null) return date;
  // A time with a zone: the day is the local day of that instant (a UTC
  // evening is the next morning in India).
  var hour = int.parse(w.group(2)!);
  final ampm = w.group(5)?.toLowerCase();
  if (ampm != null) {
    if (hour < 1 || hour > 12) return null;
    hour = hour % 12 + (ampm == 'p' ? 12 : 0);
  }
  final minute = int.parse(w.group(3)!), second = int.parse(w.group(4) ?? '0');
  if (hour > 23 || minute > 59 || second > 59) return null;
  var offset = 0;
  if (zone != 'Z') {
    final z = zone.replaceAll(':', '');
    offset = (int.parse(z.substring(1, 3)) * 60 + int.parse(z.substring(3, 5))) * (z[0] == '-' ? -1 : 1);
  }
  final regional = DateTime.utc(date.year, date.month, date.day, hour, minute, second)
      .subtract(Duration(minutes: offset))
      .add(Duration(minutes: (region ?? india).utcOffsetMinutes));
  return Day.of(regional.year, regional.month, regional.day);
}

Day? _dateOnly(String s, DateOrder order) {
  var m = _iso.firstMatch(s);
  if (m != null) return Day.of(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  m = _numeric.firstMatch(s);
  if (m != null) {
    final a = int.parse(m.group(1)!), b = int.parse(m.group(3)!);
    final y = _year(m.group(4)!);
    return order == DateOrder.dayFirst ? Day.of(y, b, a) : Day.of(y, a, b);
  }
  m = _named.firstMatch(s);
  if (m != null) {
    final month = _months[m.group(2)!.toLowerCase()];
    return month == null ? null : Day.of(_year(m.group(3)!), month, int.parse(m.group(1)!));
  }
  m = _namedMonthFirst.firstMatch(s);
  if (m != null) {
    final month = _months[m.group(1)!.toLowerCase()];
    return month == null ? null : Day.of(int.parse(m.group(3)!), month, int.parse(m.group(2)!));
  }
  return null;
}

/// A spreadsheet date serial as a day. 1900 system: day 1 is 1 Jan 1900
/// and serial 60 is Lotus's 29 Feb 1900, which never was (null). 1904
/// system: day 0 is 1 Jan 1904. The fraction (time of day) is dropped.
Day? dayFromSerial(num serial, {bool date1904 = false}) {
  if (!serial.isFinite || serial < 1 || serial > 2958465) return null;
  final whole = serial.floor();
  final DateTime d;
  if (date1904) {
    d = DateTime.utc(1904, 1, 1).add(Duration(days: whole));
  } else {
    if (whole == 60) return null;
    d = DateTime.utc(1899, 12, whole < 60 ? 31 : 30).add(Duration(days: whole));
  }
  return Day.of(d.year, d.month, d.day);
}

/// A bare number taken as a date serial: within 1980–2099 only.
Day? _plausibleSerial(Day? d) => d != null && d.year >= 1980 && d.year < 2100 ? d : null;

/// Any cell as a day: a [DateCell] as is, text by [parseDateText], and a
/// bare [NumberCell] as a serial (1980–2099) only when [serials]: the
/// caller has seen that its whole column holds bare numbers, with no date
/// cell and no written date (`bareSerialColumn`). Otherwise a number in a
/// date column is an amount (a footer's total), never a date (F4b review
/// I4).
Day? readDate(Cell c, {DateOrder order = DateOrder.dayFirst, bool date1904 = false, Region? region, bool serials = false}) =>
    switch (c) {
      DateCell(:final year, :final month, :final day) => Day.of(year, month, day),
      NumberCell(:final value) => serials ? _plausibleSerial(dayFromSerial(value, date1904: date1904)) : null,
      TextCell() => parseDateText(c.text, order: order, region: region),
    };

/// Whether [cells] (a date column under its header) hold dates only as
/// bare numbers: some numbers, no date cell and no written date. Labels
/// ("Total") and blanks do not count either way.
bool bareSerialColumn(Iterable<Cell> cells) {
  var numbers = false;
  for (final c in cells) {
    if (c is DateCell) return false;
    if (c is NumberCell) numbers = true;
    if (c is TextCell && !c.isEmpty && (parseDateText(c.text) != null || parseDateText(c.text, order: DateOrder.monthFirst) != null)) {
      return false;
    }
  }
  return numbers;
}

/// The order of a date column from all its cells: a first part over 12
/// means day first, a second part over 12 means month first, else
/// [fallback] (the region's default). Null when the cells disagree (both
/// shapes appear): the column is not one date format.
DateOrder? dateOrderOf(Iterable<Cell> cells, {DateOrder fallback = DateOrder.dayFirst}) {
  var dayFirst = false, monthFirst = false;
  for (final c in cells) {
    if (c is! TextCell) continue;
    final p = numericDateParts(c.text);
    if (p == null) continue;
    if (p.$1 > 12) dayFirst = true;
    if (p.$2 > 12) monthFirst = true;
  }
  if (dayFirst && monthFirst) return null;
  if (dayFirst) return DateOrder.dayFirst;
  if (monthFirst) return DateOrder.monthFirst;
  return fallback;
}
