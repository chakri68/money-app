import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final at = DateTime(2026, 11, 20);

  test('you paid: they owe you their open parts; money received split: you owe them', () {
    final ps = [
      pay(
        'a',
        at,
        900,
        shares: [
          Share(personId: 'asha', amountMinor: 300),
          Share(personId: 'ravi', amountMinor: 300),
        ],
      ),
      pay('b', at, 600, shares: [Share(personId: 'asha', amountMinor: 200, settled: true)]),
      pay(
        'c',
        at,
        1000,
        flow: MoneyFlow.income,
        shares: [Share(personId: 'ravi', amountMinor: 500)],
      ),
      pay(
        't',
        at,
        1000,
        flow: MoneyFlow.transfer,
        shares: [Share(personId: 'ravi', amountMinor: 500)],
      ),
    ];
    expect(balancesOf(ps), {'asha': 300, 'ravi': -200});
    expect(balanceTotals(balancesOf(ps).values), (owedToYou: 300, youOwe: 200));
  });

  test('someone else paid: you owe them your part; others settle with them', () {
    final ps = [
      pay(
        'trip',
        at,
        1200,
        paidBy: 'rahul',
        shares: [
          Share(personId: 'rahul', amountMinor: 400),
          Share(personId: 'asha', amountMinor: 400),
        ],
      ),
    ];
    expect(balancesOf(ps), {'rahul': -400});
    expect(netBalances(ps), {'me': -400, 'asha': -400, 'rahul': 800});
    expect(settle(netBalances(ps)), [const Transfer('asha', 'rahul', 400), const Transfer('me', 'rahul', 400)]);
  });

  test('property: net balances sum to zero and agree with yours', () {
    final rnd = Random(9);
    const people = ['asha', 'ravi', 'kabir'];
    for (var i = 0; i < 500; i++) {
      final ps = [
        for (var j = 0; j < 1 + rnd.nextInt(8); j++)
          () {
            final amount = rnd.nextInt(100000);
            final shares = [
              for (final p in people)
                if (rnd.nextBool())
                  Share(personId: p, amountMinor: rnd.nextInt(amount ~/ 4 + 1), settled: rnd.nextInt(4) == 0),
            ];
            return pay(
              'p$j',
              at,
              amount,
              flow: rnd.nextInt(4) == 0 ? MoneyFlow.income : MoneyFlow.spend,
              shares: shares,
              paidBy: rnd.nextInt(3) == 0 ? people[rnd.nextInt(3)] : null,
            );
          }(),
      ];
      final net = netBalances(ps);
      expect(net.values.fold(0, (a, b) => a + b), 0);
      // With only your own payments, your view is everyone else's net,
      // signed from your side (they owe you: positive; net: negative).
      final mine = [
        for (final p in ps)
          if (p.paidBy == null) p,
      ];
      final yours = balancesOf(mine)..removeWhere((_, v) => v == 0);
      expect(yours, {
        for (final MapEntry(:key, :value) in netBalances(mine).entries)
          if (key != 'me') key: -value,
      });
      expect(balancesOf([...ps]..shuffle(rnd)), balancesOf(ps));
    }
  });
}
