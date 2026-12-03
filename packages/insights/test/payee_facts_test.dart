// Synthetic payees and amounts only.
import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  test('count, first, last, median and last amount per payee and flow', () {
    final facts = payeeFacts([
      pay('a', DateTime(2026, 11, 3), 300, payee: 'shop a'),
      pay('b', DateTime(2026, 11, 1), 100, payee: 'shop a'),
      pay('c', DateTime(2026, 11, 2), 1000, payee: 'shop a'),
      pay('d', DateTime(2026, 11, 4), 5000, payee: 'shop a', flow: MoneyFlow.income),
      pay('e', DateTime(2026, 11, 4), 7, payee: null),
    ]);
    expect(facts.keys.toSet(), {(MoneyFlow.spend, 'shop a'), (MoneyFlow.income, 'shop a')});
    expect(
      facts[(MoneyFlow.spend, 'shop a')],
      PayeeFacts(
        count: 3,
        firstAt: DateTime(2026, 11, 1),
        lastAt: DateTime(2026, 11, 3),
        usualMinor: 300,
        lastMinor: 300,
        lastCategory: 'food',
      ),
    );
    expect(facts[(MoneyFlow.income, 'shop a')]!.count, 1);
  });

  test('independent of input order', () {
    final rnd = Random(7);
    final ps = synthetic(rnd, 300, from: DateTime(2026, 1, 1), to: DateTime(2026, 6, 1));
    final once = payeeFacts(ps);
    for (var i = 0; i < 5; i++) {
      expect(payeeFacts([...ps]..shuffle(rnd)), once);
    }
  });

  group('last category and account', () {
    test('the newest payment, and the newest that names an account', () {
      final f = payeeFacts([
        pay('a', DateTime(2026, 11, 1), 100, payee: 'shop a', account: 'card 1', category: 'food'),
        pay('b', DateTime(2026, 11, 2), 100, payee: 'shop a', account: 'bank 2', category: 'shopping'),
        pay('c', DateTime(2026, 11, 3), 100, payee: 'shop a', category: 'groceries'),
      ])[(MoneyFlow.spend, 'shop a')]!;
      expect(f.lastCategory, 'groceries');
      expect(f.lastAccount, 'bank 2');
    });
  });

  group('steady amount', () {
    test('needs at least three payments', () {
      expect(steadyAmountOf([18000, 18000]), isNull);
      expect(steadyAmountOf([18000, 18000, 18000]), 18000);
    });

    test('a small spread is steady; a wide one is not', () {
      expect(steadyAmountOf([18000, 18500, 17800, 18000]), 18000);
      expect(steadyAmountOf([10000, 18000, 50000]), isNull);
      expect(steadyAmountOf([10000, 20000, 30000, 40000]), isNull);
    });

    test('one odd amount among the older ones still leaves it steady', () {
      expect(steadyAmountOf([18000, 18000, 90000, 18000, 18000]), 18000);
      expect(steadyAmountOf([100, 900, 100, 100, 100]), 100);
    });

    test('the newest payment must agree: no old price after a change', () {
      expect(steadyAmountOf([100, 100, 100, 120, 120]), isNull);
      expect(steadyAmountOf([100, 100, 100, 120]), isNull);
      expect(steadyAmountOf([100, 100, 100, 100, 900]), isNull);
      expect(steadyAmountOf([100, 100, 100, 101]), 100, reason: 'a little drift is fine');
    });

    test('only the newest five count', () {
      // Older amounts were different; the newest five agree.
      expect(steadyAmountOf([5000, 90000, 22000, 22000, 22000, 22000, 22000]), 22000);
      // Older amounts agreed; the newest five do not.
      expect(steadyAmountOf([22000, 22000, 22000, 5000, 90000, 40000, 22000, 1000]), isNull);
    });

    test('zero is never suggested', () {
      expect(steadyAmountOf([0, 0, 0]), isNull);
    });

    test('in the facts, from the newest payments by time', () {
      final f = payeeFacts([
        pay('e', DateTime(2026, 11, 5), 12000, payee: 'cafe c'),
        pay('a', DateTime(2026, 10, 1), 99000, payee: 'cafe c'),
        pay('d', DateTime(2026, 11, 4), 12000, payee: 'cafe c'),
        pay('c', DateTime(2026, 11, 3), 12500, payee: 'cafe c'),
        pay('b', DateTime(2026, 10, 2), 1000, payee: 'cafe c'),
        pay('f', DateTime(2026, 11, 6), 11800, payee: 'cafe c'),
      ])[(MoneyFlow.spend, 'cafe c')]!;
      expect(f.steadyMinor, 12000);
    });
  });
}
