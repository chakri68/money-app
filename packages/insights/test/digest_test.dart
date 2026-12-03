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
    expect(d.topCategory, const Total('bills', 5000, 1));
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

  test('an empty period', () {
    final d = digestOf(const [], Period.month(DateTime(2026, 12)));
    expect(d.totalMinor, 0);
    expect(d.topCategory, isNull);
    expect(d.biggest, isNull);
  });
}
