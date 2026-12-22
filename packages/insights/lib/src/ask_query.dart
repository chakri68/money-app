/// Ask (T18): a plain-language question's query as data. The local model
/// (or the rules in `ask_rules.dart`) writes a [QuerySpec] as JSON; code
/// reads it strictly ([QuerySpec.read]), resolves its names against the
/// ledger (`ask_resolve.dart`) and insights computes the answer. The spec
/// never holds a figure: only what to measure, when and over which payments.
library;

import 'dart:convert';

import 'period.dart';

/// What the question measures.
enum AskMeasure {
  /// Money paid out (the full amounts; transfers never count).
  spent,

  /// Money received (refunds included; transfers never count).
  received,

  /// How many payments.
  count,

  /// The average payment (floored to the paisa).
  average,

  /// The payments themselves (with their total).
  list;

  /// Money in or out is decided by the measure, or by [AskDirection] for
  /// [count], [average] and [list].
  bool get takesDirection => this == count || this == average || this == list;
}

/// Which way the money went, for a measure that does not say.
enum AskDirection {
  /// Paid out.
  paid('out'),

  /// Received.
  received('in'),

  /// Transfers: what the ledger counts as one (today card bill payments,
  /// never spent or received) and payments in the Transfers category.
  transfer('transfer');

  const AskDirection(this.json);

  /// Its JSON value.
  final String json;
}

/// How an answer is broken down.
enum AskGroupBy { none, payee, category, month, day }

/// A period named relative to today.
enum NamedPeriod {
  today('today'),
  yesterday('yesterday'),
  thisWeek('this_week'),
  lastWeek('last_week'),
  thisMonth('this_month'),
  lastMonth('last_month'),
  thisYear('this_year'),
  lastYear('last_year');

  const NamedPeriod(this.json);
  final String json;
}

const _monthNames = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
];
const _shortMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The month (1–12) a word names: "november", "nov", "sept"; null if none.
int? monthOfWord(String word) {
  final w = word.trim().toLowerCase();
  if (w.length < 3) return null;
  for (final (i, name) in _monthNames.indexed) {
    if (name == w || (w.length >= 3 && name.startsWith(w) && (w.length == 3 || w == 'sept'))) return i + 1;
  }
  return null;
}

/// Years a spec may name.
const askFirstYear = 2000;
const askLastYear = 2100;

/// The longest period of days a spec may name.
const askMaxDays = 3660;

/// When: resolved against "now" by code ([resolve]), never by the model.
sealed class PeriodSpec {
  const PeriodSpec();

  /// The local window it names at [now].
  Period resolve(DateTime now);

  /// Short words for it ("Nov 2026", "Last week", "Last 30 days").
  String label(DateTime now);

  Object toJson();

  /// [json] as a period, or null when it is not one this version knows.
  static PeriodSpec? read(Object? json) {
    // One shape per period: a map naming two (a month and a range) or with
    // a key no shape has is not a period this version knows.
    if (json is Map) {
      final keys = json.keys.toSet();
      final shapes = [
        {'last_days'},
        {'lastDays'},
        {'month', 'year'},
        {'from', 'to'},
        {'name'},
      ];
      if (!shapes.any((s) => keys.isNotEmpty && s.containsAll(keys))) return null;
    }
    switch (json) {
      case final String s:
        final w = s.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
        for (final n in NamedPeriod.values) {
          if (n.json == w) return NamedSpec(n);
        }
        if (monthOfWord(w) case final m?) return MonthSpec(m);
        return null;
      case {'last_days': final Object? d} || {'lastDays': final Object? d}:
        final n = _int(d);
        return n != null && n >= 1 && n <= askMaxDays ? LastDaysSpec(n) : null;
      case {'month': final Object? m}:
        final month = switch (m) {
          final String s => monthOfWord(s) ?? _int(s),
          _ => _int(m),
        };
        if (month == null || month < 1 || month > 12) return null;
        final y = json['year'];
        if (y == null) return MonthSpec(month);
        final year = _int(y);
        return year != null && year >= askFirstYear && year <= askLastYear ? MonthSpec(month, year: year) : null;
      case {'from': final Object? f, 'to': final Object? t}:
        final from = _date(f);
        final to = _date(t);
        if (from == null || to == null || to.isBefore(from)) return null;
        if (DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays >=
            askMaxDays) {
          return null;
        }
        return RangeSpec(from, to);
      case {'name': final String s}:
        return read(s);
      default:
        return null;
    }
  }
}

