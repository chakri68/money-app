import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final nov = Period.month(DateTime(2026, 11));

  test('totals, count, daily, categories and top payees', () {
    final ps = [
      pay('a', DateTime(2026, 11, 1), 1000, payee: 'shop', category: 'food'),
      pay('b', DateTime(2026, 11, 1, 23, 59), 500, payee: 'cafe', category: 'food'),
      pay('c', DateTime(2026, 11, 30, 12), 2000, payee: 'shop', category: 'bills'),
      pay('d', DateTime(2026, 12), 9999, payee: 'shop'),
      pay('e', DateTime(2026, 11, 5), 7777, flow: MoneyFlow.income),
      pay('f', DateTime(2026, 11, 6), 300, category: 'food'),
    ];
    final r = evaluate(SpendQuery(period: nov), ps);
    expect(r.totalMinor, 3800);
    expect(r.count, 4);
    expect(r.daily, hasLength(30));
    expect(r.daily[0], 1500);
    expect(r.daily[5], 300);
    expect(r.daily[29], 2000);
    expect(r.byCategory, [const Total('bills', 2000, 1), const Total('food', 1800, 3)]);
    expect(r.topPayees, [const Total('shop', 3000, 2, name: 'shop'), const Total('cafe', 500, 1, name: 'cafe')]);
    expect([for (final p in r.payments) p.id], ['c', 'f', 'b', 'a']);
    expect(evaluate(SpendQuery(period: nov, flow: MoneyFlow.income), ps).totalMinor, 7777);
  });

  test('filters', () {
    final ps = [
      pay('a', DateTime(2026, 11, 2), 100, payee: 'x', account: 'card', category: 'food'),
      pay(
        'b',
        DateTime(2026, 11, 3),
        200,
        payee: 'y',
        account: 'bank',
        category: 'bills',
        shares: [Share(personId: 'asha', amountMinor: 100)],
      ),
      pay('c', DateTime(2026, 11, 4), 400),
    ];
    int total(SpendQuery q) => evaluate(q, ps).totalMinor;
    expect(total(SpendQuery(period: nov, categories: {'food'})), 500);
    expect(total(SpendQuery(period: nov, payees: {'x', 'y'})), 300);
    expect(total(SpendQuery(period: nov, accounts: {'bank'})), 200);
    expect(total(SpendQuery(period: nov, person: 'asha')), 200);
    expect(total(SpendQuery(period: nov, person: 'ravi')), 0);
    expect(evaluate(SpendQuery(period: nov, top: 1), ps).topPayees.map((t) => t.key), ['y']);
  });

  test('property: exact sums, never negative, order independent, deterministic', () {
    final rnd = Random(7);
    for (var i = 0; i < 300; i++) {
      final ps = synthetic(rnd, rnd.nextInt(80), from: DateTime(2026, 10, 20), to: DateTime(2026, 12, 10));
      final q = SpendQuery(
        period: nov,
        flow: rnd.nextBool() ? MoneyFlow.spend : MoneyFlow.income,
        categories: rnd.nextInt(3) == 0 ? {'food', 'bills'} : null,
        person: rnd.nextInt(4) == 0 ? 'asha' : null,
        top: 100,
      );
      final r = evaluate(q, ps);
      final expected = ps.where(q.matches).fold(0, (a, p) => a + p.amountMinor);
      expect(r.totalMinor, expected);
      expect(r.totalMinor, greaterThanOrEqualTo(0));
      expect(r.daily.fold(0, (a, b) => a + b), r.totalMinor);
      expect(r.daily.every((d) => d >= 0), isTrue);
      expect(r.byCategory.fold(0, (a, t) => a + t.totalMinor), r.totalMinor);
      expect(r.byCategory.fold(0, (a, t) => a + t.count), r.count);
      final keyed = r.payments.where((p) => p.payeeKey != null).fold(0, (a, p) => a + p.amountMinor);
      expect(r.topPayees.fold(0, (a, t) => a + t.totalMinor), keyed);
      final shuffled = evaluate(q, [...ps]..shuffle(rnd));
      expect(shuffled.byCategory, r.byCategory);
      expect(shuffled.topPayees, r.topPayees);
      expect(shuffled.daily, r.daily);
      expect([for (final p in shuffled.payments) p.id], [for (final p in r.payments) p.id]);
    }
  });

  test('rejects negative amounts', () {
    expect(() => pay('a', DateTime(2026), -1), throwsArgumentError);
  });
}
