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
}
