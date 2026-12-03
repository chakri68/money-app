import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final d1 = DateTime(2026, 11, 1, 20);
  final d2 = DateTime(2026, 11, 2, 20);
  final d3 = DateTime(2026, 11, 3, 9);
  final d4 = DateTime(2026, 11, 4, 9);

  Payment credit(String id, DateTime at, int amount, {MoneyFlow flow = MoneyFlow.income}) =>
      pay(id, at, amount, flow: flow, category: 'income');
  Share part(String who, int amount, {bool settled = false}) =>
      Share(personId: who, amountMinor: amount, settled: settled);

  test('an exact single part is settled; the credit stays income', () {
    final ps = [
      pay('dinner', d1, 300000, shares: [part('ravi', 100000), part('asha', 100000)]),
      credit('c1', d3, 100000),
    ];
    final out = matchPaybacks(ps, senders: {'c1': 'ravi'});
    expect(out, hasLength(1));
    final m = out.single as ExactPayback;
    expect((m.creditId, m.personId, m.paymentIds.join(), m.whole, m.ambiguous), ('c1', 'ravi', 'dinner', false, false));
    // Matching changes nothing: spend and income are what they were.
    final q = evaluate(SpendQuery(period: Period.month(d1)), ps).all.totalMinor;
    expect(q, 300000);
  });

  test('only exact amounts settle; a part or overpayment is a suggestion', () {
    final ps = [
      pay('dinner', d1, 300000, shares: [part('ravi', 100000)]),
      pay('cab', d2, 60000, shares: [part('ravi', 30000)]),
      credit('part', d3, 50000),
      credit('over', d4, 200000),
    ];
    final out = matchPaybacks(ps, senders: {'part': 'ravi', 'over': 'ravi'});
    expect(out.map((m) => m.runtimeType), [InexactPayback, InexactPayback]);
    expect((out.first as InexactPayback).owedMinor, 130000);
  });

  test('the whole balance settles every open part between you when no single part matches', () {
    final ps = [
      pay('dinner', d1, 300000, shares: [part('ravi', 100000)]),
      pay('cab', d2, 60000, shares: [part('ravi', 30000)]),
      // Money received and split: you owe Ravi 20000 of it.
      pay('refund', d2, 40000, flow: MoneyFlow.income, shares: [part('ravi', 20000)]),
      credit('c', d3, 110000),
    ];
    final m = matchPaybacks(ps, senders: {'c': 'ravi'}).single as ExactPayback;
    expect(m.whole, isTrue);
    expect(m.paymentIds, ['dinner', 'cab', 'refund']);
  });

  test('a single matching part wins over the whole balance', () {
    final ps = [
      pay('dinner', d1, 300000, shares: [part('ravi', 100000)]),
      credit('c', d3, 100000),
    ];
    final m = matchPaybacks(ps, senders: {'c': 'ravi'}).single as ExactPayback;
    expect((m.whole, m.paymentIds.join()), (false, 'dinner'));
  });

  test('two open parts of the same amount: the oldest, and it says so', () {
    final ps = [
      pay('later', d2, 200000, shares: [part('ravi', 100000)]),
      pay('older', d1, 200000, shares: [part('ravi', 100000)]),
      credit('c', d3, 100000),
    ];
    final m = matchPaybacks(ps, senders: {'c': 'ravi'}).single as ExactPayback;
    expect((m.paymentIds.join(), m.sameAmount, m.ambiguous), ('older', 2, true));
  });

  test('each credit settles at most one part, and a part is taken once', () {
    final ps = [
      pay('older', d1, 200000, shares: [part('ravi', 100000)]),
      pay('later', d2, 200000, shares: [part('ravi', 100000)]),
      credit('c1', d3, 100000),
      credit('c2', d4, 100000),
      credit('c3', d4.add(const Duration(hours: 1)), 100000),
    ];
    final out = matchPaybacks(ps, senders: {'c1': 'ravi', 'c2': 'ravi', 'c3': 'ravi'});
    expect([for (final m in out) '${m.creditId}:${(m as ExactPayback).paymentIds.join()}'], ['c1:older', 'c2:later']);
  });

  test('a settled part is never touched', () {
    final ps = [
      pay('dinner', d1, 300000, shares: [part('ravi', 100000, settled: true)]),
      credit('c', d3, 100000),
    ];
    expect(matchPaybacks(ps, senders: {'c': 'ravi'}), isEmpty);
  });

  test('the credit must come after the payment it settles', () {
    final ps = [
      pay('dinner', d3, 300000, shares: [part('ravi', 100000)]),
      credit('c', d2, 100000),
    ];
    final out = matchPaybacks(ps, senders: {'c': 'ravi'});
    expect(out.single, isA<InexactPayback>());
  });

  test('transfers, unknown senders, skipped, split and early credits are ignored', () {
    final ps = [
      pay('dinner', d1, 300000, shares: [part('ravi', 100000)]),
      credit('transfer', d3, 100000, flow: MoneyFlow.transfer),
      credit('unknown', d3, 100000),
      credit('skipped', d3, 100000),
      credit('early', d2.add(const Duration(hours: 1)), 100000),
      pay('split-credit', d3, 200000, flow: MoneyFlow.income, shares: [part('asha', 100000)]),
    ];
    final out = matchPaybacks(
      ps,
      senders: {'transfer': 'ravi', 'skipped': 'ravi', 'early': 'ravi', 'split-credit': 'ravi'},
      skip: {'skipped'},
      since: DateTime(2026, 11, 3),
    );
    expect(out, isEmpty);
  });

  test('someone who owes nothing: no suggestion', () {
    final ps = [credit('c', d3, 100000)];
    expect(matchPaybacks(ps, senders: {'c': 'ravi'}), isEmpty);
  });

  test('a payment they paid for you blocks the whole-balance settle', () {
    final ps = [
      pay('dinner', d1, 300000, shares: [part('ravi', 200000)]),
      pay('movie', d2, 100000, paidBy: 'ravi', shares: [part('ravi', 50000)]),
      credit('c', d3, 150000),
    ];
    expect(matchPaybacks(ps, senders: {'c': 'ravi'}).single, isA<InexactPayback>());
  });

  test('property: exact only, each part once, never settled, after its payment, order-independent', () {
    final rnd = Random(13);
    for (var round = 0; round < 300; round++) {
      final people = ['asha', 'ravi', 'meera'];
      final amounts = [10000, 25000, 50000, 75000];
      final ps = <Payment>[];
      final senders = <String, String>{};
      for (var i = 0; i < 12; i++) {
        final at = DateTime(2026, 11, 1).add(Duration(hours: rnd.nextInt(24 * 20)));
        if (rnd.nextBool()) {
          ps.add(
            pay(
              'p$i',
              at,
              200000,
              shares: [
                for (final who in people)
                  if (rnd.nextInt(3) == 0)
                    part(who, amounts[rnd.nextInt(amounts.length)], settled: rnd.nextInt(5) == 0),
              ],
            ),
          );
        } else {
          ps.add(credit('c$i', at, amounts[rnd.nextInt(amounts.length)] * (rnd.nextInt(4) == 0 ? 2 : 1)));
          if (rnd.nextInt(4) != 0) senders['c$i'] = people[rnd.nextInt(people.length)];
        }
      }
      final out = matchPaybacks(ps, senders: senders);
      final shuffled = matchPaybacks([...ps]..shuffle(rnd), senders: senders);
      expect(shuffled.map((m) => m.toString()), out.map((m) => m.toString()));
      final byId = {for (final p in ps) p.id: p};
      final seenCredits = <String>{};
      final seenParts = <(String, String)>{};
      for (final m in out) {
        expect(seenCredits.add(m.creditId), isTrue);
        final c = byId[m.creditId]!;
        expect(m.personId, senders[c.id]);
        if (m is! ExactPayback) continue;
        var sum = 0;
        for (final id in m.paymentIds) {
          final p = byId[id]!;
          final s = p.shares.firstWhere((s) => s.personId == m.personId);
          expect(s.settled, isFalse);
          expect(p.at.isBefore(c.at), isTrue);
          expect(seenParts.add((id, m.personId)), isTrue);
          sum += p.flow == MoneyFlow.spend ? s.amountMinor : -s.amountMinor;
        }
        if (!m.whole) expect(m.paymentIds, hasLength(1));
        expect(sum, c.amountMinor);
      }
    }
  });
}
