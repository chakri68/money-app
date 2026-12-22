/// One typed query over payments, one evaluator.
library;

import 'payment.dart';
import 'period.dart';

/// What a query measures (see [Aggregate.valueOf]).
enum Measure {
  /// Sum of the full amounts.
  total,

  /// Number of payments.
  count,

  /// Total ÷ count, floored (per payment).
  average,

  /// The largest payment.
  max,

  /// The smallest payment.
  min,

  /// Income − spend. Needs both flows: a query measuring it must have
  /// `flow: null` (asserted). "When was the last one" is [Aggregate.lastAt],
  /// not a measure.
  net,

  /// Your part: each amount less the others' shares ([Payment.ownShareMinor]).
  ownShare,
}

/// How a query's result is grouped ([SpendResult.groups]).
enum GroupBy {
  none,

  /// Every local day of the period, in order, empty days included.
  day,

  /// Every week touching the period, starting on [SpendQuery.weekStart],
  /// in order.
  week,

  /// Every calendar month touching the period, in order.
  month,

  /// By [Payment.category].
  category,

  /// By [Payment.payeeKey] (payments without one are left out).
  payee,

  /// By [Payment.account] (payments without one are left out).
  account,

  /// By [Share.personId]: each payment under every person it is split with
  /// (full amounts; [Measure.ownShare] for your part).
  person;

  /// Buckets of time (in order, empty ones included) rather than keys.
  bool get isTime => this == day || this == week || this == month;
}

/// Which payments to measure: those in [period] going [flow] (null: spend
/// and income, never transfers), narrowed by the optional filters (null: no
/// filter; a set: any of its keys) and exclusions.
final class SpendQuery {
  const SpendQuery({
    required this.period,
    this.flow = MoneyFlow.spend,
    this.measure = Measure.total,
    this.groupBy = GroupBy.none,
    this.categories,
    this.payees,
    this.accounts,
    this.person,
    this.ids,
    this.note,
    this.excludeCategories = const {},
    this.excludePayees = const {},
    this.excludeAccounts = const {},
    this.minMinor,
    this.maxMinor,
    this.top,
    this.weekStart = DateTime.monday,
  }) : assert(top == null || top >= 0),
       assert(measure != Measure.net || flow == null, 'net needs both flows: pass flow: null'),
       assert(weekStart >= DateTime.monday && weekStart <= DateTime.sunday);

  final Period period;
  final MoneyFlow? flow;
  final Measure measure;
  final GroupBy groupBy;

  /// [Payment.category] keys.
  final Set<String>? categories;

  /// [Payment.payeeKey]s.
  final Set<String>? payees;

  /// [Payment.account]s.
  final Set<String>? accounts;

  /// Only payments split with this person ([Share.personId]).
  final String? person;

  /// Only these payments ([Payment.id]): a group's or trip's (Ask, T18).
  final Set<String>? ids;

  /// Only payments whose own note has these words ([noteHas]; Ask).
  final String? note;

  final Set<String> excludeCategories;
  final Set<String> excludePayees;
  final Set<String> excludeAccounts;

  /// Amount bounds, inclusive, on the full amount.
  final int? minMinor;
  final int? maxMinor;

  /// Key groups (not time ones) kept, after sorting by [measure]; null: all.
  final int? top;

  /// The first day of a week for [GroupBy.week] (`DateTime.monday`..`sunday`),
  /// as [Period.week] takes it.
  final int weekStart;

  /// Whether [p] is counted.
  bool matches(Payment p) =>
      (flow == null ? p.flow != MoneyFlow.transfer : p.flow == flow) &&
      period.contains(p.at) &&
      (categories == null || categories!.contains(p.category)) &&
      (payees == null || (p.payeeKey != null && payees!.contains(p.payeeKey))) &&
      (accounts == null || (p.account != null && accounts!.contains(p.account))) &&
      (person == null || p.shares.any((s) => s.personId == person)) &&
      (ids == null || ids!.contains(p.id)) &&
      (note == null || noteHas(p.note, note!)) &&
      !excludeCategories.contains(p.category) &&
      (p.payeeKey == null || !excludePayees.contains(p.payeeKey)) &&
      (p.account == null || !excludeAccounts.contains(p.account)) &&
      (minMinor == null || p.amountMinor >= minMinor!) &&
      (maxMinor == null || p.amountMinor <= maxMinor!);

