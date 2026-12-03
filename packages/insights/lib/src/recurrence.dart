/// Recurring payments: subscriptions, rent, SIPs, salary.
library;

import 'payment.dart';
import 'stats.dart';

/// How often a recurring payment comes, with the gaps (in days) accepted
/// as that cadence.
enum Cadence {
  weekly(6, 8, 7, 52),
  fortnightly(13, 16, 14, 26),
  monthly(27, 34, 30, 12),
  quarterly(85, 98, 91, 4),
  yearly(358, 372, 365, 1);

  const Cadence(this.minDays, this.maxDays, this.days, this.perYear);
  final int minDays;
  final int maxDays;

  /// The nominal gap.
  final int days;

  /// How many come in a year (a monthly equivalent is `amount * perYear / 12`).
  final int perYear;

  bool fits(int gap) => gap >= minDays && gap <= maxDays;

  /// How late a payment may be before the series counts as lapsed.
  int get graceDays => days ~/ 2;
}

/// A series of payments to (or from) one payee at a steady cadence, at one
/// price or at a price that changed in steps. A neutral fact: whether it is
/// a subscription is the caller's call ([mandate], [spreadPercent] and
/// [otherPayments] help tell one from regular shopping).
final class Recurrence {
  const Recurrence({
    required this.payeeKey,
    required this.payee,
    required this.category,
    required this.flow,
    required this.cadence,
    required this.typicalMinor,
    required this.currentMinor,
    required this.previousMinor,
    required this.lastMinor,
    required this.lastAt,
    required this.nextAt,
    required this.priceChanged,
    required this.priceChangedAt,
    required this.spreadPercent,
    required this.mandate,
    required this.otherPayments,
    required this.lapsed,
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

  /// The median amount over the whole series.
  final int typicalMinor;

  /// The median of the recent payments at the current price: what the next
  /// one should cost.
  final int currentMinor;

  /// The median at the price before the current one, if it changed.
  final int? previousMinor;
  final int lastMinor;
  final DateTime lastAt;

  /// When the next one is expected (same day of month for monthly and
  /// quarterly, clamped to the month's end; same date for yearly; a week or
  /// two on for weekly and fortnightly), at the last one's time of day.
  final DateTime nextAt;

  /// The newest payment shows a new price (the moment to say so): the first
  /// at it, or the second when the step was beyond half to twice (a single
  /// payment that far off is not taken as the series' price until a second
  /// confirms it).
  final bool priceChanged;

  /// When the current price started, if the price changed.
  final DateTime? priceChangedAt;

  /// (max − min) of the payments at the current price, in percent of
  /// [currentMinor]: 0 for a fixed price; groceries vary.
  final int spreadPercent;

  /// Some payment in the series came through a mandate or AutoPay.
  final bool mandate;

  /// Other payments to the same payee (same flow) during the series: high
  /// for a shop you also buy from.
  final int otherPayments;

  /// No payment came by [nextAt] plus half a cadence (as of `now`).
  final bool lapsed;

  /// 0..100: how regular the gaps are, how long the series is, and how
  /// fixed the price is.
  final int confidence;

  /// Oldest first.
  final List<String> paymentIds;
}

/// The recurring series in [payments] as of [now], soonest expected first
/// (ties by payee key, flow, first payment id). Deterministic and
/// independent of input order.
///
/// Per payee key and flow, payments are banded by amount (within
/// [tolerancePercent] of the band's smallest), so a subscription at a shop
/// you also buy from is its own candidate; when a band keeps no cadence,
/// its most common exact amount is tried alone. Two payments to one payee on the
/// same day in one band are two parallel series. A band that starts one
/// cadence after another ends continues it at a new price when it keeps
/// that cadence itself, or, as a single payment, once the old-price renewal
/// has not come by the expected date plus a few days and its amount is
/// within half to twice the old price (a ₹50 order after a
/// cancelled ₹649 plan is a one-off, and the series lapses); payments of
/// other amounts between are ignored. When several could, the one keeping the
/// cadence and closest to the expected date does.
/// A series needs at least 3 in 4 gaps of one [Cadence] and
/// [minOccurrences] payments (yearly: at most 2).
List<Recurrence> findRecurrences(
  Iterable<Payment> payments, {
  required DateTime now,
  int tolerancePercent = 15,
  int minOccurrences = 3,
  int recent = 6,
}) {
  now = now.toLocal();
  final groups = <(String, MoneyFlow), List<Payment>>{};
  for (final p in payments) {
    if (p.payeeKey case final key?) (groups[(key, p.flow)] ??= []).add(p);
  }
  final out = <Recurrence>[];
  for (final MapEntry(key: (key, flow), value: all) in groups.entries) {
    all.sort(byTime);
    final pieces = [for (final band in _bands(all, tolerancePercent)) ..._pieces(band)]
      ..sort((a, b) => byTime(a.first, b.first));
    final chains = <List<List<Payment>>>[];
    for (final (i, piece) in pieces.indexed) {
      List<List<Payment>>? into;
      for (final chain in chains) {
        final series = chain.expand((s) => s).toList();
        final cadence = _cadenceOf(series);
        final price = medianOf(chain.last.map((p) => p.amountMinor));
        if (cadence == null || !_continues(piece, series, cadence, now, price)) continue;
        // Payments of other amounts between are ignored (a shop you also
        // buy from); of the pieces that could continue the series, the one
        // that keeps its cadence and comes closest to the expected date does.
        final expected = _next(cadence, series);
        int rank(List<Payment> p) =>
            (p.length > 1 && _cadenceOf(p) == cadence ? 0 : 100000) + daysBetween(expected, p.first.at).abs();
        final rivals = [
          for (final other in pieces.skip(i + 1))
            if (_continues(other, series, cadence, now, price)) other,
        ];
        if (rivals.any((r) => rank(r) < rank(piece))) continue;
        into = chain;
        break;
      }
      if (into != null) {
        into.add(piece);
      } else {
        chains.add([piece]);
      }
    }
    for (final chain in chains) {
      final r = _recurrence(key, flow, chain, all, now, tolerancePercent, minOccurrences, recent);
      if (r != null) out.add(r);
    }
  }
  out.sort((a, b) {
    var c = a.nextAt.compareTo(b.nextAt);
    if (c == 0) c = a.payeeKey.compareTo(b.payeeKey);
    if (c == 0) c = a.flow.index.compareTo(b.flow.index);
    return c != 0 ? c : a.paymentIds.first.compareTo(b.paymentIds.first);
  });
  return out;
}

Recurrence? _recurrence(
  String key,
  MoneyFlow flow,
  List<List<Payment>> segments,
  List<Payment> all,
  DateTime now,
  int tolerance,
  int minOccurrences,
  int recent,
) {
  segments = _withSteps(segments, now);
  final series = segments.expand((s) => s).toList()..sort(byTime);
  if (series.length < 2) return null;
  final gaps = [for (var i = 1; i < series.length; i++) daysBetween(series[i - 1].at, series[i].at)];
  final (cadence, fit) = _best(gaps);
  if (cadence == null || fit * 4 < gaps.length * 3) return null;
  final needed = cadence == Cadence.yearly && minOccurrences > 2 ? 2 : minOccurrences;
  if (series.length < needed) return null;

  final current = segments.last;
  final window = current.length > recent ? current.sublist(current.length - recent) : current;
  final currentMinor = medianOf(window.map((p) => p.amountMinor));
  // Over the whole current price level: a fixed price has none.
  final amounts = [for (final p in current) p.amountMinor];
  final spread = currentMinor == 0
      ? 0
      : (amounts.reduce((a, b) => a > b ? a : b) - amounts.reduce((a, b) => a < b ? a : b)) * 100 ~/ currentMinor;
  final before = segments.length > 1 ? segments[segments.length - 2] : null;
  final last = series.last;
  final next = _next(cadence, series);
  final ids = {for (final p in series) p.id};
  final others = all.where((p) => !ids.contains(p.id) && byTime(p, series.first) > 0 && byTime(p, last) < 0).length;
  final tol = tolerance < 1 ? 1 : tolerance;
  final capped = spread < tol ? spread : tol;
  final length = gaps.length < 4 ? gaps.length : 4;
  return Recurrence(
    payeeKey: key,
    payee: last.payee,
    category: last.category,
    flow: flow,
    cadence: cadence,
    typicalMinor: medianOf(series.map((p) => p.amountMinor)),
    currentMinor: currentMinor,
    previousMinor: before == null ? null : medianOf(before.map((p) => p.amountMinor)),
    lastMinor: last.amountMinor,
    lastAt: last.at,
    nextAt: next,
    // The newest payment is when the change shows: the first at the new
    // price, or the second when a step beyond half to twice joined only
    // with it.
    priceChanged:
        before != null &&
        (current.length == 1 ||
            (current.length == 2 && !_plausibleStep(current.first.amountMinor, medianOf(before.map((p) => p.amountMinor))))),
    priceChangedAt: before == null ? null : current.first.at,
    spreadPercent: spread,
    mandate: series.any((p) => p.mandate),
    otherPayments: others,
    lapsed: now.isAfter(DateTime(next.year, next.month, next.day + cadence.graceDays, next.hour, next.minute)),
    confidence: 100 * fit * length * (4 * tol - 3 * capped) ~/ (gaps.length * 4 * 4 * tol),
    paymentIds: List.unmodifiable([for (final p in series) p.id]),
  );
}

/// [piece] could continue [series] (oldest first) at [cadence] as of [now]:
/// it starts after the series' last payment, one cadence on, and either
/// keeps that cadence itself (several payments; an irregular piece never
/// continues a series) or is a single payment at a new price that is
/// plausible and confirmed: half to twice [priceMinor]
/// (the series' current price), and the renewal at the old price has not
/// come by the expected date plus [_confirmDays]. Until then a one-off just
/// before a renewal (a ₹50 order two days before it) cannot pass for a
/// price change; and a one-off of another size near the old date after a
/// cancellation never does (the series lapses instead).
bool _continues(List<Payment> piece, List<Payment> series, Cadence cadence, DateTime now, int priceMinor) {
  final last = series.last;
  if (byTime(last, piece.first) >= 0) return false;
  if (!cadence.fits(daysBetween(last.at, piece.first.at))) return false;
  if (piece.length > 1) return _cadenceOf(piece) == cadence;
  return _plausibleStep(piece.single.amountMinor, priceMinor) && _confirmed(series, cadence, now);
}

/// [segments] with the last one split at exact-price steps: a series
/// inside one amount band (a rise of 5–15%, ₹649 → ₹699) whose payments
/// form runs at one price each (within 1%) is that many segments, so its
/// current price is the newest run's and the change is seen. Every run but
/// the newest needs two payments (three before a newest run of one); a
/// newest run of one counts once it is confirmed (as in [_continues]:
/// the old-price renewal has not come by the expected date plus
/// [_confirmDays]), and until then is left out. Prices that vary
/// (shopping) form no such runs and stay one segment.
List<List<Payment>> _withSteps(List<List<Payment>> segments, DateTime now) {
  final last = [...segments.last]..sort(byTime);
  final runs = <List<Payment>>[];
  for (final p in last) {
    final run = runs.lastOrNull;
    if (run != null && (p.amountMinor - run.first.amountMinor).abs() * 100 <= run.first.amountMinor) {
      run.add(p);
    } else {
      runs.add([p]);
    }
  }
  if (runs.length < 2) return segments;
  for (var i = 0; i < runs.length - 1; i++) {
    if (runs[i].length < 2) return segments;
  }
  final single = runs.last.length == 1;
  if (single && runs[runs.length - 2].length < 3) return segments;
  final earlier = segments.sublist(0, segments.length - 1);
  if (single) {
    final prior = [...earlier.expand((s) => s), ...runs.take(runs.length - 1).expand((r) => r)]..sort(byTime);
    final cadence = _cadenceOf(prior);
    if (cadence == null || !_confirmed(prior, cadence, now)) return [...earlier, ...runs.take(runs.length - 1)];
  }
  return [...earlier, ...runs];
}

/// [amountMinor] is a plausible new price for [priceMinor]: half to twice it.
bool _plausibleStep(int amountMinor, int priceMinor) =>
    amountMinor * _minStepDen >= priceMinor && amountMinor <= priceMinor * _maxStep;

/// The renewal [series] (oldest first) expects at [cadence] has not come by
/// its date plus [_confirmDays] (as of [now]).
bool _confirmed(List<Payment> series, Cadence cadence, DateTime now) {
  final expected = _next(cadence, series);
  final confirm = cadence.graceDays < _confirmDays ? cadence.graceDays : _confirmDays;
  return !now.isBefore(DateTime(expected.year, expected.month, expected.day + confirm, expected.hour, expected.minute));
}

/// How late an old-price renewal may be before a single payment at a new
/// price counts as the price change.
const _confirmDays = 3;

/// A single payment at a new price continues a series only between half
/// and twice its current price (a real price change; a plan changed up or
/// down a tier). Several payments that keep the cadence at a new price
/// continue it whatever the step (they show the cadence themselves).
const _minStepDen = 2;
const _maxStep = 2;

/// The cadence most gaps fit (ties: the shorter), and how many fit.
(Cadence?, int) _best(List<int> gaps) {
  Cadence? cadence;
  var fit = 0;
  for (final c in Cadence.values) {
    final n = gaps.where(c.fits).length;
    if (n > fit) (cadence, fit) = (c, n);
  }
  return (cadence, fit);
}

/// The cadence of [series] (oldest first) when at least 3 in 4 gaps fit it.
Cadence? _cadenceOf(List<Payment> series) {
  if (series.length < 2) return null;
  final gaps = [for (var i = 1; i < series.length; i++) daysBetween(series[i - 1].at, series[i].at)];
  final (cadence, fit) = _best(gaps);
  return cadence != null && fit * 4 >= gaps.length * 3 ? cadence : null;
}

/// [payments] (oldest first) banded by amount: a band holds amounts within
/// [tolerance] percent of its smallest. Each band oldest first.
List<List<Payment>> _bands(List<Payment> payments, int tolerance) {
  final byAmount = [...payments]
    ..sort((a, b) {
      final c = a.amountMinor.compareTo(b.amountMinor);
      return c != 0 ? c : byTime(a, b);
    });
  final bands = <List<Payment>>[];
  for (final p in byAmount) {
    final band = bands.lastOrNull;
    if (band != null && p.amountMinor * 100 <= band.first.amountMinor * (100 + tolerance)) {
      band.add(p);
    } else {
      bands.add([p]);
    }
  }
  return [for (final b in bands) b..sort(byTime)];
}

/// The candidate series of one amount band: its parallel series; or, when
/// none of them keeps a cadence (orders at a shop around a subscription's
/// price), the payments at the band's most common exact amount.
List<List<Payment>> _pieces(List<Payment> band) {
  final series = _parallel(band);
  if (band.length < 3 || series.any((s) => _cadenceOf(s) != null)) return series;
  final counts = <int, int>{};
  for (final p in band) {
    counts[p.amountMinor] = (counts[p.amountMinor] ?? 0) + 1;
  }
  var (mode, n) = (0, 0);
  for (final MapEntry(:key, :value) in counts.entries) {
    if (value > n || (value == n && key < mode)) (mode, n) = (key, value);
  }
  if (n < 2 || n == band.length) return series;
  return _parallel([
    for (final p in band)
      if (p.amountMinor == mode) p,
  ]);
}

/// [band] split into parallel series when it has several payments on one
/// day (two SIPs of the same amount to one fund house): the n-th payment of
/// each day goes to the n-th series.
List<List<Payment>> _parallel(List<Payment> band) {
  final byDay = <DateTime, List<Payment>>{};
  for (final p in band) {
    (byDay[DateTime(p.at.year, p.at.month, p.at.day)] ??= []).add(p);
  }
  final width = byDay.values.fold(0, (a, l) => l.length > a ? l.length : a);
  if (width <= 1) return [band];
  return [
    for (var i = 0; i < width; i++)
      [
        for (final day in byDay.values)
          if (day.length > i) day[i],
      ],
  ];
}

DateTime _next(Cadence cadence, List<Payment> series) {
  final t = series.last.at;
  DateTime on(int y, int m, int d) => DateTime(y, m, d, t.hour, t.minute, t.second, t.millisecond, t.microsecond);
  DateTime monthsOn(int months) {
    // A payment on the 31st lands on the 30th in a short month: keep the
    // series' own day when the last one sat on a month's end.
    final monthEnd = t.day == daysInMonth(t.year, t.month);
    final day = monthEnd ? series.map((p) => p.at.day).reduce((a, b) => a > b ? a : b) : t.day;
    final target = DateTime(t.year, t.month + months);
    final days = daysInMonth(target.year, target.month);
    return on(target.year, target.month, day < days ? day : days);
  }

  return switch (cadence) {
    Cadence.weekly => on(t.year, t.month, t.day + 7),
    Cadence.fortnightly => on(t.year, t.month, t.day + 14),
    Cadence.monthly => monthsOn(1),
    Cadence.quarterly => monthsOn(3),
    Cadence.yearly => monthsOn(12),
  };
}
