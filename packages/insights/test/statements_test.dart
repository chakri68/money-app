// F4g statement figures: balances "as of" a statement's day, and coverage.
// Synthetic payments only.
import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

Payment pay(String id, DateTime at, int minor, {MoneyFlow flow = MoneyFlow.spend, String account = 'acct:acme:2222'}) =>
    Payment(id: id, at: at, amountMinor: minor, flow: flow, category: 'other', account: account);

void main() {
  group('balance since the statement', () {
    final b = AccountBalance(account: 'acct:acme:2222', day: DateTime(2026, 11, 30, 18), balanceMinor: 8435200);

    test('counts in and out on its account from the next day only', () {
      final s = balanceSince(b, [
        pay('a', DateTime(2026, 11, 30, 23, 59), 100), // the statement's own day: in its balance
        pay('b', DateTime(2026, 12, 1), 5000),
        pay('c', DateTime(2026, 12, 2, 9), 120000, flow: MoneyFlow.income),
        pay('d', DateTime(2026, 12, 3), 700, account: 'acct:acme:9999'), // another account
        pay('e', DateTime(2026, 12, 4), 900, flow: MoneyFlow.transfer), // no direction
      ]);
      expect((s.inMinor, s.outMinor, s.payments), (120000, 5000, 2));
      expect(s.balance.day, DateTime(2026, 11, 30), reason: 'a day, not a time');
    });

    test('property: in minus out is the sum of signed payments after the day, any order', () {
      final r = Random(7);
      for (var round = 0; round < 100; round++) {
        final ps = [
          for (var i = 0; i < 30; i++)
            pay(
              '$i',
              DateTime(2026, 11, 20 + r.nextInt(20), r.nextInt(24)),
              1 + r.nextInt(100000),
              flow: r.nextBool() ? MoneyFlow.spend : MoneyFlow.income,
              account: r.nextInt(4) == 0 ? 'other' : 'acct:acme:2222',
            ),
        ];
        final s = balanceSince(b, ps..shuffle(r));
        var net = 0;
        for (final p in ps) {
          if (p.account != b.account || !p.at.isAfter(DateTime(2026, 11, 30, 23, 59, 59, 999))) continue;
          net += p.flow == MoneyFlow.income ? p.amountMinor : -p.amountMinor;
        }
        expect(s.inMinor - s.outMinor, net, reason: 'round $round');
      }
    });
  });

  group('coverage', () {
    final period = StatementPeriod(
      account: 'acct:acme:2222',
      from: DateTime(2026, 11, 1),
      to: DateTime(2026, 11, 30),
      rows: 212,
      matched: 180,
    );

    test('payments on its account in its days that no row backs', () {
      final c = statementCoverage(period, [
        pay('on', DateTime(2026, 11, 5), 100),
        pay('missing-late', DateTime(2026, 11, 30, 22), 200),
        pay('missing', DateTime(2026, 11, 1), 300),
        pay('before', DateTime(2026, 10, 31, 23), 400),
        pay('after', DateTime(2026, 12, 1), 500),
        pay('elsewhere', DateTime(2026, 11, 6), 600, account: 'acct:acme:9999'),
      ], {'on'});
      expect([for (final p in c.notOnStatement) p.id], ['missing', 'missing-late']);
      expect(period.share, closeTo(180 / 212, 1e-9));
    });

    test('the Overview share is over all rows; none without rows', () {
      expect(coverageShare([period, StatementPeriod(account: 'x', from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30), rows: 88, matched: 20)]),
          closeTo(200 / 300, 1e-9));
      expect(coverageShare(const []), isNull);
    });

    test('property: every payment is on the statement, missing from it, or outside it', () {
      final r = Random(11);
      for (var round = 0; round < 100; round++) {
        final ps = [
          for (var i = 0; i < 40; i++)
            pay('$i', DateTime(2026, 10, 25 + r.nextInt(45), r.nextInt(24)), 100, account: r.nextBool() ? 'acct:acme:2222' : 'o'),
        ];
        final on = {for (final p in ps) if (r.nextBool()) p.id};
        final c = statementCoverage(period, ps..shuffle(r), on);
        for (final p in ps) {
          final inside = p.account == period.account && !p.at.isBefore(period.from) && p.at.isBefore(DateTime(2026, 12, 1));
          expect(c.notOnStatement.contains(p), inside && !on.contains(p.id), reason: 'round $round');
        }
      }
    });
  });
}