  /// A short, stable description of the query (sets sorted), for showing
  /// "the query it ran" and as a dedupe key.
  String describe() {
    String set(Set<String> s) => '{${(s.toList()..sort()).join(', ')}}';
    return [
      flow?.name ?? 'spend+income',
      measure.name,
      period.describe(),
      if (categories case final s?) 'category in ${set(s)}',
      if (payees case final s?) 'payee in ${set(s)}',
      if (accounts case final s?) 'account in ${set(s)}',
      if (person case final p?) 'with $p',
      if (ids case final s?) 'id in ${set(s)}',
      if (note case final n?) 'note has "$n"',
      if (excludeCategories.isNotEmpty) 'category not in ${set(excludeCategories)}',
      if (excludePayees.isNotEmpty) 'payee not in ${set(excludePayees)}',
      if (excludeAccounts.isNotEmpty) 'account not in ${set(excludeAccounts)}',
      if (minMinor case final m?) 'amount >= $m',
      if (maxMinor case final m?) 'amount <= $m',
      if (groupBy != GroupBy.none) 'by ${groupBy.name}',
      if (groupBy == GroupBy.week && weekStart != DateTime.monday) 'weeks from day $weekStart',
      if (top case final t?) 'top $t',
    ].join('; ');
  }

  @override
  bool operator ==(Object other) => other is SpendQuery && other.describe() == describe() && other.period == period;

  @override
  int get hashCode => describe().hashCode;

  @override
  String toString() => 'SpendQuery(${describe()})';
}

/// Figures over a set of payments.
final class Aggregate {
  const Aggregate({
    this.count = 0,
    this.totalMinor = 0,
    this.ownMinor = 0,
    this.spendMinor = 0,
    this.incomeMinor = 0,
    this.maxMinor,
    this.minMinor,
    this.lastAt,
  });

  final int count;

  /// Sum of the full amounts.
  final int totalMinor;

  /// Sum of your parts ([Payment.ownShareMinor]).
  final int ownMinor;
  final int spendMinor;
  final int incomeMinor;
  final int? maxMinor;
  final int? minMinor;

  /// When the newest payment was.
  final DateTime? lastAt;

  int get netMinor => incomeMinor - spendMinor;

  /// Floored; null with no payments.
  int? get averageMinor => count == 0 ? null : totalMinor ~/ count;

  /// [m] as a number: amounts in paise, [Measure.count] a count; null when
  /// there is nothing to measure.
  int? valueOf(Measure m) => switch (m) {
    Measure.total => totalMinor,
    Measure.count => count,
    Measure.average => averageMinor,
    Measure.max => maxMinor,
    Measure.min => minMinor,
    Measure.net => netMinor,
    Measure.ownShare => ownMinor,
  };

  Aggregate _add(Payment p) => Aggregate(
    count: count + 1,
    totalMinor: totalMinor + p.amountMinor,
    ownMinor: ownMinor + p.ownShareMinor,
    spendMinor: spendMinor + (p.flow == MoneyFlow.spend ? p.amountMinor : 0),
    incomeMinor: incomeMinor + (p.flow == MoneyFlow.income ? p.amountMinor : 0),
    maxMinor: maxMinor == null || p.amountMinor > maxMinor! ? p.amountMinor : maxMinor,
    minMinor: minMinor == null || p.amountMinor < minMinor! ? p.amountMinor : minMinor,
    lastAt: lastAt == null || p.at.isAfter(lastAt!) ? p.at : lastAt,
  );

  @override
  bool operator ==(Object other) =>
      other is Aggregate &&
      other.count == count &&
      other.totalMinor == totalMinor &&
      other.ownMinor == ownMinor &&
      other.spendMinor == spendMinor &&
      other.incomeMinor == incomeMinor &&
      other.maxMinor == maxMinor &&
      other.minMinor == minMinor &&
      other.lastAt == lastAt;

  @override
  int get hashCode => Object.hash(count, totalMinor, ownMinor, spendMinor, incomeMinor, maxMinor, minMinor, lastAt);

  @override
  String toString() => 'Aggregate(count $count, total $totalMinor)';
}

/// One group of a result: a key (category, payee, account, person) or a
/// time bucket ([period] set, key its start date).
final class Group {
  const Group(this.key, this.figures, {this.name, this.period});
  final String key;
  final Aggregate figures;

  /// The display name of the newest payment under a payee key, if any.
  final String? name;

  /// The bucket, for time groups.
  final Period? period;

  int get totalMinor => figures.totalMinor;
  int get count => figures.count;