/// Today, this week, last month...
final class NamedSpec extends PeriodSpec {
  const NamedSpec(this.name);
  final NamedPeriod name;

  @override
  Period resolve(DateTime now) {
    now = now.toLocal();
    return switch (name) {
      NamedPeriod.today => Period.day(now),
      NamedPeriod.yesterday => Period.day(DateTime(now.year, now.month, now.day - 1)),
      NamedPeriod.thisWeek => Period.week(now),
      NamedPeriod.lastWeek => Period.week(now).previous(),
      NamedPeriod.thisMonth => Period.month(now),
      NamedPeriod.lastMonth => Period.month(DateTime(now.year, now.month - 1)),
      NamedPeriod.thisYear => Period.year(now),
      NamedPeriod.lastYear => Period.year(DateTime(now.year - 1)),
    };
  }

  @override
  String label(DateTime now) => switch (name) {
    NamedPeriod.today => 'Today',
    NamedPeriod.yesterday => 'Yesterday',
    NamedPeriod.thisWeek => 'This week',
    NamedPeriod.lastWeek => 'Last week',
    NamedPeriod.thisMonth || NamedPeriod.lastMonth => _monthLabel(resolve(now).start),
    NamedPeriod.thisYear || NamedPeriod.lastYear => '${resolve(now).start.year}',
  };

  @override
  Object toJson() => name.json;

  @override
  bool operator ==(Object other) => other is NamedSpec && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

/// A calendar month; without a year, the latest one not after today's
/// month ("November" asked in March 2027 is November 2026).
final class MonthSpec extends PeriodSpec {
  const MonthSpec(this.month, {this.year});
  final int month;
  final int? year;

  @override
  Period resolve(DateTime now) {
    now = now.toLocal();
    final y = year ?? (month <= now.month ? now.year : now.year - 1);
    return Period.month(DateTime(y, month));
  }

  @override
  String label(DateTime now) => _monthLabel(resolve(now).start);

  @override
  Object toJson() => {'month': month, 'year': ?year};

  @override
  bool operator ==(Object other) => other is MonthSpec && other.month == month && other.year == year;
  @override
  int get hashCode => Object.hash(month, year);
}

/// The last [days] days, today included.
final class LastDaysSpec extends PeriodSpec {
  const LastDaysSpec(this.days);
  final int days;

  @override
  Period resolve(DateTime now) {
    now = now.toLocal();
    return Period.custom(DateTime(now.year, now.month, now.day - days + 1), DateTime(now.year, now.month, now.day + 1));
  }

  @override
  String label(DateTime now) => days == 1 ? 'Today' : 'Last $days days';

  @override
  Object toJson() => {'last_days': days};

  @override
  bool operator ==(Object other) => other is LastDaysSpec && other.days == days;
  @override
  int get hashCode => days.hashCode;
}

/// From one local day to another, both included.
final class RangeSpec extends PeriodSpec {
  RangeSpec(DateTime from, DateTime to)
    : from = DateTime(from.year, from.month, from.day),
      to = DateTime(to.year, to.month, to.day);
  final DateTime from;
  final DateTime to;

  @override
  Period resolve(DateTime now) => Period.custom(from, DateTime(to.year, to.month, to.day + 1));

