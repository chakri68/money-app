import 'dart:math';

import 'package:money_domain/money_domain.dart';
import 'package:test/test.dart';

void main() {
  test('equal split gives leftover paise to earliest entries', () {
    expect(allocateEqually(100, 3), [34, 33, 33]);
    expect(allocateEqually(-100, 3), [-34, -33, -33]);
    expect(allocateEqually(0, 4), [0, 0, 0, 0]);
  });

  test('largest remainder wins before index', () {
    // 10 over 1:1:2 -> 2.5, 2.5, 5 -> leftover 1 goes to index 0 (tie).
    expect(allocateLargestRemainder(10, [1, 1, 2]), [3, 2, 5]);
    // 7 over 1:3 -> 1.75, 5.25 -> leftover to index 0 (.75 > .25).
    expect(allocateLargestRemainder(7, [1, 3]), [2, 5]);
  });

  test('zero weights get nothing', () {
    expect(allocateLargestRemainder(101, [0, 1, 0, 1]), [0, 51, 0, 50]);
  });

  test('rejects invalid weights', () {
    expect(() => allocateLargestRemainder(1, []), throwsArgumentError);
    expect(() => allocateLargestRemainder(1, [0, 0]), throwsArgumentError);
    expect(() => allocateLargestRemainder(1, [1, -1]), throwsArgumentError);
  });

  test('does not overflow on large amounts and weights', () {
    final r = allocateLargestRemainder(maxAbsMinor, [999999999, 1, 7]);
    expect(r.reduce((a, b) => a + b), maxAbsMinor);
  });

  test('property: always sums exactly and is deterministic', () {
    final rnd = Random(42);
    for (var i = 0; i < 5000; i++) {
      final n = 1 + rnd.nextInt(8);
      final weights = List.generate(n, (_) => rnd.nextInt(1000));
      if (weights.every((w) => w == 0)) weights[0] = 1;
      final total = rnd.nextInt(10000000) - 2000000;
      final a = allocateLargestRemainder(total, weights);
      expect(a.reduce((x, y) => x + y), total);
      expect(allocateLargestRemainder(total, weights), a);
      for (var j = 0; j < n; j++) {
        if (weights[j] == 0) expect(a[j], 0);
        if (total >= 0) expect(a[j], greaterThanOrEqualTo(0));
        if (total <= 0) expect(a[j], lessThanOrEqualTo(0));
      }
    }
  });
}
