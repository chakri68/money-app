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

  group('part payments', () {
    test('a share keeps what was paid; settled means paid in full; nothing outside 0..amount', () {
      final s = Share(personId: 'ravi', amountMinor: 1000, paidMinor: 400);
      expect((s.openMinor, s.settled), (600, false));
      expect(Share(personId: 'ravi', amountMinor: 1000, settled: true).paidMinor, 1000);
      expect(() => Share(personId: 'ravi', amountMinor: 1000, paidMinor: -1), throwsArgumentError);
      expect(() => Share(personId: 'ravi', amountMinor: 1000, paidMinor: 1001), throwsArgumentError);
    });

    test('balances count only what is open; a part paid in part matches its remainder exactly', () {
      final ps = [
        pay('dinner', d1, 300000, shares: [Share(personId: 'ravi', amountMinor: 100000, paidMinor: 50000)]),
        credit('c1', d3, 50000),
      ];
      expect(balancesOf(ps), {'ravi': 50000});
      expect(netBalances(ps), {'ravi': -50000, 'me': 50000});
      final m = matchPaybacks(ps, senders: {'c1': 'ravi'}).single as ExactPayback;
      expect(m.parts, {'dinner': 50000});
      expect(m.whole, isFalse);
    });

    test('a whole match pays what is open of each part', () {
      final ps = [
        pay('dinner', d1, 300000, shares: [Share(personId: 'ravi', amountMinor: 100000, paidMinor: 30000)]),
        pay('cab', d2, 40000, shares: [part('ravi', 20000)]),
        credit('c1', d3, 90000),
      ];
      final m = matchPaybacks(ps, senders: {'c1': 'ravi'}).single as ExactPayback;
      expect(m.parts, {'dinner': 70000, 'cab': 20000});
      expect(m.whole, isTrue);
    });

    test('applyPayment: oldest first, never more than open, the rest left over', () {
      var a = applyPayment([('dinner', 1000), ('cab', 500)], 1200);
      expect(a.applied, {'dinner': 1000, 'cab': 200});
      expect((a.leftMinor, a.appliedMinor), (0, 1200));
      a = applyPayment([('dinner', 1000), ('done', 0), ('cab', 500)], 1700);
      expect(a.applied, {'dinner': 1000, 'cab': 500});
      expect(a.leftMinor, 200);
      a = applyPayment([('dinner', 1000)], 0);
      expect(a.applied, isEmpty);
      expect(a.leftMinor, 0);
    });

    test('property: balance is the sum of amount less paid, applying a payment moves it by exactly what was '
        'applied, and taking it back round-trips', () {
      final rnd = Random(55);
      for (var round = 0; round < 500; round++) {
        final people = ['asha', 'ravi', 'meera'];
        final paid = <(String, String), int>{};
        final amounts = <(String, String), int>{};
        final ps = <Payment>[];
        for (var i = 0; i < 1 + rnd.nextInt(6); i++) {
          final shares = <Share>[];
          for (final who in people) {
            if (rnd.nextBool()) continue;
            final amount = rnd.nextInt(5000);
            final p = rnd.nextInt(3) == 0 ? amount : rnd.nextInt(amount + 1);
            amounts[('p$i', who)] = amount;
            paid[('p$i', who)] = p;
            shares.add(Share(personId: who, amountMinor: amount, paidMinor: p));
          }
          ps.add(pay('p$i', d1.add(Duration(hours: i)), 20000, shares: shares));
        }
        List<Payment> build() => [
          for (final p in ps)
            pay(
              p.id,
              p.at,
              p.amountMinor,
              shares: [
                for (final s in p.shares)
                  Share(personId: s.personId, amountMinor: s.amountMinor, paidMinor: paid[(p.id, s.personId)]!),
              ],
            ),
        ];
        int expected(String who) => [
          for (final MapEntry(:key, :value) in amounts.entries)
            if (key.$2 == who) value - paid[key]!,
        ].fold(0, (a, b) => a + b);
        final before = balancesOf(build());
        for (final who in people) {
          expect(before[who] ?? 0, expected(who), reason: 'round $round');
          expect(before[who] ?? 0, greaterThanOrEqualTo(0));
        }
        final who = people[rnd.nextInt(3)];
        final open = [
          for (final p in ps)
            if (amounts[(p.id, who)] case final a?) (p.id, a - paid[(p.id, who)]!),
        ];
        final money = rnd.nextInt(8000);
        final applied = applyPayment(open, money);
        expect(applied.appliedMinor + applied.leftMinor, money);
        applied.applied.forEach((id, m) => paid[(id, who)] = paid[(id, who)]! + m);
        final after = balancesOf(build());
        expect((before[who] ?? 0) - (after[who] ?? 0), applied.appliedMinor, reason: 'round $round');
        expect(applied.leftMinor == 0 || (after[who] ?? 0) == 0, isTrue, reason: 'left over only when all paid');
        for (final MapEntry(:key, :value) in paid.entries) {
          expect(value, inInclusiveRange(0, amounts[key]!));
        }
        // Undo: take back exactly what was applied.
        applied.applied.forEach((id, m) => paid[(id, who)] = paid[(id, who)]! - m);
        expect(balancesOf(build()), before, reason: 'round $round');
      }
    });
  });

  group('groups (T14)', () {
    test('a group line paid exactly settles that line; parts of group payments are never matched one by one', () {
      // Ravi's dinner part sits in a group whose plan netted it: only his
      // line (₹400 in the trip) and his loose cab part (₹1,000) are owed.
      final ps = [
        pay('cab', d2, 200000, shares: [part('ravi', 100000)]),
        credit('c1', d3, 100000),
        credit('c2', d4, 40000),
      ];
      final out = matchPaybacks(
        ps,
        senders: {'c1': 'ravi', 'c2': 'ravi'},
        groupLines: [GroupLine(groupId: 'g1', personId: 'ravi', amountMinor: 40000, latestAt: d1)],
      );
      expect((out[0] as ExactPayback).paymentIds, ['cab']);
      final g = out[1] as GroupPayback;
      expect((g.creditId, g.groupId), ('c2', 'g1'));
    });

    test('a line is settled once; two lines with the amount are a suggestion naming the groups', () {
      final ps = [credit('c1', d3, 40000), credit('c2', d4, 40000), credit('c3', d4.add(const Duration(hours: 1)), 5)];
      final out = matchPaybacks(
        ps,
        senders: {'c1': 'ravi', 'c2': 'ravi', 'c3': 'ravi'},
        groupLines: [GroupLine(groupId: 'g1', personId: 'ravi', amountMinor: 40000, latestAt: d1)],
      );
      expect(out.map((m) => m.runtimeType), [GroupPayback], reason: 'settled by c1, Ravi owes nothing more');
      final two =
          matchPaybacks(
                [credit('c', d3, 40000)],
                senders: {'c': 'ravi'},
                groupLines: [
                  GroupLine(groupId: 'g1', personId: 'ravi', amountMinor: 40000, latestAt: d1),
                  GroupLine(groupId: 'g2', personId: 'ravi', amountMinor: 40000, latestAt: d1),
                ],
              ).single
              as InexactPayback;
      expect(two.owedMinor, 80000);
      expect(two.groupIds, ['g1', 'g2']);
    });

    test(
      'R1: money from before the line\'s latest entry never settles it by itself: a suggestion naming the group',
      () {
        final out = matchPaybacks(
          [credit('c', d2, 40000)],
          senders: {'c': 'ravi'},
          groupLines: [
            GroupLine(groupId: 'g1', personId: 'ravi', amountMinor: 40000, latestAt: d3),
            const GroupLine(groupId: 'g2', personId: 'asha', amountMinor: 40000),
          ],
        );
        final m = out.single as InexactPayback;
        expect(m.groupIds, ['g1']);
        expect(m.owedMinor, 40000);
        final unknown = matchPaybacks(
          [credit('c', d4, 40000)],
          senders: {'c': 'ravi'},
          groupLines: const [GroupLine(groupId: 'g1', personId: 'ravi', amountMinor: 40000)],
        );
        expect(unknown.single, isA<InexactPayback>(), reason: 'no time known: never by itself');
      },
    );
  });
}