  @override
  String label(DateTime now) {
    String day(DateTime d) => '${d.day} ${_shortMonths[d.month - 1]}';
    if (from == to) return '${day(from)} ${from.year}';
    return from.year == to.year
        ? '${day(from)} – ${day(to)} ${to.year}'
        : '${day(from)} ${from.year} – ${day(to)} ${to.year}';
  }

  @override
  Object toJson() => {'from': _iso(from), 'to': _iso(to)};

  @override
  bool operator ==(Object other) => other is RangeSpec && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
}

String _monthLabel(DateTime d) => '${_shortMonths[d.month - 1]} ${d.year}';

String _two(int n) => n.toString().padLeft(2, '0');
String _iso(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

int? _int(Object? v) => switch (v) {
  final int i => i,
  final double d when d.isFinite && d == d.roundToDouble() && d.abs() < 1e9 => d.toInt(),
  final String s => int.tryParse(s.trim()),
  _ => null,
};

DateTime? _date(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(v.trim());
  if (m == null) return null;
  final (y, mo, d) = (int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  if (y < askFirstYear || y > askLastYear || mo < 1 || mo > 12 || d < 1) return null;
  final date = DateTime(y, mo, d);
  // 2026-02-30 is not a date.
  return date.month == mo && date.day == d ? date : null;
}

/// The most names a list in a spec may hold, and their longest length.
const askMaxNames = 5;
const askMaxNameLength = 60;

/// The most groups an answer may be cut to.
const askMaxLimit = 50;

/// The largest amount bound a spec may give, in rupees.
const askMaxRupees = 1000000000;

/// What a question asks, as code checked it: never a figure. Names
/// ([payees], [categories], [person], [group]) are as the question or the
/// model wrote them until `resolveAsk` puts the ledger's own in.
final class QuerySpec {
  const QuerySpec({
    this.measure = AskMeasure.spent,
    this.period = const NamedSpec(NamedPeriod.thisMonth),
    this.payees = const [],
    this.categories = const [],
    this.direction,
    this.person,
    this.account,
    this.minMinor,
    this.maxMinor,
    this.group,
    this.note,
    this.groupBy = AskGroupBy.none,
    this.limit,
  });

  /// The JSON format's version (`"v"`); a spec of another version is not read.
  static const version = 1;

  final AskMeasure measure;
  final PeriodSpec period;
  final List<String> payees;
  final List<String> categories;

  /// For [AskMeasure.takesDirection] measures; null: paid out.
  final AskDirection? direction;

  /// Only payments split with this person.
  final String? person;

  /// A card's or account's last digits, or an account's name ("Cash").
  final String? account;

  /// Amount bounds on the full amount, inclusive, in paise.
  final int? minMinor;
  final int? maxMinor;

  /// Only the payments in this group or trip.
  final String? group;

  /// Only payments whose own note has these words ("goa trip").
  final String? note;
  final AskGroupBy groupBy;

  /// The most groups shown ([groupBy] payee or category).
  final int? limit;

  /// Which way the measured money goes.
  AskDirection get flow => switch (measure) {
    AskMeasure.spent => AskDirection.paid,
    AskMeasure.received => AskDirection.received,
    _ => direction ?? AskDirection.paid,
  };

  QuerySpec copyWith({
    AskMeasure? measure,
    PeriodSpec? period,
    List<String>? payees,
    List<String>? categories,
    AskDirection? Function()? direction,
    String? Function()? person,
    String? Function()? account,
    int? Function()? minMinor,
    int? Function()? maxMinor,
    String? Function()? group,
    String? Function()? note,
    AskGroupBy? groupBy,
    int? Function()? limit,
  }) => QuerySpec(
    measure: measure ?? this.measure,
    period: period ?? this.period,
    payees: payees ?? this.payees,
    categories: categories ?? this.categories,
    direction: direction == null ? this.direction : direction(),
    person: person == null ? this.person : person(),
    account: account == null ? this.account : account(),
    minMinor: minMinor == null ? this.minMinor : minMinor(),
    maxMinor: maxMinor == null ? this.maxMinor : maxMinor(),
    group: group == null ? this.group : group(),
    note: note == null ? this.note : note(),
    groupBy: groupBy ?? this.groupBy,
    limit: limit == null ? this.limit : limit(),
  );

  /// The spec as JSON (the format [read] takes; amounts in rupees, as the
  /// question gives them).
  Map<String, Object?> toJson() => {
    'v': version,
    'measure': measure.name,
    'period': period.toJson(),
    if (payees.isNotEmpty) 'payees': payees,
    if (categories.isNotEmpty) 'categories': categories,
    if (direction case final d?) 'direction': d.json,
    'person': ?person,
    'account': ?account,
    if (minMinor case final m?) 'min': _rupeesJson(m),
    if (maxMinor case final m?) 'max': _rupeesJson(m),
    'group': ?group,
    'note': ?note,
    if (groupBy != AskGroupBy.none) 'group_by': groupBy.name,
    'limit': ?limit,
  };

  /// Reads [json] (a decoded object) strictly: unknown fields are dropped
  /// (and listed in [SpecRead.ignored]); a known field with a value this
  /// version does not allow makes the whole spec unusable (a filter is never
  /// dropped, which would widen the answer). Never throws.
  ///
  /// [strict] (the model's answers): a field this version does not know
  /// (a misnamed filter such as `payee` would otherwise widen the answer),
  /// or no field but `v`, makes it unusable too.
  static SpecRead read(Object? json, {bool strict = false}) {
    if (json is! Map) return const SpecRead.unusable('not an object');
    final ignored = <String>[
      for (final k in json.keys)
        if (!_fields.contains(k)) '$k',
    ];
    if (strict && ignored.isNotEmpty) return const SpecRead.unusable('unknown field');
    if (strict && !json.keys.any((k) => k != 'v' && _fields.contains(k))) {
      return const SpecRead.unusable('no field');
    }
    SpecRead bad(String field) => SpecRead.unusable('bad $field');
    final v = json['v'];
    if (v != null && _int(v) != version) return const SpecRead.unusable('version');

    final measure = json['measure'] == null
        ? AskMeasure.spent
        : _enum(AskMeasure.values, json['measure'], (m) => m.name);
    if (measure == null) return bad('measure');

    final PeriodSpec period;
    if (json['period'] == null) {
      period = const NamedSpec(NamedPeriod.thisMonth);
    } else if (PeriodSpec.read(json['period']) case final p?) {
      period = p;
    } else {
      return bad('period');
    }

    final payees = _names(json['payees']);
    if (payees == null) return bad('payees');
    final categories = _names(json['categories']);
    if (categories == null) return bad('categories');

    final direction = json['direction'] == null ? null : _enum(AskDirection.values, json['direction'], (d) => d.json);
    if (json['direction'] != null && direction == null) return bad('direction');

    final (person, personOk) = _name(json['person']);
    if (!personOk) return bad('person');
    final (account, accountOk) = _name(json['account']);
    if (!accountOk) return bad('account');
    final (group, groupOk) = _name(json['group']);
    if (!groupOk) return bad('group');
    final (note, noteOk) = _name(json['note']);
    if (!noteOk) return bad('note');

    final min = json['min'] == null ? null : rupeesToMinor(json['min']);
    if (json['min'] != null && min == null) return bad('min');
    final max = json['max'] == null ? null : rupeesToMinor(json['max']);
    if (json['max'] != null && max == null) return bad('max');
    if (min != null && max != null && min > max) return bad('min');

    final rawGroupBy = json['group_by'] ?? json['groupBy'];
    final groupBy = rawGroupBy == null ? AskGroupBy.none : _enum(AskGroupBy.values, rawGroupBy, (g) => g.name);
    if (groupBy == null) return bad('group_by');

    final limit = json['limit'] == null ? null : _int(json['limit']);
    if (json['limit'] != null && (limit == null || limit < 1 || limit > askMaxLimit)) return bad('limit');
    // A limit cuts a breakdown by payee or category; anything else is a
    // query this version cannot say.
    if (limit != null && groupBy != AskGroupBy.payee && groupBy != AskGroupBy.category) return bad('limit');

    return SpecRead(
      QuerySpec(
        measure: measure,
        period: period,
        payees: payees,
        categories: categories,
        // Spent and received say the way themselves.
        direction: measure.takesDirection ? direction : null,
        person: person,
        account: account,
        minMinor: min,
        maxMinor: max,
        group: group,
        note: note,
        groupBy: groupBy,
        limit: groupBy == AskGroupBy.payee || groupBy == AskGroupBy.category ? limit : null,
      ),
      ignored: ignored,
    );
  }

  @override
  bool operator ==(Object other) => other is QuerySpec && jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;

  @override
  String toString() => 'QuerySpec(${jsonEncode(toJson())})';
}

const _fields = {
  'v',
  'measure',
  'period',
  'payees',
  'categories',
  'direction',
  'person',
  'account',
  'min',
  'max',
  'group',
  'note',
  'group_by',
  'groupBy',
  'limit',
};

/// The result of [QuerySpec.read]: a [spec], or why there is none.
final class SpecRead {
  const SpecRead(QuerySpec this.spec, {this.ignored = const []}) : problem = null;
  const SpecRead.unusable(String this.problem) : spec = null, ignored = const [];

  final QuerySpec? spec;

  /// Why the JSON is not a spec (a field name, never its value).
  final String? problem;

  /// Fields this version does not know, dropped.
  final List<String> ignored;

  bool get usable => spec != null;
}

T? _enum<T>(List<T> values, Object? v, String Function(T) json) {
  if (v is! String) return null;
  final w = v.trim().toLowerCase();
  for (final x in values) {
    if (json(x).toLowerCase() == w) return x;
  }
  return null;
}

/// A list of names: a string or a list of strings, each trimmed, non-empty
/// and short; null when it is not one.
List<String>? _names(Object? v) {
  if (v == null) return const [];
  final list = v is String ? [v] : v;
  if (list is! List || list.length > askMaxNames) return null;
  final out = <String>[];
  for (final x in list) {
    if (x is! String) return null;
    final s = x.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (s.isEmpty || s.length > askMaxNameLength) return null;
    if (!out.any((o) => o.toLowerCase() == s.toLowerCase())) out.add(s);
  }
  return List.unmodifiable(out);
}

/// One optional name: (value, ok).
(String?, bool) _name(Object? v) {
  if (v == null) return (null, true);
  if (v is! String) return (null, false);
  final s = v.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return (null, true);
  return s.length > askMaxNameLength ? (null, false) : (s, true);
}

/// Rupees as the question wrote them (`500`, `499.5`, `"1,200"`, `"₹750"`)
/// in paise, exactly; null for anything else (negative, over
/// [askMaxRupees], more than two decimals).
int? rupeesToMinor(Object? v) {
  final String text;
  switch (v) {
    case final int i:
      text = '$i';
    case final double d when d.isFinite:
      text = d.toString();
    case final String s:
      text = s.trim().toLowerCase().replaceAll(RegExp(r'^(₹|rs\.?|inr)\s*'), '').replaceAll(',', '');
    default:
      return null;
  }
  final m = RegExp(r'^(\d{1,10})(?:\.(\d{1,2}))?$').firstMatch(text);
  if (m == null) return null;
  final rupees = int.parse(m[1]!);
  if (rupees > askMaxRupees) return null;
  final paise = int.parse((m[2] ?? '0').padRight(2, '0'));
  return rupees * 100 + paise;
}

Object _rupeesJson(int minor) => minor % 100 == 0 ? minor ~/ 100 : '${minor ~/ 100}.${_two(minor % 100)}';
