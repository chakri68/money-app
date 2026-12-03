// Synthetic payees and amounts only.
import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final now = DateTime(2026, 12, 3, 20);
  DateTime ago(int days) => DateTime(2026, 12, 3 - days, 12);
  List<String> keys(List<PayeeRank> r) => [for (final x in r) x.key];

  test('more payments rank higher', () {
    final r = rankPayees(
      [
        pay('a1', ago(5), 100, payee: 'shop a'),
        pay('b1', ago(5), 100, payee: 'shop b'),
        pay('b2', ago(6), 100, payee: 'shop b'),
      ],
      flow: MoneyFlow.spend,
      now: now,
    );
    expect(keys(r), ['shop b', 'shop a']);
  });

  test('recent payments count more: one today beats two two months ago', () {
    final r = rankPayees(
      [
        pay('a1', ago(0), 100, payee: 'shop a'),
        pay('b1', ago(60), 100, payee: 'shop b'),
        pay('b2', ago(61), 100, payee: 'shop b'),
      ],
      flow: MoneyFlow.spend,
      now: now,
    );
    expect(keys(r), ['shop a', 'shop b']);
    // A payment 30 days old counts half.
    final half = rankPayees(
      [pay('x', ago(30), 1, payee: 'x')],
      flow: MoneyFlow.spend,
      now: now,
    ).single;
    expect(half.score, closeTo(0.5, 1e-9));
  });

  test('payees outside the window (score 0) by the most recently paid, then name', () {
    final r = rankPayees(
      [
        pay('a', ago(200), 100, payee: 'aaa'),
        pay('b', ago(100), 100, payee: 'zzz'),
        pay('c', ago(200), 100, payee: 'bbb'),
      ],
      flow: MoneyFlow.spend,
      now: now,
    );
    expect(keys(r), ['zzz', 'aaa', 'bbb']);
  });

  test('payments older than 90 days add nothing, but the payee is still listed', () {
    final r = rankPayees(
      [
        pay('a1', ago(90), 100, payee: 'shop a'),
        pay('a2', ago(120), 100, payee: 'shop a'),
        pay('b1', ago(89), 100, payee: 'shop b'),
      ],
      flow: MoneyFlow.spend,
      now: now,
    );
    expect(keys(r), ['shop b', 'shop a']);
    expect(r.last.score, 0);
  });

  test('direction-aware: only the flow asked for', () {
    final ps = [
      pay('a1', ago(1), 100, payee: 'shop a'),
      pay('b1', ago(1), 100, payee: 'asha', flow: MoneyFlow.income),
      pay('t1', ago(1), 100, payee: 'own account', flow: MoneyFlow.transfer),
    ];
    expect(keys(rankPayees(ps, flow: MoneyFlow.spend, now: now)), ['shop a']);
    expect(keys(rankPayees(ps, flow: MoneyFlow.income, now: now)), ['asha']);
  });

  test('ties by name; the name is the newest payment\'s', () {
    final r = rankPayees(
      [
        Payment(
          id: '1',
          at: ago(2),
          amountMinor: 1,
          flow: MoneyFlow.spend,
          category: 'food',
          payeeKey: 'zed',
          payee: 'Zed',
        ),
        Payment(
          id: '2',
          at: ago(2),
          amountMinor: 1,
          flow: MoneyFlow.spend,
          category: 'food',
          payeeKey: 'amy',
          payee: 'amy',
        ),
        Payment(
          id: '3',
          at: ago(3),
          amountMinor: 1,
          flow: MoneyFlow.spend,
          category: 'food',
          payeeKey: 'bo',
          payee: 'Old',
        ),
        Payment(
          id: '4',
          at: ago(2),
          amountMinor: 1,
          flow: MoneyFlow.spend,
          category: 'food',
          payeeKey: 'bo',
          payee: 'Bo',
        ),
      ],
      flow: MoneyFlow.spend,
      now: now,
    );
    expect(keys(r), ['bo', 'amy', 'zed']);
    expect(r.first.name, 'Bo');
    expect(r.first.lastAt, ago(2));
  });

  test('no payee, excluded payees and payments after now are left out', () {
    final r = rankPayees(
      [
        pay('n', ago(1), 100),
        pay('h', ago(1), 100, payee: 'hidden'),
        pay('f', DateTime(2026, 12, 4), 100, payee: 'later'),
        pay('a', ago(1), 100, payee: 'shop a'),
      ],
      flow: MoneyFlow.spend,
      now: now,
      exclude: {'hidden'},
    );
    expect(keys(r), ['shop a']);
  });

  test('independent of input order', () {
    final rnd = Random(11);
    final ps = synthetic(rnd, 400, from: DateTime(2026, 6, 1), to: DateTime(2026, 12, 3));
    final once = rankPayees(ps, flow: MoneyFlow.spend, now: now);
    for (var i = 0; i < 5; i++) {
      expect(rankPayees([...ps]..shuffle(rnd), flow: MoneyFlow.spend, now: now), once);
    }
  });
}
