/// Why a payment may be unusual. Reasons and magnitudes only: whether to
/// tell the user is the caller's decision.
library;

import 'payment.dart';
import 'stats.dart';

enum AnomalyReason {
  /// No earlier payment with this payee key in this flow.
  newPayee,

  /// Far above the median of this payee's earlier payments (median + k·MAD,
  /// with a floor so a steady series does not flag a small rise).
  farAboveUsual,

  /// At an odd local hour (only when [Payment.timeKnown]).
  oddHour,
}

final class Anomaly {
  const Anomaly({
    required this.payment,
    required this.reasons,
    this.usualMinor,
    this.history = 0,
    this.percentOfUsual,
    this.spreadsAbove,
  });

  final Payment payment;

  /// In [AnomalyReason] order; empty when nothing is unusual.
  final List<AnomalyReason> reasons;

  /// The median of the payee's earlier payments, when there are any.
  final int? usualMinor;

  /// How many earlier payments of the payee were compared.
  final int history;

  /// The amount in percent of [usualMinor] (250 = two and a half times),
  /// floored; null without history or when the usual is 0.
  final int? percentOfUsual;

  /// How many spreads above the usual the amount is, floored (the
  /// threshold is `madFactor` spreads); null with too little history.
  final int? spreadsAbove;

  bool get unusual => reasons.isNotEmpty;
}

/// Scores [payment] against [history] (any payments; only earlier ones of
/// the same payee key and flow are used). [AnomalyReason.farAboveUsual]
/// needs [minHistory] earlier payments; the spread is `max(MAD × 1.5,
/// median / 5, 1)` and the threshold `median + madFactor × spread`.
/// [oddHours] is `[from, to)` in local hours, wrapping past midnight when
/// `from > to`.
Anomaly scoreAnomaly(
  Payment payment,
  Iterable<Payment> history, {
  int minHistory = 3,
  int madFactor = 3,
  (int, int) oddHours = (0, 5),
}) {
  final key = payment.payeeKey;
  final earlier = key == null
      ? const <int>[]
      : [
          for (final p in history)
            if (p.payeeKey == key && p.flow == payment.flow && p.id != payment.id && byTime(p, payment) < 0)
              p.amountMinor,
        ];
  final usual = earlier.isEmpty ? null : medianOf(earlier);
  int? spreads;
  var far = false;
  if (usual != null && earlier.length >= minHistory) {
    final mad = madOf(earlier, usual);
    final spread = [mad * 3 ~/ 2, usual ~/ 5, 1].reduce((a, b) => a > b ? a : b);
    spreads = (payment.amountMinor - usual) ~/ spread;
    far = payment.amountMinor > usual + madFactor * spread;
  }
  final (from, to) = oddHours;
  final h = payment.at.hour;
  final odd = payment.timeKnown && (from <= to ? h >= from && h < to : h >= from || h < to);
  return Anomaly(
    payment: payment,
    reasons: List.unmodifiable([
      if (key != null && earlier.isEmpty) AnomalyReason.newPayee,
      if (far) AnomalyReason.farAboveUsual,
      if (odd) AnomalyReason.oddHour,
    ]),
    usualMinor: usual,
    history: earlier.length,
    percentOfUsual: usual == null || usual == 0 ? null : payment.amountMinor * 100 ~/ usual,
    spreadsAbove: spreads,
  );
}
