import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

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

  test('usedPercent: floored, above 100 when over, and of the shown figures on shown', () {
    expect(budgetState(period: dec, limitMinor: 1000000, spentMinor: 850000, now: DateTime(2026, 12, 22)).usedPercent, 85);
    expect(budgetState(period: dec, limitMinor: 1000000, spentMinor: 719999, now: DateTime(2026, 12, 22)).usedPercent, 71);
    expect(budgetState(period: dec, limitMinor: 2200000, spentMinor: 2306450, now: DateTime(2026, 12, 22)).usedPercent, 104);
    // A limit with paise: the exact and the shown percent can differ; screens use shown.
    final b = budgetState(period: dec, limitMinor: 10099, spentMinor: 7250, now: DateTime(2026, 12, 22));
    expect(b.usedPercent, 71, reason: '7250 / 10099 = 71.79%');
    expect(b.shown.usedPercent, 72, reason: '₹72 of ₹100 as shown');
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

  group('pace marker', () {
    test('today included: the 1st is one day of the month, the 22nd twenty-two', () {
      expect(budgetState(period: dec, limitMinor: 31000, spentMinor: 0, now: DateTime(2026, 12, 1, 9)).onPaceMinor, 1000);
      expect(budgetState(period: dec, limitMinor: 31000, spentMinor: 0, now: DateTime(2026, 12, 22)).onPaceMinor, 22000);
      expect(budgetState(period: dec, limitMinor: 31000, spentMinor: 0, now: DateTime(2026, 12, 31, 23)).onPaceMinor, 31000);
    });

    test('before and after the period', () {
      expect(budgetState(period: dec, limitMinor: 31000, spentMinor: 0, now: DateTime(2026, 11, 30)).onPaceMinor, 0);
      expect(budgetState(period: dec, limitMinor: 31000, spentMinor: 0, now: DateTime(2027, 1, 2)).onPaceMinor, 31000);
    });

    test('a short month (February) and a leap year', () {
      final feb = Period.month(DateTime(2027, 2));
      expect(budgetState(period: feb, limitMinor: 28000, spentMinor: 0, now: DateTime(2027, 2, 14)).onPaceMinor, 14000);
      expect(budgetState(period: feb, limitMinor: 1, spentMinor: 0, now: DateTime(2027, 2, 28)).daysLeft, 1);
      final leap = Period.month(DateTime(2028, 2));
      expect(budgetState(period: leap, limitMinor: 29000, spentMinor: 0, now: DateTime(2028, 2, 28)).daysLeft, 2);
    });

    test('ahead of pace and the highest threshold', () {
      final b = budgetState(period: dec, limitMinor: 31000, spentMinor: 25000, now: DateTime(2026, 12, 10));
      expect(b.aheadOfPace, isTrue);
      expect(b.highestCrossed, 80);
      final calm = budgetState(period: dec, limitMinor: 31000, spentMinor: 5000, now: DateTime(2026, 12, 10));
      expect(calm.aheadOfPace, isFalse);
      expect(calm.highestCrossed, isNull);
    });
  });

  group('monthlyBudgets', () {
    final ps = [
      pay('a', DateTime(2026, 12, 2), 40000, category: 'food'),
      pay('b', DateTime(2026, 12, 3), 60000, category: 'shopping'),
      pay('c', DateTime(2026, 12, 3), 900000, flow: MoneyFlow.income, category: 'income'),
      pay('d', DateTime(2026, 11, 20), 70000, category: 'food'),
    ];
    final now = DateTime(2026, 12, 4, 10);
    final month = monthToDate(ps, now: now);

    test('the total uses the month figure, a category its group', () {
      final lines = monthlyBudgets(month, const [
        MonthlyBudget(category: 'food', limitMinor: 50000),
        MonthlyBudget(limitMinor: 200000),
        MonthlyBudget(category: 'travel', limitMinor: 10000),
      ], now: now);
      expect([for (final l in lines) l.budget.id], ['total', 'cat:food', 'cat:travel']);
      expect([for (final l in lines) l.state.spentMinor], [100000, 40000, 0]);
      expect(lines[0].state.spentMinor, month.spentMinor);
      expect(lines[1].state.crossed, [80]);
      expect(lines[0].state.daysLeft, 28);
      expect(lines[0].state.perDayMinor, 100000 ~/ 28);
    });

    test('drops non-positive limits and repeats', () {
      final lines = monthlyBudgets(month, const [
        MonthlyBudget(limitMinor: 0),
        MonthlyBudget(category: 'food', limitMinor: 50000),
        MonthlyBudget(category: 'food', limitMinor: 90000),
      ], now: now);
      expect(lines, hasLength(1));
      expect(lines.single.budget.limitMinor, 50000);
    });

    test('over: left is negative, nothing per day', () {
      final line = monthlyBudgets(month, const [MonthlyBudget(limitMinor: 90000)], now: now).single;
      expect(line.state.over, isTrue);
      expect(line.state.leftMinor, -10000);
      expect(line.state.perDayMinor, 0);
      expect(line.state.crossed, [80, 100]);
    });

    test('a new month starts from nothing', () {
      final jan = DateTime(2027, 1, 1, 8);
      final line = monthlyBudgets(monthToDate(ps, now: jan), const [MonthlyBudget(limitMinor: 90000)], now: jan).single;
      expect(line.state.spentMinor, 0);
      expect(line.state.crossed, isEmpty);
      expect(line.state.daysLeft, 31);
    });
  });

  group('suggestedBudget', () {
    final ps = [
      pay('a', DateTime(2026, 11, 2), 1234500, category: 'food'),
      pay('b', DateTime(2026, 11, 30, 23, 59), 50000, category: 'shopping'),
      pay('c', DateTime(2026, 11, 5), 999999, flow: MoneyFlow.income, category: 'income'),
      pay('d', DateTime(2026, 11, 6), 777700, flow: MoneyFlow.transfer, category: 'transfers'),
      pay('e', DateTime(2026, 12, 1), 99999900, category: 'food'),
      pay('f', DateTime(2026, 10, 31, 23, 59), 99999900, category: 'food'),
    ];
    final now = DateTime(2026, 12, 15);

    test("last full month's spend rounded up to ₹500", () {
      expect(suggestedBudget(ps, now: now), 1300000, reason: '₹12,845 → ₹13,000');
      expect(suggestedBudget(ps, now: now, category: 'food'), 1250000);
      expect(suggestedBudget(ps, now: now, category: 'shopping'), 50000, reason: 'an exact step stays');
      expect(suggestedBudget(ps, now: now, category: 'bills'), isNull);
    });

    test('rounds exactly in paise', () {
      expect(suggestedBudget([pay('x', DateTime(2026, 11, 3), 50001)], now: now), 100000);
      expect(suggestedBudget([pay('x', DateTime(2026, 11, 3), 1)], now: now), 50000);
    });

    test('none when last month was only partly tracked', () {
      expect(suggestedBudget(ps, now: now, trackedFrom: DateTime(2026, 11, 2)), isNull);
      expect(suggestedBudget(ps, now: now, trackedFrom: DateTime(2026, 11)), 1300000);
    });

    test('in January, December of the year before', () {
      final jan = [pay('x', DateTime(2026, 12, 31, 22), 120000)];
      expect(suggestedBudget(jan, now: DateTime(2027, 1, 3)), 150000);
    });
  });

  group('shown (whole rupees)', () {
    test('left is the limit less the spend as shown', () {
      final b = budgetState(period: dec, limitMinor: 3200000, spentMinor: 2310450, now: DateTime(2026, 12, 24, 21));
      expect(b.leftMinor, 889550);
      final s = b.shown;
      expect((s.spentMinor, s.leftMinor, s.perDayMinor), (2310400, 889600, 889600 ~/ 8));
      expect(s.crossed, b.crossed);
    });

    test('over is the spend as shown less the limit', () {
      final s = budgetState(period: dec, limitMinor: 2200000, spentMinor: 2306450, now: DateTime(2026, 12, 24)).shown;
      expect((s.over, -s.leftMinor), (true, 106400));
    });

    test('less than a rupee over reads ₹0 left, not over (T9: one rule for text and colour)', () {
      final b = budgetState(period: dec, limitMinor: 1000000, spentMinor: 1000050, now: DateTime(2026, 12, 24));
      expect(b.over, isTrue, reason: 'the exact state: over');
      expect(b.crossed, [80, 100], reason: 'alerts at 100%');
      final s = b.shown;
      expect((s.over, s.leftMinor, s.perDayMinor), (false, 0, 0));
      final rupee = budgetState(period: dec, limitMinor: 1000000, spentMinor: 1000100, now: DateTime(2026, 12, 24));
      expect((rupee.shown.over, -rupee.shown.leftMinor), (true, 100), reason: 'a full rupee over: "₹1 over"');
    });

    test('property: shown spent + shown left = shown limit; spent shown is the floored rupee', () {
      final rnd = Random(8);
      for (var i = 0; i < 2000; i++) {
        final limit = (1 + rnd.nextInt(100000)) * 100 + (rnd.nextBool() ? rnd.nextInt(100) : 0);
        final spent = rnd.nextInt(limit * 2);
        final s = budgetState(period: dec, limitMinor: limit, spentMinor: spent, now: DateTime(2026, 12, 1 + rnd.nextInt(31))).shown;
        expect(s.spentMinor + s.leftMinor, s.limitMinor);
        expect(s.spentMinor, spent ~/ 100 * 100);
        expect(s.spentMinor % 100 + s.leftMinor % 100, 0);
        expect(s.perDayMinor * s.daysLeft, lessThanOrEqualTo(max(s.leftMinor, 0)));
      }
    });

    test('net shown: income shown less spend shown', () {
      final m = monthToDate([
        pay('i', DateTime(2026, 12, 1), 18500000, flow: MoneyFlow.income, category: 'income'),
        pay('s', DateTime(2026, 12, 2), 2310450),
      ], now: DateTime(2026, 12, 3));
      expect(m.leftMinor, 16189550);
      expect(m.leftShownMinor, 18500000 - 2310400);
    });
  });
}
