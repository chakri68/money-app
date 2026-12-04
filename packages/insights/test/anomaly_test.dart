import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  // A grocer paid four times at midday, about ₹200 each.
  final history = [
    pay('1', DateTime(2026, 11, 1, 12), 20000, payee: 'grocer'),
    pay('2', DateTime(2026, 11, 8, 12), 22000, payee: 'grocer'),
    pay('3', DateTime(2026, 11, 15, 12), 18000, payee: 'grocer'),
    pay('4', DateTime(2026, 11, 22, 12), 21000, payee: 'grocer'),
  ];
  final noon = DateTime(2026, 12, 1, 12);

  group('new payee', () {
    test('from the minimum (₹2,000 by default)', () {
      final a = scoreUnusual(pay('n', noon, 200000, payee: 'stranger'), history);
      expect(a.reasons, [AnomalyReason.newPayee]);
      expect(a.strongest, AnomalyReason.newPayee);
      expect(a.high, isTrue);
      expect(a.usualMinor, isNull);
      expect(scoreUnusual(pay('n', noon, 199999, payee: 'stranger'), history).high, isFalse);
      expect(
        scoreUnusual(
          pay('n', noon, 50000, payee: 'stranger'),
          history,
          rules: const UnusualRules(newPayeeMinMinor: 50000),
        ).reasons,
        [AnomalyReason.newPayee],
      );
    });

    test('a stored profile is never new, even with no history under its key (renamed)', () {
      expect(scoreUnusual(pay('n', noon, 900000, payee: 'renamed'), history, knownPayee: true).high, isFalse);
    });

    test('no payee key: never new', () {
      expect(scoreUnusual(pay('n', noon, 900000), history).high, isFalse);
    });

    test('only earlier payments are history; income from them does not count', () {
      final later = scoreUnusual(pay('n', DateTime(2026, 10, 1, 12), 900000, payee: 'grocer'), history);
      expect(later.reasons, [AnomalyReason.newPayee]);
      final refund = pay('r', DateTime(2026, 11, 2, 12), 5000, payee: 'shop', flow: MoneyFlow.income);
      expect(scoreUnusual(pay('n', noon, 300000, payee: 'shop'), [refund]).reasons, [AnomalyReason.newPayee]);
    });
  });

  group('far above usual', () {
    test('at least 3x the median and ₹1,000 over it', () {
      // Median 20,500: threshold max(61,500, 1,20,500) = 1,20,500.
      expect(scoreUnusual(pay('n', noon, 120499, payee: 'grocer'), history).high, isFalse);
      final far = scoreUnusual(pay('n', noon, 120500, payee: 'grocer'), history);
      expect(far.reasons, [AnomalyReason.farAboveUsual]);
      expect(far.usualMinor, 20500);
      expect(far.history, 4);
      expect(far.percentOfUsual, 587);
    });

    test('a small usual needs ₹1,000 over it: ₹150 coffees, ₹1,150 is far above', () {
      final cafe = [for (var i = 0; i < 3; i++) pay('c$i', DateTime(2026, 11, 1 + i, 9), 15000, payee: 'cafe')];
      expect(scoreUnusual(pay('n', noon, 114999, payee: 'cafe'), cafe).high, isFalse);
      expect(scoreUnusual(pay('n', noon, 115000, payee: 'cafe'), cafe).reasons, [AnomalyReason.farAboveUsual]);
    });

    test('the multiple is a setting', () {
      final big = [for (var i = 0; i < 3; i++) pay('b$i', DateTime(2026, 11, 1 + i, 12), 1000000, payee: 'big')];
      expect(scoreUnusual(pay('n', noon, 2000000, payee: 'big'), big).high, isFalse);
      expect(
        scoreUnusual(pay('n', noon, 2000000, payee: 'big'), big, rules: const UnusualRules(multiple: 2)).reasons,
        [AnomalyReason.farAboveUsual],
      );
    });

    test('needs 3 earlier payments', () {
      expect(scoreUnusual(pay('n', noon, 900000, payee: 'grocer'), history.take(2)).high, isFalse);
    });

    test('accepted up to an amount: only a larger one is unusual again', () {
      final fine = FineReasons(
        reasons: {AnomalyReason.farAboveUsual},
        acceptedMinor: {AnomalyReason.farAboveUsual: 150000},
      );
      expect(scoreUnusual(pay('n', noon, 150000, payee: 'grocer'), history, fine: fine).high, isFalse);
      expect(scoreUnusual(pay('n', noon, 150001, payee: 'grocer'), history, fine: fine).reasons, [
        AnomalyReason.farAboveUsual,
      ]);
      // A flag with no amount covers nothing.
      final bare = FineReasons(reasons: {AnomalyReason.farAboveUsual});
      expect(scoreUnusual(pay('n', noon, 150000, payee: 'grocer'), history, fine: bare).high, isTrue);
    });
  });

  group('price change', () {
    final plan = [for (var i = 0; i < 4; i++) pay('s$i', DateTime(2026, 8 + i, 5, 12), 14900, payee: 'stream')];

    test('a subscription renewing higher is a price change, not far above usual', () {
      final a = scoreUnusual(pay('n', DateTime(2026, 12, 5, 12), 149900, payee: 'stream'), plan, priceBeforeMinor: 14900);
      expect(a.reasons, [AnomalyReason.priceChange]);
      expect(a.previousMinor, 14900);
      // Without the subscription fact it is far above usual.
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 5, 12), 149900, payee: 'stream'), plan).reasons, [
        AnomalyReason.farAboveUsual,
      ]);
    });

    test('a small rise is told too; a drop is not', () {
      expect(
        scoreUnusual(pay('n', DateTime(2026, 12, 5, 12), 19900, payee: 'stream'), plan, priceBeforeMinor: 14900).reasons,
        [AnomalyReason.priceChange],
      );
      expect(
        scoreUnusual(pay('n', DateTime(2026, 12, 5, 12), 9900, payee: 'stream'), plan, priceBeforeMinor: 14900).high,
        isFalse,
      );
    });

    test('accepted at the new price', () {
      final fine = FineReasons(
        reasons: {AnomalyReason.priceChange},
        acceptedMinor: {AnomalyReason.priceChange: 19900},
      );
      final a = scoreUnusual(
        pay('n', DateTime(2026, 12, 5, 12), 19900, payee: 'stream'),
        plan,
        priceBeforeMinor: 14900,
        fine: fine,
      );
      expect(a.high, isFalse);
    });
  });

  group('odd hour', () {
    test('00:30 to 05:00, from ₹500', () {
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 0, 29), 90000, payee: 'grocer'), history).high, isFalse);
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 0, 30), 90000, payee: 'grocer'), history).reasons, [
        AnomalyReason.oddHour,
      ]);
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 4, 59), 50000, payee: 'grocer'), history).reasons, [
        AnomalyReason.oddHour,
      ]);
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 5), 90000, payee: 'grocer'), history).high, isFalse);
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 3), 49999, payee: 'grocer'), history).high, isFalse);
    });

    test('off by setting; never for a date-only payment', () {
      final night = pay('n', DateTime(2026, 12, 1, 3), 90000, payee: 'grocer');
      expect(scoreUnusual(night, history, rules: const UnusualRules(oddHour: false)).high, isFalse);
      final dateOnly = Payment(
        id: 'n',
        at: DateTime(2026, 12, 1, 3),
        amountMinor: 90000,
        flow: MoneyFlow.spend,
        category: 'food',
        payeeKey: 'grocer',
        timeKnown: false,
      );
      expect(scoreUnusual(dateOnly, history).high, isFalse);
    });

    test('UTC times are read as local', () {
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 3).toUtc(), 90000, payee: 'grocer'), history).reasons, [
        AnomalyReason.oddHour,
      ]);
    });

    test('a payee usually paid at night (2 earlier night payments) is not unusual then', () {
      final bakery = [
        pay('b1', DateTime(2026, 11, 3, 2), 30000, payee: 'night bakery'),
        pay('b2', DateTime(2026, 11, 10, 3), 30000, payee: 'night bakery'),
        pay('b3', DateTime(2026, 11, 12, 18), 30000, payee: 'night bakery'),
      ];
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 3), 60000, payee: 'night bakery'), bakery).high, isFalse);
      expect(
        scoreUnusual(pay('n', DateTime(2026, 12, 1, 3), 60000, payee: 'night bakery'), bakery.skip(1)).reasons,
        [AnomalyReason.oddHour],
      );
    });

    test('allowed at night by the user', () {
      final fine = FineReasons(reasons: {AnomalyReason.oddHour});
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 3), 90000, payee: 'grocer'), history, fine: fine).high, isFalse);
    });
  });

  group('duplicate', () {
    test('same payee and amount within 10 minutes', () {
      final first = pay('a', DateTime(2026, 12, 1, 12), 55000, payee: 'grocer');
      final second = pay('b', DateTime(2026, 12, 1, 12, 10), 55000, payee: 'grocer');
      final a = scoreUnusual(second, [...history, first]);
      expect(a.reasons, [AnomalyReason.duplicate]);
      expect(a.duplicateOf, 'a');
      // The first one is not a duplicate of the later one.
      expect(scoreUnusual(first, [...history, second]).high, isFalse);
    });

    test('not after 10 minutes, nor another amount or payee', () {
      final first = pay('a', DateTime(2026, 12, 1, 12), 55000, payee: 'grocer');
      expect(scoreUnusual(pay('b', DateTime(2026, 12, 1, 12, 11), 55000, payee: 'grocer'), [first]).high, isFalse);
      expect(scoreUnusual(pay('b', DateTime(2026, 12, 1, 12, 5), 55001, payee: 'grocer'), [first]).high, isFalse);
      expect(
        scoreUnusual(pay('b', DateTime(2026, 12, 1, 12, 5), 55000, payee: 'other'), [first], knownPayee: true).high,
        isFalse,
      );
    });

    test('a bill and its retry the ledger merged are one payment: nothing to flag', () {
      final merged = pay('a', DateTime(2026, 12, 1, 12), 55000, payee: 'grocer');
      expect(scoreUnusual(merged, [...history, merged]).high, isFalse);
    });

    test('from ₹500: two ₹10 teas are not a duplicate', () {
      final a = pay('a', DateTime(2026, 12, 1, 12), 1000, payee: 'tea stall');
      final b = pay('b', DateTime(2026, 12, 1, 12, 2), 1000, payee: 'tea stall');
      expect(scoreUnusual(b, [a], knownPayee: true).high, isFalse);
      final c = pay('c', DateTime(2026, 12, 1, 12), 50000, payee: 'tea stall');
      final d = pay('d', DateTime(2026, 12, 1, 12, 2), 50000, payee: 'tea stall');
      expect(scoreUnusual(d, [c], knownPayee: true).reasons, [AnomalyReason.duplicate]);
    });

    test('a charge, its refund and a retry are not a duplicate', () {
      final a = pay('a', DateTime(2026, 12, 1, 12), 60000, payee: 'shop');
      final refund = pay('r', DateTime(2026, 12, 1, 12, 3), 60000, payee: 'shop', flow: MoneyFlow.income);
      final retry = pay('b', DateTime(2026, 12, 1, 12, 5), 60000, payee: 'shop');
      expect(scoreUnusual(retry, [a, refund], knownPayee: true).high, isFalse);
      // A refund of another amount, or before the first charge, does not count.
      final other = pay('r', DateTime(2026, 12, 1, 12, 3), 1000, payee: 'shop', flow: MoneyFlow.income);
      expect(scoreUnusual(retry, [a, other], knownPayee: true).reasons, [AnomalyReason.duplicate]);
      final before = pay('r', DateTime(2026, 12, 1, 11), 60000, payee: 'shop', flow: MoneyFlow.income);
      expect(scoreUnusual(retry, [a, before], knownPayee: true).reasons, [AnomalyReason.duplicate]);
    });

    test('one refund takes back one charge: two charges, a refund, then a third is a duplicate', () {
      final a = pay('a', DateTime(2026, 12, 1, 12), 60000, payee: 'shop');
      final b = pay('b', DateTime(2026, 12, 1, 12, 1), 60000, payee: 'shop');
      final refund = pay('r', DateTime(2026, 12, 1, 12, 3), 60000, payee: 'shop', flow: MoneyFlow.income);
      final c = pay('c', DateTime(2026, 12, 1, 12, 5), 60000, payee: 'shop');
      final scored = scoreUnusual(c, [a, b, refund], knownPayee: true);
      expect(scored.reasons, [AnomalyReason.duplicate]);
      expect(scored.duplicateOf, 'b');
      // A charge refunded, then a new one, then a repeat of the new one.
      final refundA = pay('r', DateTime(2026, 12, 1, 12, 0, 30), 60000, payee: 'shop', flow: MoneyFlow.income);
      expect(scoreUnusual(c, [a, refundA, b], knownPayee: true).reasons, [AnomalyReason.duplicate]);
    });

    test('date-only payments are never duplicates', () {
      Payment dated(String id) => Payment(
        id: id,
        at: DateTime(2026, 12, 1),
        amountMinor: 60000,
        flow: MoneyFlow.spend,
        category: 'food',
        payeeKey: 'shop',
        timeKnown: false,
      );
      expect(scoreUnusual(dated('b'), [dated('a')], knownPayee: true).high, isFalse);
    });

    test('accepted repeats cover up to the amount: a ₹99,000 double charge still alerts', () {
      final fine = FineReasons(reasons: {AnomalyReason.duplicate}, acceptedMinor: {AnomalyReason.duplicate: 59900});
      Payment twice(String id, int amount, int minute) =>
          pay(id, DateTime(2026, 12, 1, 12, minute), amount, payee: 'big shop');
      expect(scoreUnusual(twice('b', 59900, 2), [twice('a', 59900, 0)], knownPayee: true, fine: fine).high, isFalse);
      expect(
        scoreUnusual(twice('b', 9900000, 2), [twice('a', 9900000, 0)], knownPayee: true, fine: fine).reasons,
        [AnomalyReason.duplicate],
      );
      // A flag with no amount covers nothing.
      final bare = FineReasons(reasons: {AnomalyReason.duplicate});
      expect(scoreUnusual(twice('b', 59900, 2), [twice('a', 59900, 0)], knownPayee: true, fine: bare).high, isTrue);
    });

    test('a new payee charged twice: new, then a duplicate', () {
      final first = pay('a', DateTime(2026, 12, 1, 12), 300000, payee: 'stranger');
      final second = pay('b', DateTime(2026, 12, 1, 12, 2), 300000, payee: 'stranger');
      expect(scoreUnusual(first, [first, second]).reasons, [AnomalyReason.newPayee]);
      expect(scoreUnusual(second, [first, second]).reasons, [AnomalyReason.duplicate]);
    });
  });

  test('reasons are listed strongest first', () {
    final first = pay('a', DateTime(2026, 12, 1, 2, 58), 300000, payee: 'stranger');
    final second = pay('b', DateTime(2026, 12, 1, 3), 300000, payee: 'stranger');
    expect(scoreUnusual(first, [first, second]).reasons, [AnomalyReason.newPayee, AnomalyReason.oddHour]);
    expect(scoreUnusual(second, [first, second]).reasons, [AnomalyReason.duplicate, AnomalyReason.oddHour]);
  });

  test('transfers (card bills), income, refunds and payments someone else made never score', () {
    for (final flow in [MoneyFlow.transfer, MoneyFlow.income]) {
      expect(scoreUnusual(pay('n', DateTime(2026, 12, 1, 3), 9000000, payee: 'stranger', flow: flow), history).high, isFalse);
    }
    final paidByFriend = pay('n', DateTime(2026, 12, 1, 3), 9000000, payee: 'stranger', paidBy: 'asha');
    expect(scoreUnusual(paidByFriend, history).high, isFalse);
  });

  group('properties', () {
    final from = DateTime(2026, 1, 1);
    final to = DateTime(2026, 12, 1);

    test('transfers never score; results do not depend on the history order', () {
      final rnd = Random(17);
      for (var round = 0; round < 30; round++) {
        final ps = synthetic(rnd, 60, from: from, to: to);
        for (final p in ps) {
          final a = scoreUnusual(p, ps);
          if (p.flow != MoneyFlow.spend) expect(a.high, isFalse);
          final b = scoreUnusual(p, [...ps]..shuffle(rnd));
          expect(b.reasons, a.reasons);
          expect((b.usualMinor, b.history, b.duplicateOf), (a.usualMinor, a.history, a.duplicateOf));
        }
      }
    });

    test('more older evidence never makes a payment new or odd-hour when it was not', () {
      final rnd = Random(23);
      const rules = UnusualRules(newPayeeMinMinor: 1000, oddHourMinMinor: 1000);
      for (var round = 0; round < 30; round++) {
        final ps = synthetic(rnd, 80, from: from, to: to);
        final cut = rnd.nextInt(ps.length);
        final less = ps.take(cut).toList();
        for (final p in ps) {
          // Only history older than the duplicate window is added.
          final older = [
            for (final h in ps)
              if (p.at.difference(h.at) > rules.duplicateWindow) h,
          ];
          final fewer = [
            for (final h in less)
              if (p.at.difference(h.at) > rules.duplicateWindow) h,
          ];
          final withLess = scoreUnusual(p, fewer, rules: rules).reasons.toSet();
          final withMore = scoreUnusual(p, older, rules: rules).reasons.toSet();
          for (final r in [AnomalyReason.newPayee, AnomalyReason.oddHour]) {
            if (withMore.contains(r)) expect(withLess, contains(r), reason: '$r appeared with more history');
          }
        }
      }
    });

    test('a payee with fewer than 3 earlier payments is never far above usual', () {
      final rnd = Random(29);
      for (var round = 0; round < 30; round++) {
        final ps = synthetic(rnd, 40, from: from, to: to);
        for (final p in ps) {
          final a = scoreUnusual(p, ps);
          if (a.history < 3) expect(a.reasons, isNot(contains(AnomalyReason.farAboveUsual)));
        }
      }
    });
  });
}
