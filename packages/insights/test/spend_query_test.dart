import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final nov = Period.month(DateTime(2026, 11));
  List<(String, int, int)> rows(SpendResult r) => [for (final g in r.groups) (g.key, g.totalMinor, g.count)];

  final ps = [
    pay('a', DateTime(2026, 11, 1), 1000, payee: 'shop', category: 'food', account: 'card'),
    pay('b', DateTime(2026, 11, 1, 23, 59), 500, payee: 'cafe', category: 'food'),
    pay('c', DateTime(2026, 11, 30, 12), 2000, payee: 'shop', category: 'bills', account: 'bank'),
    pay('d', DateTime(2026, 12), 9999, payee: 'shop'),
    pay('e', DateTime(2026, 11, 5), 7777, flow: MoneyFlow.income),
    pay(
      'f',
      DateTime(2026, 11, 6),
      300,
      category: 'food',
      shares: [Share(personId: 'asha', amountMinor: 100)],
    ),
    pay('t', DateTime(2026, 11, 7), 50000, flow: MoneyFlow.transfer),
  ];

  test('figures over every matching payment', () {
    final r = evaluate(SpendQuery(period: nov), ps);
    expect(r.all.totalMinor, 3800);
    expect(r.all.count, 4);
    expect(r.all.ownMinor, 3700);
    expect(r.all.maxMinor, 2000);
    expect(r.all.minMinor, 300);
    expect(r.all.averageMinor, 950);
    expect(r.all.lastAt, DateTime(2026, 11, 30, 12));
    expect(r.value, 3800);
    expect([for (final p in r.payments) p.id], ['c', 'f', 'b', 'a']);
    expect(r.groups, isEmpty);
  });

  test('measures', () {
    int? v(Measure m, {MoneyFlow? flow = MoneyFlow.spend}) =>
        evaluate(SpendQuery(period: nov, measure: m, flow: flow), ps).value;
    expect(v(Measure.total), 3800);
    expect(v(Measure.count), 4);
    expect(v(Measure.average), 950);
    expect(v(Measure.max), 2000);
    expect(v(Measure.min), 300);
    expect(v(Measure.ownShare), 3700);
    expect(v(Measure.net, flow: null), 7777 - 3800, reason: 'spend and income, never transfers');
    expect(evaluate(SpendQuery(period: Period.month(DateTime(2027)), measure: Measure.average), ps).value, isNull);
    expect(() => SpendQuery(period: nov, measure: Measure.net), throwsA(isA<AssertionError>()));
  });

  test('group by day, week and month: every bucket, in order', () {
    final day = evaluate(SpendQuery(period: nov, groupBy: GroupBy.day), ps);
    expect(day.series, hasLength(30));
    expect(day.series[0], 1500);
    expect(day.series[5], 300);
    expect(day.series[29], 2000);
    expect(day.groups.first.key, '2026-11-01');
    final week = evaluate(SpendQuery(period: nov, groupBy: GroupBy.week), ps);
    // 1 Nov 2026 is a Sunday: the first week is cut to that day.
    expect(week.groups.first.period, Period.custom(DateTime(2026, 11), DateTime(2026, 11, 2)));
    expect(week.series.first, 1500);
    expect(week.series.fold(0, (a, b) => a + b), 3800);
    expect(week.groups.last.period?.end, DateTime(2026, 12));
    final sunday = evaluate(SpendQuery(period: nov, groupBy: GroupBy.week, weekStart: DateTime.sunday), ps);
    expect(sunday.groups.first.period, Period.week(DateTime(2026, 11), firstDay: DateTime.sunday));
    expect(sunday.series.fold(0, (a, b) => a + b), 3800);
    expect(
      SpendQuery(period: nov, groupBy: GroupBy.week, weekStart: DateTime.sunday),
      isNot(SpendQuery(period: nov, groupBy: GroupBy.week)),
    );
    final year = evaluate(SpendQuery(period: Period.year(DateTime(2026)), groupBy: GroupBy.month), ps);
    expect(year.series, [for (var m = 1; m <= 12; m++) m == 11 ? 3800 : (m == 12 ? 9999 : 0)]);
  });

  test('group by category, payee, account and person', () {
    expect(rows(evaluate(SpendQuery(period: nov, groupBy: GroupBy.category), ps)), [
      ('bills', 2000, 1),
      ('food', 1800, 3),
    ]);
    final payees = evaluate(SpendQuery(period: nov, groupBy: GroupBy.payee), ps);
    expect(rows(payees), [('shop', 3000, 2), ('cafe', 500, 1)]);
    expect(payees.groups.first.name, 'shop');
    expect(rows(evaluate(SpendQuery(period: nov, groupBy: GroupBy.payee, top: 1), ps)), [('shop', 3000, 2)]);
    expect(rows(evaluate(SpendQuery(period: nov, groupBy: GroupBy.account), ps)), [
      ('bank', 2000, 1),
      ('card', 1000, 1),
    ]);
    expect(rows(evaluate(SpendQuery(period: nov, groupBy: GroupBy.person), ps)), [('asha', 300, 1)]);
    // Sorted by the measure: by count, food first.
    expect(
      rows(evaluate(SpendQuery(period: nov, groupBy: GroupBy.category, measure: Measure.count), ps)).first.$1,
      'food',
    );
  });

  test('filters, bounds and exclusions', () {
    int total(SpendQuery q) => evaluate(q, ps).all.totalMinor;
    expect(total(SpendQuery(period: nov, categories: {'food'})), 1800);
    expect(total(SpendQuery(period: nov, payees: {'shop', 'cafe'})), 3500);
    expect(total(SpendQuery(period: nov, accounts: {'bank'})), 2000);
    expect(total(SpendQuery(period: nov, person: 'asha')), 300);
    expect(total(SpendQuery(period: nov, person: 'ravi')), 0);
    expect(total(SpendQuery(period: nov, excludeCategories: {'bills'})), 1800);
    expect(total(SpendQuery(period: nov, excludePayees: {'shop'})), 800);
    expect(total(SpendQuery(period: nov, excludeAccounts: {'card'})), 2800);
    expect(total(SpendQuery(period: nov, minMinor: 500)), 3500);
    expect(total(SpendQuery(period: nov, minMinor: 500, maxMinor: 1000)), 1500);
    expect(total(SpendQuery(period: nov, flow: MoneyFlow.transfer)), 50000);
  });

  test('value equality and a stable description', () {
    final a = SpendQuery(period: nov, categories: {'food', 'bills'}, minMinor: 500, groupBy: GroupBy.payee, top: 3);
    final b = SpendQuery(
      period: Period.month(DateTime(2026, 11, 20)),
      categories: {'bills', 'food'},
      minMinor: 500,
      groupBy: GroupBy.payee,
      top: 3,
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(SpendQuery(period: nov)));
    expect(a.describe(), 'spend; total; 2026-11; category in {bills, food}; amount >= 500; by payee; top 3');
    expect(
      SpendQuery(
        period: Period.day(DateTime(2026, 12, 3)),
        flow: null,
        measure: Measure.net,
        excludePayees: {'rent'},
      ).describe(),
      'spend+income; net; 2026-12-03; payee not in {rent}',
    );
  });

  test('property: exact sums, never negative, order independent, deterministic', () {
    final rnd = Random(7);
    for (var i = 0; i < 300; i++) {
      final ps = synthetic(rnd, rnd.nextInt(80), from: DateTime(2026, 10, 20), to: DateTime(2026, 12, 10));
      for (final by in GroupBy.values) {
        final q = SpendQuery(
          period: nov,
          flow: [MoneyFlow.spend, MoneyFlow.income, null][rnd.nextInt(3)],
          categories: rnd.nextInt(3) == 0 ? {'food', 'bills'} : null,
          person: rnd.nextInt(4) == 0 ? 'asha' : null,
          groupBy: by,
        );
        final r = evaluate(q, ps);
        expect(r.all.totalMinor, ps.where(q.matches).fold(0, (a, p) => a + p.amountMinor));
        expect(r.all.totalMinor, greaterThanOrEqualTo(0));
        expect(r.all.ownMinor, inInclusiveRange(0, r.all.totalMinor));
        expect(r.all.spendMinor + r.all.incomeMinor, r.all.totalMinor);
        final sum = r.series.fold(0, (a, b) => a + b);
        switch (by) {
          case GroupBy.none:
            expect(r.groups, isEmpty);
          case GroupBy.day || GroupBy.week || GroupBy.month || GroupBy.category:
            expect(sum, r.all.totalMinor);
            expect(r.groups.fold(0, (a, g) => a + g.count), r.all.count);
          case GroupBy.payee:
            expect(sum, r.payments.where((p) => p.payeeKey != null).fold(0, (a, p) => a + p.amountMinor));
          case GroupBy.account:
            expect(sum, r.payments.where((p) => p.account != null).fold(0, (a, p) => a + p.amountMinor));
          case GroupBy.person:
            expect(sum, greaterThanOrEqualTo(0));
        }
        expect(r.series.every((d) => d >= 0), isTrue);
        final shuffled = evaluate(q, [...ps]..shuffle(rnd));
        expect(shuffled.groups, r.groups);
        expect(shuffled.all, r.all);
        expect([for (final p in shuffled.payments) p.id], [for (final p in r.payments) p.id]);
      }
    }
  });

  test('UTC payments land on their local day', () {
    final local = DateTime(2026, 11, 1, 2);
    final r = evaluate(SpendQuery(period: nov, groupBy: GroupBy.day), [pay('u', local.toUtc(), 100)]);
    expect(r.series.first, 100);
    expect(r.payments.single.at.isUtc, isFalse);
  });

  test('rejects negative amounts', () {
    expect(() => pay('a', DateTime(2026), -1), throwsArgumentError);
  });
}
