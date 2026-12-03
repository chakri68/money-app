// Synthetic amounts and names only.
import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final at = DateTime(2026, 12, 12);
  const me = '';

  /// A trip: you paid dinner (₹900, three ways), Asha paid the hotel
  /// (₹6,000, three ways), Ravi paid part of his dinner share back.
  GroupPayments trip({List<Transfer> settled = const []}) => GroupPayments([
    pay(
      'dinner',
      at,
      90000,
      shares: [
        Share(personId: 'asha', amountMinor: 30000),
        Share(personId: 'ravi', amountMinor: 30000, paidMinor: 10000),
      ],
    ),
    pay(
      'hotel',
      at.add(const Duration(hours: 2)),
      600000,
      paidBy: 'asha',
      shares: [
        Share(personId: 'asha', amountMinor: 200000),
        Share(personId: 'ravi', amountMinor: 200000),
      ],
    ),
  ], settled: settled);

  test('a trip: paid, shares, nets and the plan', () {
    final s = groupSummary(trip(), me: me);
    expect(s.totalMinor, 690000);
    expect(s.paidMinor, {me: 90000, 'asha': 600000});
    expect(s.shareMinor, {me: 230000, 'asha': 230000, 'ravi': 230000});
    // You: owed 300 + 200 open, owe Asha 2,000. Ravi: owes you 200 and Asha 2,000.
    expect(s.net, {me: -150000, 'asha': 370000, 'ravi': -220000});
    expect(s.transfers, [const Transfer('ravi', 'asha', 220000), const Transfer(me, 'asha', 150000)]);
    expect(s.paidMinor.values.fold(0, (a, b) => a + b), s.totalMinor);
    expect(s.shareMinor.values.fold(0, (a, b) => a + b), s.totalMinor);
  });

  test('settled transfers count; a settled group has no plan', () {
    var s = groupSummary(trip(settled: [const Transfer('ravi', 'asha', 220000)]), me: me);
    expect(s.net, {me: -150000, 'asha': 150000});
    expect(s.transfers, [const Transfer(me, 'asha', 150000)]);
    s = groupSummary(
      trip(settled: [const Transfer('ravi', 'asha', 220000), const Transfer(me, 'asha', 150000)]),
      me: me,
    );
    expect(s.net, isEmpty);
    expect(s.transfers, isEmpty);
    expect(s.totalMinor, 690000);
    expect(() => groupSummary(GroupPayments(const [], settled: [const Transfer('a', 'b', 0)])), throwsArgumentError);
  });

  test('money received and split in a group counts against what was spent', () {
    final s = groupSummary(
      GroupPayments([
        pay('cab', at, 1200, shares: [Share(personId: 'asha', amountMinor: 600)]),
        pay(
          'refund',
          at,
          400,
          flow: MoneyFlow.income,
          shares: [Share(personId: 'asha', amountMinor: 200)],
        ),
        pay(
          'move',
          at,
          9999,
          flow: MoneyFlow.transfer,
          shares: [Share(personId: 'asha', amountMinor: 1)],
        ),
      ]),
      me: me,
    );
    expect(s.totalMinor, 800);
    expect(s.paidMinor, {me: 800});
    expect(s.shareMinor, {me: 400, 'asha': 400});
    expect(s.net, {me: 400, 'asha': -400});
  });

  test('balances with groups: a group counts through its plan, the rest person by person', () {
    final loose = [
      pay('lunch', at, 1000, shares: [Share(personId: 'ravi', amountMinor: 500)]),
    ];
    final b = balancesWithGroups(loose, [trip()], me: me);
    // Ravi's 200 to you is routed: he pays Asha, you pay Asha less.
    expect(b, {'ravi': 500, 'asha': -150000});
    expect(
      balancesWithGroups(loose, [
        trip(settled: [const Transfer(me, 'asha', 150000), const Transfer('ravi', 'asha', 220000)]),
      ], me: me),
      {'ravi': 500, 'asha': 0},
    );
  });

  test('property: nets sum to zero, the plan clears them, your lines are your net', () {
    final rnd = Random(14);
    const people = ['asha', 'ravi', 'kabir', 'meera'];
    for (var i = 0; i < 600; i++) {
      final payments = [
        for (var j = 0; j < 1 + rnd.nextInt(7); j++)
          () {
            final amount = 1 + rnd.nextInt(500000);
            final shares = <Share>[];
            var left = amount;
            for (final p in people) {
              if (!rnd.nextBool() || left == 0) continue;
              final part = rnd.nextInt(left + 1);
              left -= part;
              shares.add(
                Share(personId: p, amountMinor: part, paidMinor: rnd.nextInt(3) == 0 ? rnd.nextInt(part + 1) : 0),
              );
            }
            return pay(
              'p$j',
              at.add(Duration(minutes: j)),
              amount,
              flow: rnd.nextInt(6) == 0 ? MoneyFlow.income : MoneyFlow.spend,
              shares: shares,
              paidBy: rnd.nextInt(2) == 0 ? people[rnd.nextInt(people.length)] : null,
            );
          }(),
      ];
      final settled = [
        for (var k = 0; k < rnd.nextInt(3); k++)
          Transfer([me, ...people][rnd.nextInt(5)], [me, ...people][rnd.nextInt(5)], 1 + rnd.nextInt(100000)),
      ];
      final g = GroupPayments(payments, settled: settled);
      final s = groupSummary(g, me: me);
      expect(s.net.values.fold(0, (a, b) => a + b), 0);
      expect(s.paidMinor.values.fold(0, (a, b) => a + b), s.totalMinor);
      expect(s.shareMinor.values.fold(0, (a, b) => a + b), s.totalMinor);
      final left = {...s.net};
      for (final t in s.transfers) {
        expect(t.amountMinor, greaterThan(0));
        left[t.from] = (left[t.from] ?? 0) + t.amountMinor;
        left[t.to] = (left[t.to] ?? 0) - t.amountMinor;
      }
      expect(left.values.every((v) => v == 0), isTrue, reason: 'every net resolved');
      expect(s.transfers.length, lessThanOrEqualTo(max(s.net.length - 1, 0)));
      // Your lines add up to your net.
      final mine = balancesWithGroups(const [], [g], me: me);
      expect(mine.values.fold(0, (a, b) => a + b), s.net[me] ?? 0);
      // Deterministic, whatever the order.
      final shuffled = GroupPayments([...payments]..shuffle(rnd), settled: [...settled]..shuffle(rnd));
      expect(groupSummary(shuffled, me: me).transfers, s.transfers);
    }
  });

  test('cash basis (ruling a): a group settled through ledger payments costs you exactly your share', () {
    // Your spend and income are what left and reached your account: the
    // payments you made or received in the group (in full), friends paying
    // their parts back, and the plan's lines paid by UPI. Over a settled
    // group, debits − credits is your share of everything: no double count.
    final rnd = Random(7);
    const people = ['asha', 'ravi', 'kabir'];
    for (var i = 0; i < 400; i++) {
      final payments = <Payment>[];
      var debits = 0;
      var credits = 0;
      for (var j = 0; j < 1 + rnd.nextInt(6); j++) {
        final amount = 1 + rnd.nextInt(300000);
        final byYou = rnd.nextBool();
        final income = byYou && rnd.nextInt(5) == 0;
        var left = amount;
        final shares = <Share>[];
        for (final p in people) {
          if (!rnd.nextBool() || left == 0) continue;
          final part = rnd.nextInt(left + 1);
          left -= part;
          // Paid back through the ledger (only on your own payments).
          final paid = byYou && rnd.nextInt(3) == 0 ? rnd.nextInt(part + 1) : 0;
          shares.add(Share(personId: p, amountMinor: part, paidMinor: paid));
          if (income) {
            debits += paid;
          } else {
            credits += paid;
          }
        }
        if (byYou) {
          if (income) {
            credits += amount;
          } else {
            debits += amount;
          }
        }
        payments.add(
          pay(
            'p$j',
            at.add(Duration(minutes: j)),
            amount,
            flow: income ? MoneyFlow.income : MoneyFlow.spend,
            shares: shares,
            paidBy: byYou ? null : people[rnd.nextInt(people.length)],
          ),
        );
      }
      final s = groupSummary(GroupPayments(payments), me: me);
      // Your lines of the plan, paid by UPI.
      for (final t in s.transfers) {
        if (t.from == me) debits += t.amountMinor;
        if (t.to == me) credits += t.amountMinor;
      }
      expect(debits - credits, s.shareMinor[me] ?? 0, reason: 'run $i');
    }
  });
}
