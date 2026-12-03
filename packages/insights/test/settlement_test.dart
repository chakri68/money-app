import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

void main() {
  test('largest debtor pays largest creditor', () {
    expect(settle({'a': 300, 'b': -200, 'c': -100}), [const Transfer('b', 'a', 200), const Transfer('c', 'a', 100)]);
    expect(settle({}), isEmpty);
    expect(settle({'a': 0}), isEmpty);
  });

  test('rejects balances that do not sum to zero', () {
    expect(() => settle({'a': 1}), throwsArgumentError);
  });

  test('property: settles everyone exactly, at most n - 1 transfers, deterministic', () {
    final rnd = Random(5);
    for (var i = 0; i < 3000; i++) {
      final n = 1 + rnd.nextInt(9);
      final balances = <String, int>{};
      for (var j = 0; j < n - 1; j++) {
        balances['p$j'] = rnd.nextInt(3) == 0 ? 0 : rnd.nextInt(2000001) - 1000000;
      }
      balances['p${n - 1}'] = -balances.values.fold(0, (a, b) => a + b);
      final ts = settle(balances);
      final left = {...balances};
      for (final t in ts) {
        expect(t.amountMinor, greaterThan(0));
        expect(t.from, isNot(t.to));
        left[t.from] = left[t.from]! + t.amountMinor;
        left[t.to] = left[t.to]! - t.amountMinor;
      }
      expect(left.values.every((v) => v == 0), isTrue);
      final people = balances.values.where((v) => v != 0).length;
      expect(ts.length, lessThanOrEqualTo(max(people - 1, 0)));
      final shuffled = Map.fromEntries(balances.entries.toList()..shuffle(rnd));
      expect(settle(shuffled), ts);
    }
  });
}
