/// Exact proportional allocation in minor units (largest-remainder method).
library;

import 'money.dart';

/// Splits [total] minor units across [weights] so that the result sums to
/// exactly [total].
///
/// * Each share is floor(total * w / W); leftover units go one at a time to the
///   entries with the largest fractional remainder.
/// * Ties are broken by index (earlier wins), so results are deterministic for
///   a given input order.
/// * Negative totals (discounts) are allocated on the absolute value and then
///   negated, so a discount never makes any share "more negative" than its
///   proportion warrants.
/// * Zero-weight entries always get 0.
List<int> allocateLargestRemainder(int total, List<int> weights) {
  checkedMinor(total);
  if (weights.isEmpty) {
    throw ArgumentError.value(weights, 'weights', 'must not be empty');
  }
  for (final w in weights) {
    if (w < 0) throw ArgumentError.value(w, 'weight', 'must be >= 0');
  }
  final sumW = weights.fold<int>(0, (a, b) => a + b);
  if (sumW == 0) {
    if (total == 0) return List.filled(weights.length, 0);
    throw ArgumentError('cannot allocate $total over all-zero weights');
  }

  final sign = total < 0 ? -1 : 1;
  final absTotal = BigInt.from(total.abs());
  final bigW = BigInt.from(sumW);

  final shares = List<int>.filled(weights.length, 0);
  final remainders = List<BigInt>.filled(weights.length, BigInt.zero);
  var allocated = 0;
  for (var i = 0; i < weights.length; i++) {
    final product = absTotal * BigInt.from(weights[i]);
    shares[i] = (product ~/ bigW).toInt();
    remainders[i] = product.remainder(bigW);
    allocated += shares[i];
  }

  var leftover = total.abs() - allocated; // 0 <= leftover < weights.length
  if (leftover > 0) {
    final order = List<int>.generate(weights.length, (i) => i)
      ..removeWhere((i) => weights[i] == 0)
      ..sort((a, b) {
        final c = remainders[b].compareTo(remainders[a]);
        return c != 0 ? c : a.compareTo(b);
      });
    for (final i in order) {
      if (leftover == 0) break;
      shares[i] += 1;
      leftover--;
    }
  }

  return [for (final s in shares) s * sign];
}

/// Equal split helper.
List<int> allocateEqually(int total, int count) =>
    allocateLargestRemainder(total, List.filled(count, 1));
