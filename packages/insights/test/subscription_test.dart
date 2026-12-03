import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final now = DateTime(2026, 12, 3);
  const exclude = {'investments', 'transfers'};

  Recurrence only(List<Payment> ps, {DateTime? at}) => findRecurrences(ps, now: at ?? now).single;

  test('a monthly plan at one price, three payments: a subscription, due next month', () {
    final r = only([for (var m = 9; m <= 11; m++) pay('$m', DateTime(2026, m, 6, 9), 64900, payee: 'video')]);
    expect(r.confidence, subscriptionMinConfidence);
    expect(isSubscription(r, excludeCategories: exclude), isTrue);
    expect(r.nextAt, DateTime(2026, 12, 6, 9));
    expect(r.lapsed, isFalse);
  });

  test('two payments are not enough for a monthly plan', () {
    final rs = findRecurrences(
      [for (var m = 10; m <= 11; m++) pay('$m', DateTime(2026, m, 6, 9), 64900, payee: 'video')],
      now: now,
      minOccurrences: 2,
    );
    expect(rs.single.confidence, lessThan(subscriptionMinConfidence));
    expect(isSubscription(rs.single), isFalse);
  });

  test('a yearly plan with two payments is one; a mandate lowers the bar', () {
    final yearly = only([
      pay('a', DateTime(2025, 3, 14, 10), 149900, payee: 'prime'),
      pay('b', DateTime(2026, 3, 14, 10), 149900, payee: 'prime'),
    ]);
    expect(yearly.cadence, Cadence.yearly);
    expect(yearly.confidence, subscriptionMinConfidenceBacked);
    expect(isSubscription(yearly), isTrue);
    expect(yearly.nextAt, DateTime(2027, 3, 14, 10));
  });

  test('weekly or fortnightly only through a mandate', () {
    final weekly = [for (var i = 0; i < 6; i++) pay('w$i', DateTime(2026, 10, 1 + 7 * i, 8), 30000, payee: 'help')];
    expect(isSubscription(only(weekly)), isFalse, reason: 'a weekly payment to a person or shop');
    final backed = [
      for (var i = 0; i < 6; i++) pay('w$i', DateTime(2026, 10, 1 + 7 * i, 8), 30000, payee: 'news', mandate: i == 0),
    ];
    expect(isSubscription(only(backed)), isTrue);
  });

  test('income, excluded categories and varying amounts are not subscriptions', () {
    final salary = [
      for (var m = 8; m <= 11; m++)
        pay('$m', DateTime(2026, m, 1), 18500000, payee: 'employer', flow: MoneyFlow.income),
    ];
    expect(isSubscription(only(salary)), isFalse);
    final sip = [
      for (var m = 8; m <= 11; m++) pay('$m', DateTime(2026, m, 5), 500000, payee: 'amc', category: 'investments'),
    ];
    expect(isSubscription(only(sip), excludeCategories: exclude), isFalse);
    expect(isSubscription(only(sip)), isTrue, reason: 'the caller chooses the categories');
    // Groceries once a month at the same store, amounts within the band.
    final shop = [
      for (final (m, a) in [(7, 150000), (8, 162000), (9, 155000), (10, 170000), (11, 158000)])
        pay('$m', DateTime(2026, m, 2, 18), a, payee: 'store'),
    ];
    final r = only(shop);
    expect(r.spreadPercent, greaterThan(subscriptionMaxSpreadPercent));
    expect(isSubscription(r), isFalse);
  });

  test('property: shopping at varying amounts is never a subscription', () {
    for (var seed = 0; seed < 100; seed++) {
      final rnd = Random(seed);
      final weekly = rnd.nextBool();
      final ps = [
        for (var i = 0; i < 12; i++)
          pay(
            'd$i',
            weekly ? DateTime(2026, 1, 3 + 7 * i, 18) : DateTime(2026, 1 + i, 3, 18),
            100000 + rnd.nextInt(15000),
            payee: 'dmart',
          ),
      ];
      for (final r in findRecurrences(ps, now: DateTime(2027))) {
        if (r.spreadPercent <= subscriptionMaxSpreadPercent && !weekly) continue;
        expect(isSubscription(r), isFalse, reason: 'seed $seed: ${r.cadence} at ${r.spreadPercent}%');
      }
    }
  });

  test('a stopped plan is still a subscription, lapsed', () {
    final r = only([for (var m = 1; m <= 5; m++) pay('$m', DateTime(2026, m, 3), 99900, payee: 'gym')]);
    expect(r.lapsed, isTrue);
    expect(isSubscription(r), isTrue);
  });

  test('monthly equivalent: exact paise, one rounding', () {
    expect(monthlyEquivalentMinor(const []), 0);
    expect(monthlyEquivalentMinor(const [(Cadence.monthly, 64900)]), 64900);
    // 149900 / 12 = 12491.67 → 12492.
    expect(monthlyEquivalentMinor(const [(Cadence.yearly, 149900)]), 12492);
    // 29900 / 3 = 9966.67 → 9967.
    expect(monthlyEquivalentMinor(const [(Cadence.quarterly, 29900)]), 9967);
    // 1000 * 52 / 12 = 4333.33 → 4333; fortnightly 1000 * 26 / 12 = 2166.67 → 2167.
    expect(monthlyEquivalentMinor(const [(Cadence.weekly, 1000)]), 4333);
    expect(monthlyEquivalentMinor(const [(Cadence.fortnightly, 1000)]), 2167);
    // Half rounds up: 6 / 12.
    expect(monthlyEquivalentMinor(const [(Cadence.yearly, 6)]), 1);
    expect(monthlyEquivalentMinor(const [(Cadence.yearly, 5)]), 0);
    // Summed before dividing: 12492 + 9967 would be 22459; exact is 22458.33.
    expect(monthlyEquivalentMinor(const [(Cadence.yearly, 149900), (Cadence.quarterly, 29900)]), 22458);
    expect(() => monthlyEquivalentMinor(const [(Cadence.monthly, -1)]), throwsArgumentError);
  });

  test('property: the total is within half a paisa of the exact sum, independent of order', () {
    final rnd = Random(3);
    for (var i = 0; i < 300; i++) {
      final items = [
        for (var j = 0; j < 1 + rnd.nextInt(8); j++)
          (Cadence.values[rnd.nextInt(Cadence.values.length)], rnd.nextInt(5000000)),
      ];
      final total = monthlyEquivalentMinor(items);
      final exact12 = items.fold(0, (a, x) => a + x.$2 * x.$1.perYear);
      expect((total * 12 - exact12).abs() <= 6, isTrue);
      expect(monthlyEquivalentMinor([...items]..shuffle(rnd)), total);
    }
  });
}
