import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

void main() {
  group('Period', () {
    test('day, week and month start and end at local midnight', () {
      final t = DateTime(2026, 12, 3, 15, 30);
      expect(Period.day(t).start, DateTime(2026, 12, 3));
      expect(Period.day(t).end, DateTime(2026, 12, 4));
      // 3 Dec 2026 is a Thursday: the week starts Monday 30 Nov.
      expect(Period.week(t).start, DateTime(2026, 11, 30));
      expect(Period.week(t).end, DateTime(2026, 12, 7));
      expect(Period.week(t, firstDay: DateTime.sunday).start, DateTime(2026, 11, 29));
      expect(Period.month(t).start, DateTime(2026, 12));
      expect(Period.month(t).end, DateTime(2027));
    });

    test('contains is half open', () {
      final m = Period.month(DateTime(2026, 11, 5));
      expect(m.contains(DateTime(2026, 11)), isTrue);
      expect(m.contains(DateTime(2026, 11, 30, 23, 59, 59, 999, 999)), isTrue);
      expect(m.contains(DateTime(2026, 12)), isFalse);
      expect(m.contains(DateTime(2026, 10, 31, 23, 59)), isFalse);
    });

    test('day counts, leap years included', () {
      expect(Period.month(DateTime(2028, 2)).dayCount, 29);
      expect(Period.month(DateTime(2027, 2)).dayCount, 28);
      expect(Period.month(DateTime(2026, 12)).dayCount, 31);
      expect(Period.week(DateTime(2026, 12, 3)).dayCount, 7);
      expect(Period.custom(DateTime(2026, 12, 1, 12), DateTime(2026, 12, 3, 1)).dayCount, 3);
      expect(Period.custom(DateTime(2026, 12, 1), DateTime(2026, 12, 1)).dayCount, 0);
    });

    test('previous', () {
      expect(Period.month(DateTime(2027, 1, 9)).previous(), Period.month(DateTime(2026, 12)));
      expect(Period.day(DateTime(2027, 3, 1)).previous(), Period.day(DateTime(2027, 2, 28)));
      expect(Period.week(DateTime(2026, 12, 3)).previous().start, DateTime(2026, 11, 23));
      final c = Period.custom(DateTime(2026, 12, 10), DateTime(2026, 12, 13));
      expect(c.previous(), Period.custom(DateTime(2026, 12, 7), DateTime(2026, 12, 10)));
    });

    test('like for like: last month up to the same day and time, clamped', () {
      Period lfl(DateTime now) => Period.month(now).likeForLike(now);
      expect(lfl(DateTime(2027, 3, 31, 8)).end, DateTime(2027, 3));
      expect(lfl(DateTime(2027, 3, 29, 8)).end, DateTime(2027, 3));
      expect(lfl(DateTime(2027, 3, 28, 8)).end, DateTime(2027, 2, 28, 8));
      expect(lfl(DateTime(2028, 3, 29, 8)).end, DateTime(2028, 2, 29, 8), reason: 'leap year');
      expect(lfl(DateTime(2027, 1, 15)).end, DateTime(2026, 12, 15));
      expect(lfl(DateTime(2027, 1, 15)).start, DateTime(2026, 12));
      // At 00:00 on the 1st the window is empty.
      final empty = lfl(DateTime(2026, 12));
      expect(empty.start, empty.end);
      expect(empty.contains(DateTime(2026, 11)), isFalse);
    });

    test('like for like for a week and past the end', () {
      final w = Period.week(DateTime(2026, 12, 3, 10));
      expect(w.likeForLike(DateTime(2026, 12, 3, 10)).end, DateTime(2026, 11, 26, 10));
      expect(w.likeForLike(DateTime(2027)), w.previous());
      expect(() => w.likeForLike(DateTime(2026, 11)), throwsArgumentError);
    });

    test('rejects an end before the start', () {
      expect(() => Period.custom(DateTime(2026, 12, 2), DateTime(2026, 12, 1)), throwsArgumentError);
    });
  });

  test('percentChange rounds half away from zero like double.round', () {
    expect(percentChange(150, 100), 50);
    expect(percentChange(50, 100), -50);
    expect(percentChange(1, 0), isNull);
    expect(percentChange(3, 200), -99); // -98.5 -> -99
    expect(percentChange(201, 200), 1); // 0.5 -> 1
    for (var before = 1; before < 300; before += 7) {
      for (var now = 0; now < 900; now += 13) {
        expect(percentChange(now, before), ((now - before) * 100 / before).round(), reason: '$now vs $before');
      }
    }
  });

  test('medianOf', () {
    expect(medianOf([3, 1, 2]), 2);
    expect(medianOf([4, 1, 2, 3]), 2);
    expect(() => medianOf([]), throwsArgumentError);
  });
}
