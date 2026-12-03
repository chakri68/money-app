/// Recurring payments: subscriptions, rent, SIPs, salary.
library;

import 'payment.dart';
import 'stats.dart';

/// How often a recurring payment comes, with the gaps (in days) accepted
/// as that cadence.
enum Cadence {
  weekly(6, 8),
  monthly(27, 34),
  yearly(358, 372);

  const Cadence(this.minDays, this.maxDays);
  final int minDays;
  final int maxDays;

  bool fits(int days) => days >= minDays && days <= maxDays;
}

/// A series of payments to (or from) one payee at a steady cadence and a
/// similar amount.
final class Recurrence {
  const Recurrence({
    required this.payeeKey,
    required this.payee,
    required this.category,
    required this.flow,
    required this.cadence,
    required this.typicalMinor,
    required this.lastMinor,
    required this.lastAt,
    required this.nextAt,
    required this.priceChanged,
    required this.confidence,
    required this.paymentIds,
  });

  final String payeeKey;

  /// The newest payment's display name, if any.
  final String? payee;

  /// The newest payment's category.
  final String category;
  final MoneyFlow flow;
  final Cadence cadence;

  /// The median amount.
  final int typicalMinor;
  final int lastMinor;
  final DateTime lastAt;

  /// When the next one is expected (same day of month for monthly, clamped
  /// to the month's end; same date for yearly; a week on for weekly), at the
  /// last one's time of day.
  final DateTime nextAt;

  /// The last amount is outside the tolerance of the ones before it.
  final bool priceChanged;

  /// 0..100: how regular the gaps and amounts are, and how long the series.
  final int confidence;

  /// Oldest first.
  final List<String> paymentIds;
}

/// The recurring series in [payments], soonest expected first (ties by
/// payee key). A series is one payee key and flow; it needs
/// [minOccurrences] payments (2 for yearly), at least 3 in 4 gaps of one
/// [Cadence], and at least 3 in 4 amounts within [tolerancePercent] of the
/// median. Deterministic and independent of input order.
List<Recurrence> findRecurrences(Iterable<Payment> payments, {int tolerancePercent = 15, int minOccurrences = 3}) {
  final groups = <(String, MoneyFlow), List<Payment>>{};
  for (final p in payments) {
    if (p.payeeKey case final key?) (groups[(key, p.flow)] ??= []).add(p);
  }
  final out = <Recurrence>[];
  for (final MapEntry(key: (key, flow), value: list) in groups.entries) {
    list.sort(byTime);
    if (list.length < 2) continue;
    final gaps = [for (var i = 1; i < list.length; i++) daysBetween(list[i - 1].at, list[i].at)];
    Cadence? cadence;
    var fit = 0;
    for (final c in Cadence.values) {
      final n = gaps.where(c.fits).length;
      if (n > fit) (cadence, fit) = (c, n);
    }
    if (cadence == null || fit * 4 < gaps.length * 3) continue;
    if (list.length < (cadence == Cadence.yearly ? 2 : minOccurrences)) continue;
    final amounts = [for (final p in list) p.amountMinor];
    final typical = medianOf(amounts);
    bool near(int a, int to) => (a - to).abs() * 100 <= to * tolerancePercent;
    final steady = amounts.where((a) => near(a, typical)).length;
    if (steady * 4 < amounts.length * 3) continue;
    final last = list.last;
    final earlier = amounts.sublist(0, amounts.length - 1);
    out.add(
      Recurrence(
        payeeKey: key,
        payee: last.payee,
        category: last.category,
        flow: flow,
        cadence: cadence,
        typicalMinor: typical,
        lastMinor: last.amountMinor,
        lastAt: last.at,
        nextAt: _next(cadence, list),
        priceChanged: !near(last.amountMinor, medianOf(earlier)),
        confidence: 100 * fit * steady * (gaps.length < 4 ? gaps.length : 4) ~/ (gaps.length * amounts.length * 4),
        paymentIds: List.unmodifiable([for (final p in list) p.id]),
      ),
    );
  }
  out.sort((a, b) {
    final c = a.nextAt.compareTo(b.nextAt);
    return c != 0 ? c : a.payeeKey.compareTo(b.payeeKey);
  });
  return out;
}

DateTime _next(Cadence cadence, List<Payment> series) {
  final t = series.last.at;
  DateTime on(int y, int m, int d) => DateTime(y, m, d, t.hour, t.minute, t.second, t.millisecond, t.microsecond);
  switch (cadence) {
    case Cadence.weekly:
      return on(t.year, t.month, t.day + 7);
    case Cadence.monthly:
      // A payment on the 31st lands on the 30th in a short month: keep the
      // series' own day when the last one sat on a month's end.
      final monthEnd = t.day == daysInMonth(t.year, t.month);
      final day = monthEnd ? series.map((p) => p.at.day).reduce((a, b) => a > b ? a : b) : t.day;
      final days = daysInMonth(t.year, t.month + 1);
      return on(t.year, t.month + 1, day < days ? day : days);
    case Cadence.yearly:
      final days = daysInMonth(t.year + 1, t.month);
      return on(t.year + 1, t.month, t.day < days ? t.day : days);
  }
}
