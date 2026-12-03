import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

void main() {
  final dec = Period.month(DateTime(2026, 12));

  test('left, pace per remaining day and thresholds', () {
    final b = budgetState(period: dec, limitMinor: 1000000, spentMinor: 850000, now: DateTime(2026, 12, 22, 18));
    expect(b.leftMinor, 150000);
    expect(b.daysLeft, 10, reason: '22nd to 31st, today included');
    expect(b.perDayMinor, 15000);
    expect(b.crossed, [80]);
    expect(b.over, isFalse);
  });

  test('over the limit', () {
    final b = budgetState(period: dec, limitMinor: 1000, spentMinor: 1001, now: DateTime(2026, 12, 2));
    expect(b.leftMinor, -1);
    expect(b.over, isTrue);
    expect(b.perDayMinor, 0);
    expect(b.crossed, [80, 100]);
  });

  test('exactly at a threshold crosses it (exact paise, no floats)', () {
    expect(budgetState(period: dec, limitMinor: 1001, spentMinor: 800, now: DateTime(2026, 12)).crossed, isEmpty);
    expect(budgetState(period: dec, limitMinor: 1000, spentMinor: 800, now: DateTime(2026, 12)).crossed, [80]);
    expect(budgetState(period: dec, limitMinor: 1000, spentMinor: 1000, now: DateTime(2026, 12)).crossed, [80, 100]);
  });

  test('days left before, on the last day and after the period', () {
    int days(DateTime now) => budgetState(period: dec, limitMinor: 1, spentMinor: 0, now: now).daysLeft;
    expect(days(DateTime(2026, 11, 20)), 31);
    expect(days(DateTime(2026, 12, 31, 23)), 1);
    expect(days(DateTime(2027)), 0);
  });

  test('crossedSince says each threshold once', () {
    final a = budgetState(period: dec, limitMinor: 1000, spentMinor: 700, now: DateTime(2026, 12, 5));
    final b = budgetState(period: dec, limitMinor: 1000, spentMinor: 1200, now: DateTime(2026, 12, 6));
    expect(b.crossedSince(a), [80, 100]);
    expect(b.crossedSince(b), isEmpty);
  });

  test('crossedSince against another period hides nothing', () {
    final last = budgetState(
      period: Period.month(DateTime(2026, 11)),
      limitMinor: 1000,
      spentMinor: 900,
      now: DateTime(2026, 11, 30),
    );
    final now = budgetState(period: dec, limitMinor: 1000, spentMinor: 850, now: DateTime(2026, 12, 20));
    expect(now.crossedSince(last), [80]);
  });

  test('rejects a non-positive limit', () {
    expect(() => budgetState(period: dec, limitMinor: 0, spentMinor: 0, now: DateTime(2026, 12)), throwsArgumentError);
  });

  test('property: pace never overspends the budget', () {
    final rnd = Random(3);
    for (var i = 0; i < 2000; i++) {
      final limit = 1 + rnd.nextInt(10000000);
      final spent = rnd.nextInt(limit * 2);
      final b = budgetState(
        period: dec,
        limitMinor: limit,
        spentMinor: spent,
        now: DateTime(2026, 12, 1 + rnd.nextInt(31)),
      );
      expect(b.perDayMinor, greaterThanOrEqualTo(0));
      expect(b.perDayMinor * b.daysLeft, lessThanOrEqualTo(max(b.leftMinor, 0)));
      expect(b.leftMinor + b.spentMinor, limit);
    }
  });
}
