import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  test('a monthly subscription with a price change', () {
    final ps = [
      pay('1', DateTime(2026, 8, 5, 6), 14900, payee: 'stream', category: 'subscriptions'),
      pay('2', DateTime(2026, 9, 5, 6), 14900, payee: 'stream', category: 'subscriptions'),
      pay('3', DateTime(2026, 10, 6, 6), 14900, payee: 'stream', category: 'subscriptions'),
      pay('4', DateTime(2026, 11, 5, 6), 19900, payee: 'stream', category: 'subscriptions'),
    ];
    final r = findRecurrences(ps).single;
    expect(r.cadence, Cadence.monthly);
    expect(r.typicalMinor, 14900);
    expect(r.lastMinor, 19900);
    expect(r.priceChanged, isTrue);
    expect(r.nextAt, DateTime(2026, 12, 5, 6));
    expect(r.paymentIds, ['1', '2', '3', '4']);
    expect(r.confidence, inInclusiveRange(1, 100));
  });

  test('a month-end payment keeps its day after a short month', () {
    final ps = [
      pay('1', DateTime(2026, 10, 31), 5000, payee: 'rent'),
      pay('2', DateTime(2026, 11, 30), 5000, payee: 'rent'),
      pay('3', DateTime(2026, 12, 31), 5000, payee: 'rent'),
      pay('4', DateTime(2027, 1, 31), 5000, payee: 'rent'),
      pay('5', DateTime(2027, 2, 28), 5000, payee: 'rent'),
    ];
    final r = findRecurrences(ps).single;
    expect(r.nextAt, DateTime(2027, 3, 31));
    expect(r.priceChanged, isFalse);
  });

  test('weekly and yearly', () {
    final weekly = [for (var i = 0; i < 4; i++) pay('w$i', DateTime(2026, 11, 2 + 7 * i, 8), 30000, payee: 'maid')];
    final yearly = [
      pay('y1', DateTime(2027, 2, 28), 99900, payee: 'domain'),
      pay('y2', DateTime(2028, 2, 29), 99900, payee: 'domain'),
    ];
    final r = findRecurrences([...weekly, ...yearly]);
    expect(r.map((x) => (x.payeeKey, x.cadence)), [('maid', Cadence.weekly), ('domain', Cadence.yearly)]);
    expect(r.first.nextAt, DateTime(2026, 11, 30, 8));
    expect(r.last.nextAt, DateTime(2029, 2, 28));
  });

  test('irregular gaps, varying amounts, too few or no payee: not recurring', () {
    final ps = [
      pay('1', DateTime(2026, 11, 1), 500, payee: 'cafe'),
      pay('2', DateTime(2026, 11, 3), 500, payee: 'cafe'),
      pay('3', DateTime(2026, 11, 12), 500, payee: 'cafe'),
      pay('4', DateTime(2026, 11, 13), 500, payee: 'cafe'),
      pay('5', DateTime(2026, 9, 1), 1000, payee: 'grocer'),
      pay('6', DateTime(2026, 10, 1), 9000, payee: 'grocer'),
      pay('7', DateTime(2026, 11, 1), 3000, payee: 'grocer'),
      pay('8', DateTime(2026, 10, 1), 100, payee: 'two'),
      pay('9', DateTime(2026, 11, 1), 100, payee: 'two'),
      pay('a', DateTime(2026, 9, 1), 100),
      pay('b', DateTime(2026, 10, 1), 100),
      pay('c', DateTime(2026, 11, 1), 100),
    ];
    expect(findRecurrences(ps), isEmpty);
  });

  test('salary is a recurring income, apart from spend to the same key', () {
    final ps = [
      for (var m = 8; m <= 11; m++)
        pay('s$m', DateTime(2026, m, 1, 10), 18500000, payee: 'employer', flow: MoneyFlow.income),
      pay('x', DateTime(2026, 11, 2), 100, payee: 'employer'),
    ];
    final r = findRecurrences(ps).single;
    expect(r.flow, MoneyFlow.income);
    expect(r.paymentIds, hasLength(4));
  });

  test('property: deterministic and independent of input order', () {
    final rnd = Random(11);
    for (var i = 0; i < 100; i++) {
      final ps = [
        for (var j = 0; j < 6; j++)
          pay('m$j', DateTime(2026, 1 + j, 3 + rnd.nextInt(2)), 10000 + rnd.nextInt(2000), payee: 'k${rnd.nextInt(2)}'),
        ...synthetic(rnd, 30, from: DateTime(2026), to: DateTime(2026, 7)),
      ];
      final a = findRecurrences(ps);
      final b = findRecurrences([...ps]..shuffle(rnd));
      expect(
        [for (final r in b) (r.payeeKey, r.cadence, r.nextAt, r.typicalMinor, r.confidence, r.paymentIds.join())],
        [for (final r in a) (r.payeeKey, r.cadence, r.nextAt, r.typicalMinor, r.confidence, r.paymentIds.join())],
      );
    }
  });
}