  @override
  bool operator ==(Object other) =>
      other is Group && other.key == key && other.figures == figures && other.name == name && other.period == period;

  @override
  int get hashCode => Object.hash(key, figures, name, period);

  @override
  String toString() => 'Group($key, $totalMinor, $count${name == null ? '' : ', $name'})';
}

final class SpendResult {
  const SpendResult({required this.query, required this.all, required this.groups, required this.payments});

  final SpendQuery query;

  /// Over every matching payment.
  final Aggregate all;

  /// The query's measure over every matching payment.
  int? get value => all.valueOf(query.measure);

  /// Per [SpendQuery.groupBy]: time buckets in order (empty ones included);
  /// key groups by the measure, largest first (ties by key), cut to
  /// [SpendQuery.top]. Empty for [GroupBy.none].
  final List<Group> groups;

  /// The groups' totals in order (for time groups: a daily, weekly or
  /// monthly series).
  List<int> get series => [for (final g in groups) g.totalMinor];

  /// The matching payments, newest first (ties by id, descending).
  final List<Payment> payments;
}

/// Evaluates [query] over [payments]. Exact in paise, deterministic and
/// independent of input order. Payment ids must be unique.
SpendResult evaluate(SpendQuery query, Iterable<Payment> payments) {
  final matched = payments.where(query.matches).toList()..sort(byTime);
  var all = const Aggregate();
  for (final p in matched) {
    all = all._add(p);
  }
  return SpendResult(
    query: query,
    all: all,
    groups: List.unmodifiable(_groups(query, matched)),
    payments: List.unmodifiable(matched.reversed),
  );
}

List<Group> _groups(SpendQuery q, List<Payment> matched) {
  if (q.groupBy == GroupBy.none) return const [];
  if (q.groupBy.isTime) {
    final buckets = _buckets(q.groupBy, q.period, q.weekStart);
    final figures = List.filled(buckets.length, const Aggregate());
    for (final p in matched) {
      // Buckets are in order and cover the period: the first that holds it.
      final i = q.groupBy == GroupBy.day ? q.period.dayIndex(p.at) : buckets.indexWhere((b) => b.contains(p.at));
      figures[i] = figures[i]._add(p);
    }
    return [
      for (final (i, b) in buckets.indexed)
        Group('${b.start.year}-${_two(b.start.month)}-${_two(b.start.day)}', figures[i], period: b),
    ];
  }
  final by = <String, (Aggregate, String?)>{};
  void add(String key, Payment p, {String? name}) {
    final (a, n) = by[key] ?? (const Aggregate(), null);
    // Oldest first: the newest payment's name wins.
    by[key] = (a._add(p), name ?? n);
  }

  for (final p in matched) {
    switch (q.groupBy) {
      case GroupBy.category:
        add(p.category, p);
      case GroupBy.payee:
        if (p.payeeKey case final k?) add(k, p, name: p.payee);
      case GroupBy.account:
        if (p.account case final k?) add(k, p);
      case GroupBy.person:
        for (final id in {for (final s in p.shares) s.personId}) {
          add(id, p);
        }
      case _:
        break;
    }
  }
  final out = [for (final MapEntry(:key, value: (a, n)) in by.entries) Group(key, a, name: n)];
  out.sort((a, b) {
    final x = a.figures.valueOf(q.measure);
    final y = b.figures.valueOf(q.measure);
    final c = x == y ? 0 : (x == null ? 1 : (y == null ? -1 : y.compareTo(x)));
    return c != 0 ? c : a.key.compareTo(b.key);
  });
  return q.top == null ? out : out.take(q.top!).toList();
}

/// The time buckets of [by] that touch [period], in order; the first and
/// last are cut to the period.
List<Period> _buckets(GroupBy by, Period period, int weekStart) {
  if (period.start == period.end) return const [];
  Period whole(DateTime t) => switch (by) {
    GroupBy.day => Period.day(t),
    GroupBy.week => Period.week(t, firstDay: weekStart),
    _ => Period.month(t),
  };
  final out = <Period>[];
  var b = whole(period.start);
  while (b.start.isBefore(period.end)) {
    final s = b.start.isBefore(period.start) ? period.start : b.start;
    final e = b.end.isAfter(period.end) ? period.end : b.end;
    out.add(s == b.start && e == b.end ? b : Period.custom(s, e));
    b = whole(b.end);
  }
  return out;
}

String _two(int n) => n.toString().padLeft(2, '0');
