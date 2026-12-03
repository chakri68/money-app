import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final now = DateTime(2026, 12, 3);

  test('a monthly subscription with a price change', () {
    final ps = [
      pay('1', DateTime(2026, 8, 5, 6), 14900, payee: 'stream', category: 'subscriptions', mandate: true),
      pay('2', DateTime(2026, 9, 5, 6), 14900, payee: 'stream', category: 'subscriptions'),
      pay('3', DateTime(2026, 10, 6, 6), 14900, payee: 'stream', category: 'subscriptions'),
      pay('4', DateTime(2026, 11, 5, 6), 19900, payee: 'stream', category: 'subscriptions'),
    ];
    final r = findRecurrences(ps, now: now).single;
    expect(r.cadence, Cadence.monthly);
    expect(r.typicalMinor, 14900);
    expect(r.currentMinor, 19900);
    expect(r.previousMinor, 14900);
    expect(r.lastMinor, 19900);
    expect(r.priceChanged, isTrue);
    expect(r.priceChangedAt, DateTime(2026, 11, 5, 6));
    expect(r.nextAt, DateTime(2026, 12, 5, 6));
    expect(r.paymentIds, ['1', '2', '3', '4']);
    expect(r.mandate, isTrue);
    expect(r.spreadPercent, 0);
    expect(r.lapsed, isFalse);
    expect(r.confidence, 75, reason: '3 gaps of 4 counted, all fit, fixed price');
  });

  test('a hike stays one series for a year after; priceChanged only on the first new payment', () {
    final ps = [
      for (var i = 0; i < 18; i++) pay('$i', DateTime(2025, 6 + i, 3, 9), i < 6 ? 19900 : 24900, payee: 'music'),
    ];
    for (var n = 7; n <= 18; n++) {
      final r = findRecurrences(ps.take(n), now: DateTime(2025, 6 + n, 1)).single;
      expect(r.paymentIds, hasLength(n), reason: 'after ${n - 6} payments at the new price');
      expect(r.currentMinor, 24900);
      expect(r.previousMinor, 19900);
      expect(r.priceChanged, n == 7);
      expect(r.priceChangedAt, DateTime(2025, 12, 3, 9));
    }
    // A big hike too.
    final big = [for (var i = 0; i < 10; i++) pay('$i', DateTime(2025, 6 + i, 3), i < 6 ? 19900 : 49900, payee: 'tv')];
    expect(findRecurrences(big, now: DateTime(2026, 4)).single.currentMinor, 49900);
  });

  test('a cancelled subscription is lapsed', () {
    final ps = [for (var m = 1; m <= 5; m++) pay('$m', DateTime(2024, m, 3), 99900, payee: 'gym')];
    final r = findRecurrences(ps, now: now).single;
    expect(r.nextAt, DateTime(2024, 6, 3));
    expect(r.lapsed, isTrue);
    expect(findRecurrences(ps, now: DateTime(2024, 6, 10)).single.lapsed, isFalse, reason: 'within the grace');
  });

  test('a month-end payment keeps its day after a short month', () {
    final ps = [
      pay('1', DateTime(2026, 10, 31), 5000, payee: 'rent'),
      pay('2', DateTime(2026, 11, 30), 5000, payee: 'rent'),
      pay('3', DateTime(2026, 12, 31), 5000, payee: 'rent'),
      pay('4', DateTime(2027, 1, 31), 5000, payee: 'rent'),
      pay('5', DateTime(2027, 2, 28), 5000, payee: 'rent'),
    ];
    final r = findRecurrences(ps, now: now).single;
    expect(r.nextAt, DateTime(2027, 3, 31));
    expect(r.priceChanged, isFalse);
  });

  test('weekly, fortnightly, quarterly and yearly', () {
    final ps = [
      for (var i = 0; i < 4; i++) pay('w$i', DateTime(2026, 11, 2 + 7 * i, 8), 30000, payee: 'maid'),
      for (var i = 0; i < 4; i++) pay('f$i', DateTime(2026, 9, 1 + 14 * i), 50000, payee: 'tutor'),
      for (var i = 0; i < 3; i++) pay('q$i', DateTime(2026, 1 + 3 * i, 10), 250000, payee: 'insurer'),
      pay('y1', DateTime(2027, 2, 28), 99900, payee: 'domain'),
      pay('y2', DateTime(2028, 2, 29), 99900, payee: 'domain'),
    ];
    final r = {for (final x in findRecurrences(ps, now: DateTime(2026, 6))) x.payeeKey: x};
    expect(r['maid']?.cadence, Cadence.weekly);
    expect(r['maid']?.nextAt, DateTime(2026, 11, 30, 8));
    expect(r['tutor']?.cadence, Cadence.fortnightly);
    expect(r['tutor']?.nextAt, DateTime(2026, 10, 27));
    expect(r['insurer']?.cadence, Cadence.quarterly);
    expect(r['insurer']?.nextAt, DateTime(2026, 10, 10));
    expect(r['domain']?.cadence, Cadence.yearly);
    expect(r['domain']?.nextAt, DateTime(2029, 2, 28));
  });

  test('a subscription at a shop you also buy from is found apart from the orders', () {
    final rnd = Random(1);
    final ps = [
      pay('prime1', DateTime(2025, 3, 14, 10), 149900, payee: 'amazon'),
      pay('prime2', DateTime(2026, 3, 14, 10), 149900, payee: 'amazon'),
      for (var i = 0; i < 30; i++)
        pay(
          'o$i',
          DateTime(2025, 1, 1).add(Duration(days: rnd.nextInt(700), hours: 9)),
          20000 + rnd.nextInt(300000),
          payee: 'amazon',
        ),
      for (var m = 1; m <= 6; m++) pay('yt$m', DateTime(2026, m, 20), 12900, payee: 'google'),
      for (var i = 0; i < 4; i++) pay('g$i', DateTime(2026, 1 + i, 2 + i * 3), 7500 + 20000 * i, payee: 'google'),
    ];
    final r = findRecurrences(ps, now: DateTime(2026, 7));
    final prime = r.where((x) => x.payeeKey == 'amazon' && x.currentMinor == 149900).single;
    expect(prime.cadence, Cadence.yearly);
    expect(prime.otherPayments, greaterThan(0));
    final yt = r.where((x) => x.payeeKey == 'google' && x.currentMinor == 12900).single;
    expect(yt.cadence, Cadence.monthly);
    expect(yt.paymentIds, hasLength(6));
  });

  test('two same-day SIPs to one fund house are two series', () {
    final ps = [
      for (var m = 1; m <= 4; m++) ...[
        pay('a$m', DateTime(2026, m, 5, 10), 500000, payee: 'amc'),
        pay('b$m', DateTime(2026, m, 5, 10, 1), 500000, payee: 'amc'),
      ],
    ];
    final r = findRecurrences(ps, now: DateTime(2026, 5));
    expect(r, hasLength(2));
    expect(r.map((x) => x.paymentIds.first), ['a1', 'b1']);
  });

  test('weekly shopping at varying amounts is never a confident recurrence', () {
    for (var seed = 0; seed < 50; seed++) {
      final rnd = Random(seed);
      final ps = [
        for (var i = 0; i < 26; i++)
          pay('d$i', DateTime(2026, 1, 3 + 7 * i, 18), 150000 + rnd.nextInt(60001), payee: 'dmart'),
      ];
      for (final r in findRecurrences(ps, now: DateTime(2026, 7))) {
        expect(r.confidence, lessThan(50), reason: 'seed $seed: ${r.paymentIds.length} at ${r.spreadPercent}%');
      }
    }
  });

  test('irregular gaps, too few or no payee: not recurring', () {
    final ps = [
      pay('1', DateTime(2026, 11, 1), 500, payee: 'cafe'),
      pay('2', DateTime(2026, 11, 3), 500, payee: 'cafe'),
      pay('3', DateTime(2026, 11, 12), 500, payee: 'cafe'),
      pay('4', DateTime(2026, 11, 13), 500, payee: 'cafe'),
      pay('8', DateTime(2026, 10, 1), 100, payee: 'two'),
      pay('9', DateTime(2026, 11, 1), 100, payee: 'two'),
      pay('a', DateTime(2026, 9, 1), 100),
      pay('b', DateTime(2026, 10, 1), 100),
      pay('c', DateTime(2026, 11, 1), 100),
    ];
    expect(findRecurrences(ps, now: now), isEmpty);
    expect(findRecurrences(ps, now: now, minOccurrences: 2).map((r) => r.payeeKey), ['two']);
  });

  test('salary is a recurring income, apart from spend to the same key', () {
    final ps = [
      for (var m = 8; m <= 11; m++)
        pay('s$m', DateTime(2026, m, 1, 10), 18500000, payee: 'employer', flow: MoneyFlow.income),
      for (var m = 8; m <= 11; m++) pay('x$m', DateTime(2026, m, 1, 10), 100, payee: 'employer'),
    ];
    final r = findRecurrences(ps, now: now);
    expect(r.map((x) => x.flow), [MoneyFlow.spend, MoneyFlow.income], reason: 'same date and key: by flow');
    expect(r.last.paymentIds, hasLength(4));
  });

  test('property: deterministic and independent of input order', () {
    final rnd = Random(11);
    for (var i = 0; i < 100; i++) {
      final ps = [
        for (var j = 0; j < 6; j++)
          pay('m$j', DateTime(2026, 1 + j, 3 + rnd.nextInt(2)), 10000 + rnd.nextInt(2000), payee: 'k${rnd.nextInt(2)}'),
        ...synthetic(rnd, 30, from: DateTime(2026), to: DateTime(2026, 7)),
      ];
      String key(Recurrence r) =>
          '${r.payeeKey} ${r.flow} ${r.cadence} ${r.nextAt} ${r.currentMinor} ${r.confidence} ${r.paymentIds.join()}';
      final a = findRecurrences(ps, now: DateTime(2026, 7));
      final b = findRecurrences([...ps]..shuffle(rnd), now: DateTime(2026, 7));
      expect(b.map(key), a.map(key));
    }
  });
}
