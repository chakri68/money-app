import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  final ps = [
    pay('1', DateTime(2026, 11, 2, 9), 100),
    pay('2', DateTime(2026, 11, 3, 11), 200),
    pay('3', DateTime(2026, 11, 3, 13), 400),
    pay('4', DateTime(2026, 11, 30, 23, 59), 800),
    pay('5', DateTime(2026, 12, 1, 0, 0), 1600, category: 'bills'),
    pay('6', DateTime(2026, 12, 2), 50000, flow: MoneyFlow.income),
  ];

  test('on the 3rd: last month up to the 3rd at the same time', () {
    final m = monthToDate(ps, now: DateTime(2026, 12, 3, 12), trackedFrom: DateTime(2026, 11));
    expect(m.spentMinor, 1600);
    expect(m.incomeMinor, 50000);
    expect(m.leftMinor, 48400);
    expect(m.spentBeforeMinor, 300);
    expect(m.changePercent, 433);
    expect(m.daily, [1600, 0, 0]);
    expect(m.byCategory, [const Total('bills', 1600, 1)]);
  });

  test('on the 31st against a 30-day month: all of it', () {
    final m = monthToDate(ps, now: DateTime(2026, 12, 31, 12), trackedFrom: DateTime(2026, 11));
    expect(m.spentBeforeMinor, 1500);
    expect(m.daily, hasLength(31));
  });

  test('no comparison unless last month was tracked from its 1st', () {
    expect(monthToDate(ps, now: DateTime(2026, 12, 3), trackedFrom: DateTime(2026, 11, 2)).spentBeforeMinor, isNull);
    expect(monthToDate(ps, now: DateTime(2026, 12, 3), trackedFrom: DateTime(2026, 11, 2)).changePercent, isNull);
    expect(monthToDate(ps, now: DateTime(2026, 12, 3, 12)).spentBeforeMinor, 300);
  });

  test('payments before the tracked date are not counted', () {
    final m = monthToDate(ps, now: DateTime(2026, 12, 3), trackedFrom: DateTime(2026, 12, 2));
    expect(m.spentMinor, 0);
    expect(m.incomeMinor, 50000);
  });

  test('over: left is negative', () {
    final m = monthToDate([
      pay('a', DateTime(2026, 12, 1), 10),
      pay('b', DateTime(2026, 12, 1), 4, flow: MoneyFlow.income),
    ], now: DateTime(2026, 12, 1));
    expect(m.leftMinor, -6);
  });
}
