import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

void main() {
  test('total, count, top category, biggest and vs usual', () {
    final ps = [
      pay('a', DateTime(2026, 11, 2), 1000, category: 'food'),
      pay('b', DateTime(2026, 11, 9), 2000, category: 'food'),
      pay('c', DateTime(2026, 11, 16), 3000, category: 'food'),
      pay('d', DateTime(2026, 11, 23, 9), 5000, category: 'bills'),
      pay('e', DateTime(2026, 11, 24), 500, category: 'food'),
      pay('f', DateTime(2026, 11, 25), 5000, category: 'transport'),
      pay('g', DateTime(2026, 11, 25), 99999, flow: MoneyFlow.income),
    ];
    final d = digestOf(ps, Period.week(DateTime(2026, 11, 23)));
    expect(d.totalMinor, 10500);
    expect(d.count, 3);
    expect((d.topCategory?.key, d.topCategory?.totalMinor), ('bills', 5000));
    expect(d.biggest?.id, 'd', reason: 'ties: the earliest');
    expect(d.usualMinor, 2000, reason: 'median of 3000, 2000, 1000');
    expect(d.changePercent, 425);
  });

  test('no usual before tracking', () {
    final ps = [pay('a', DateTime(2026, 11, 24), 500)];
    final d = digestOf(ps, Period.week(DateTime(2026, 11, 24)));
    expect(d.usualMinor, isNull);
    expect(digestOf(ps, Period.week(DateTime(2026, 11, 24)), trackedFrom: DateTime(2026, 11, 2)).usualMinor, 0);
  });

  test('a running period is compared up to the same point', () {
    final ps = [
      for (var d = 1; d <= 3; d++) ...[
        pay('m$d', DateTime(2026, 11, d, 9), 100),
        pay('e$d', DateTime(2026, 11, d, 22), 1000),
      ],
      pay('today', DateTime(2026, 11, 4, 9), 100),
    ];
    final d = digestOf(
      ps,
      Period.day(DateTime(2026, 11, 4)),
      now: DateTime(2026, 11, 4, 21),
      trackedFrom: DateTime(2026, 11),
    );
    expect(d.totalMinor, 100);
    expect(d.usualMinor, 100, reason: 'each earlier day up to 21:00 only');
    expect(digestOf(ps, Period.day(DateTime(2026, 11, 4)), trackedFrom: DateTime(2026, 11)).usualMinor, 1100);
  });

  test('top categories, largest first, ties by key', () {
    final ps = [
      pay('a', DateTime(2026, 11, 23), 3000, category: 'food'),
      pay('b', DateTime(2026, 11, 24), 3000, category: 'bills'),
      pay('c', DateTime(2026, 11, 25), 1000, category: 'transport'),
    ];
    final d = digestOf(ps, Period.week(DateTime(2026, 11, 23)), top: 2);
    expect([for (final g in d.topCategories) g.key], ['bills', 'food']);
    expect(d.topCategory?.key, 'bills');
    expect(() => digestOf(ps, Period.week(DateTime(2026, 11, 23)), top: 0), throwsArgumentError);
  });

  test('a week like for like: last week up to the same day and time', () {
    // Weeks ending on Sunday; 6 Dec 2026 is a Sunday.
    final ps = [
      pay('w1', DateTime(2026, 11, 23, 10), 10000),
      pay('w2', DateTime(2026, 11, 29, 20), 5000),
      pay('w3', DateTime(2026, 11, 29, 22), 70000),
      pay('t1', DateTime(2026, 12, 1, 9), 12345),
      pay('t2', DateTime(2026, 12, 6, 20), 4000),
    ];
    final week = Period.week(DateTime(2026, 12, 6));
    final d = digestOf(ps, week, now: DateTime(2026, 12, 6, 21), lookback: 1, trackedFrom: DateTime(2026, 11, 23));
    expect((d.totalMinor, d.count), (16345, 2));
    expect(d.usualMinor, 15000, reason: 'last week until Sunday 21:00: the 22:00 payment is not counted');
    expect(
      digestOf(ps, week, now: DateTime(2026, 12, 6, 21), lookback: 1, trackedFrom: DateTime(2026, 11, 25)).usualMinor,
      isNull,
      reason: 'last week was not tracked from its start',
    );
  });

  test('shown figures are whole rupees that add up', () {
    final ps = [pay('a', DateTime(2026, 12, 2), 845099), pay('b', DateTime(2026, 12, 9), 754001)];
    final d = digestOf(ps, Period.week(DateTime(2026, 12, 9)), lookback: 1, trackedFrom: DateTime(2026, 11, 30));
    expect((d.totalShownMinor, d.usualShownMinor), (754000, 845000));
    expect(d.changeShownMinor, -91000);
    expect(d.totalShownMinor - d.changeShownMinor!, d.usualShownMinor);
    expect(digestOf(ps, Period.week(DateTime(2026, 12, 2))).changeShownMinor, isNull);
  });

  test('property: shown total less shown change is shown usual; the shown total is the floored rupee', () {
    final rnd = Random(9);
    for (var i = 0; i < 500; i++) {
      final ps = [
        for (var j = 0; j < rnd.nextInt(8); j++)
          pay('p$i-$j', DateTime(2026, 11, 23 + rnd.nextInt(14), rnd.nextInt(24)), 1 + rnd.nextInt(500000)),
      ];
      final d = digestOf(ps, Period.week(DateTime(2026, 12, 2)), lookback: 1, trackedFrom: DateTime(2026, 11, 23));
      expect(d.totalShownMinor, d.totalMinor ~/ 100 * 100);
      expect(d.totalShownMinor - d.changeShownMinor!, d.usualShownMinor);
      expect(d.isEmpty, d.count == 0);
    }
  });

  test('floorToRupee: the one whole-rupee rule', () {
    expect([floorToRupee(0), floorToRupee(99), floorToRupee(100), floorToRupee(845099)], [0, 0, 100, 845000]);
  });

  test('an empty period', () {
    final d = digestOf(const [], Period.month(DateTime(2026, 12)));
    expect(d.totalMinor, 0);
    expect(d.topCategory, isNull);
    expect(d.biggest, isNull);
    expect(d.isEmpty, isTrue);
  });
}
