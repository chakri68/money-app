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

    test('quarter and year', () {
      expect(Period.quarter(DateTime(2026, 12, 3)), Period.quarter(DateTime(2026, 10)));
      expect(Period.quarter(DateTime(2026, 12, 3)).start, DateTime(2026, 10));
      expect(Period.quarter(DateTime(2026, 12, 3)).end, DateTime(2027));
      expect(Period.quarter(DateTime(2027, 1, 9)).previous(), Period.quarter(DateTime(2026, 12)));
      expect(Period.year(DateTime(2028, 6)).dayCount, 366);
      expect(Period.year(DateTime(2028, 6)).previous(), Period.year(DateTime(2027)));
    });

    test('previous of a custom year is a calendar year, across a leap year', () {
      final y = Period.custom(DateTime(2025), DateTime(2026));
      expect(y.previous(), Period.custom(DateTime(2024), DateTime(2025)));
      final q = Period.custom(DateTime(2024, 3, 15), DateTime(2024, 6, 15));
      expect(q.previous(), Period.custom(DateTime(2023, 12, 15), DateTime(2024, 3, 15)));
    });

    test('like for like for a year, a quarter and further back', () {
      final y = Period.year(DateTime(2028));
      expect(y.likeForLike(DateTime(2028, 2, 29, 10)).end, DateTime(2027, 3), reason: 'all of Feb 2027');
      expect(y.likeForLike(DateTime(2028, 6, 10, 10)).end, DateTime(2027, 6, 10, 10));
      final q = Period.quarter(DateTime(2027, 3, 31, 8));
      expect(q.likeForLike(DateTime(2027, 3, 31, 8)).end, DateTime(2026, 12, 31, 8));
      final q2 = Period.quarter(DateTime(2027, 5, 31, 8));
      expect(q2.likeForLike(DateTime(2027, 5, 31, 8)).end, DateTime(2027, 3), reason: 'all of February');
      final m = Period.month(DateTime(2026, 12, 3, 12));
      expect(
        m.likeForLike(DateTime(2026, 12, 3, 12), back: 2),
        Period.custom(DateTime(2026, 10), DateTime(2026, 10, 3, 12)),
      );
    });

    test('UTC inputs are read as local', () {
      final t = DateTime(2026, 12, 1, 2, 30);
      expect(Period.month(t.toUtc()), Period.month(t));
      expect(Period.day(t.toUtc()), Period.day(t));
      expect(Period.month(t).dayIndex(t.toUtc()), 0);
      expect(Period.custom(t.toUtc(), t.add(const Duration(hours: 1)).toUtc()).start.isUtc, isFalse);
    });

    test('an empty window has no days', () {
      final t = DateTime(2026, 12, 1, 9);
      expect(Period.custom(t, t).dayCount, 0);
    });

    test('describe', () {
      expect(Period.day(DateTime(2026, 12, 3, 9)).describe(), '2026-12-03');
      expect(Period.week(DateTime(2026, 12, 3)).describe(), 'week of 2026-11-30');
      expect(Period.month(DateTime(2026, 12, 3)).describe(), '2026-12');
      expect(Period.quarter(DateTime(2026, 12, 3)).describe(), '2026 Q4');
      expect(Period.year(DateTime(2026, 12, 3)).describe(), '2026');
      expect(Period.custom(DateTime(2026, 12), DateTime(2026, 12, 3, 12)).describe(), '2026-12-01 to 2026-12-03 12:00');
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
