/// Why a payment may be unusual. Reasons only: whether to tell the user is
/// the caller's decision.
library;

import 'payment.dart';
import 'stats.dart';

enum AnomalyReason {
  /// No earlier payment with this payee key in this flow.
  newPayee,

  /// Far above the median of this payee's earlier payments (median + k·MAD,
  /// with a floor so a steady series does not flag a small rise).
  farAboveUsual,

  /// At an odd local hour.
  oddHour,
}

final class Anomaly {
  const Anomaly({required this.payment, required this.reasons, this.usualMinor, this.history = 0});

  final Payment payment;

  /// In [AnomalyReason] order; empty when nothing is unusual.
  final List<AnomalyReason> reasons;

  /// The median of the payee's earlier payments, when there are any.
  final int? usualMinor;

  /// How many earlier payments of the payee were compared.
  final int history;

  bool get unusual => reasons.isNotEmpty;
}

/// Scores [payment] against [history] (any payments; only earlier ones of
/// the same payee key and flow are used). [farAbove] needs [minHistory]
/// earlier payments; the threshold is `median + madFactor × max(MAD × 1.5,
/// median / 5, 1)`. [oddHours] is `[from, to)` in local hours, wrapping past
/// midnight when `from > to`.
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
  var far = false;
  if (usual != null && earlier.length >= minHistory) {
    final mad = madOf(earlier, usual);
    final spread = [mad * 3 ~/ 2, usual ~/ 5, 1].reduce((a, b) => a > b ? a : b);
    far = payment.amountMinor > usual + madFactor * spread;
  }
  final (from, to) = oddHours;
  final h = payment.at.hour;
  final odd = from <= to ? h >= from && h < to : h >= from || h < to;
  return Anomaly(
    payment: payment,
    reasons: List.unmodifiable([
      if (key != null && earlier.isEmpty) AnomalyReason.newPayee,
      if (far) AnomalyReason.farAboveUsual,
      if (odd) AnomalyReason.oddHour,
    ]),
    usualMinor: usual,
    history: earlier.length,
  );
}
