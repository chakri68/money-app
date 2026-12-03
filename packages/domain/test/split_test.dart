import 'dart:math';

import 'package:money_domain/money_domain.dart';
import 'package:test/test.dart';

void main() {
  group('equal', () {
    test('remainder paise are yours', () {
      expect(splitEqually(100, 2), const SplitParts(34, [33, 33]));
      expect(splitEqually(101, 3), const SplitParts(26, [25, 25, 25]));
      expect(splitEqually(103, 3), const SplitParts(28, [25, 25, 25]));
      expect(splitEqually(1, 2), const SplitParts(1, [0, 0]));
      expect(splitEqually(90000, 2), const SplitParts(30000, [30000, 30000]));
    });

    test('needs a positive amount and someone else', () {
      expect(() => splitEqually(0, 1), throwsA(isA<InvalidSplit>()));
      expect(() => splitEqually(-5, 1), throwsA(isA<InvalidSplit>()));
      expect(() => splitEqually(100, 0), throwsA(isA<InvalidSplit>()));
    });
  });

  group('shares', () {
    test('others get the floor of their share; you get the rest', () {
      // 1000 over you 1, A 1, B 2: 250, 250, 500.
      expect(splitByShares(1000, you: 1, others: [1, 2]), const SplitParts(250, [250, 500]));
      // 100 over 1:1:1: 33 each to them, 34 to you.
      expect(splitByShares(100, you: 1, others: [1, 1]), const SplitParts(34, [33, 33]));
      // You may take no share: only the rounding paise stay with you.
      expect(splitByShares(100, you: 0, others: [1, 2]), const SplitParts(1, [33, 66]));
    });

    test('rejects negative or all-zero shares', () {
      expect(() => splitByShares(100, you: 1, others: []), throwsA(isA<InvalidSplit>()));
      expect(() => splitByShares(100, you: 0, others: [0]), throwsA(isA<InvalidSplit>()));
      expect(() => splitByShares(100, you: 1, others: [-1]), throwsA(isA<InvalidSplit>()));
    });

    test('no overflow on the largest amounts', () {
      final p = splitByShares(maxAbsMinor, you: 1 << 20, others: [1 << 30, 3]);
      expect(p.totalMinor, maxAbsMinor);
    });
  });

  group('amounts', () {
    test('yours is what is left', () {
      expect(splitByAmounts(1000, [300, 200]), const SplitParts(500, [300, 200]));
      expect(splitByAmounts(1000, [1000]), const SplitParts(0, [1000]));
    });

    test('rejects more than the payment and negative amounts', () {
      expect(() => splitByAmounts(1000, [600, 401]), throwsA(isA<InvalidSplit>()));
      expect(() => splitByAmounts(1000, [-1]), throwsA(isA<InvalidSplit>()));
      expect(() => splitByAmounts(1000, []), throwsA(isA<InvalidSplit>()));
    });
  });

  test('checkSplit accepts exact parts only', () {
    checkSplit(100, const SplitParts(34, [33, 33]));
    expect(() => checkSplit(100, const SplitParts(33, [33, 33])), throwsA(isA<InvalidSplit>()));
    expect(() => checkSplit(100, const SplitParts(-1, [101])), throwsA(isA<InvalidSplit>()));
    expect(() => checkSplit(100, const SplitParts(100, [])), throwsA(isA<InvalidSplit>()));
    // Someone with nothing to pay: remove them instead.
    expect(() => checkSplit(100, const SplitParts(100, [0])), throwsA(isA<InvalidSplit>()));
    checkSplit(100, const SplitParts(0, [100]));
  });

  group('properties (random payments and people)', () {
    final rnd = Random(20261203);
    int amount() => switch (rnd.nextInt(3)) {
      0 => 1 + rnd.nextInt(100),
      1 => 1 + rnd.nextInt(10000000),
      _ => 1 + rnd.nextInt(1 << 32) * 1000,
    };

    void holds(int total, SplitParts p, {required String why}) {
      expect(p.totalMinor, total, reason: 'sum: $why');
      expect(p.yourMinor, greaterThanOrEqualTo(0), reason: 'yours: $why');
      for (final o in p.othersMinor) {
        expect(o, greaterThanOrEqualTo(0), reason: 'theirs: $why');
      }
      if (p.othersMinor.every((o) => o > 0)) {
        checkSplit(total, p);
      } else {
        expect(() => checkSplit(total, p), throwsA(isA<InvalidSplit>()));
      }
    }

    test('equal: exact sum, never negative, you get at most n paise more, deterministic', () {
      for (var i = 0; i < 3000; i++) {
        final total = amount();
        final n = 1 + rnd.nextInt(12);
        final p = splitEqually(total, n);
        holds(total, p, why: '$total / $n');
        expect(p.othersMinor.toSet().length, 1);
        expect(p.yourMinor - p.othersMinor.first, inInclusiveRange(0, n));
        expect(splitEqually(total, n), p);
      }
    });

    test('shares: exact sum, never negative, others never above their proportion', () {
      for (var i = 0; i < 3000; i++) {
        final total = amount();
        final others = [for (var j = 0; j < 1 + rnd.nextInt(8); j++) rnd.nextInt(6)];
        final you = rnd.nextInt(6);
        if (others.fold(you, (a, b) => a + b) == 0) continue;
        final p = splitByShares(total, you: you, others: others);
        holds(total, p, why: '$total by $you $others');
        final w = others.fold(you, (a, b) => a + b);
        for (var j = 0; j < others.length; j++) {
          // floor(total * w_j / W) exactly.
          expect(BigInt.from(p.othersMinor[j]) * BigInt.from(w) <= BigInt.from(total) * BigInt.from(others[j]), isTrue);
        }
        expect(BigInt.from(p.yourMinor) * BigInt.from(w) >= BigInt.from(total) * BigInt.from(you), isTrue);
      }
    });

    test('amounts: exact sum whenever the amounts fit, else rejected', () {
      for (var i = 0; i < 3000; i++) {
        final total = amount();
        // Each up to half the payment (scaled: nextInt is capped at 2^32).
        final others = [for (var j = 0; j < 1 + rnd.nextInt(6); j++) total ~/ 2 * rnd.nextInt(1001) ~/ 1000];
        final theirs = others.fold(0, (a, b) => a + b);
        if (theirs > total) {
          expect(() => splitByAmounts(total, others), throwsA(isA<InvalidSplit>()));
        } else {
          final p = splitByAmounts(total, others);
          holds(total, p, why: '$total by $others');
          expect(p.othersMinor, others);
        }
      }
    });
  });

  test('equal parts: the rest paise go to the payer, else to you, else the first person', () {
    String parts(({int yourMinor, Map<int, int> theirs})? p) => '${p?.yourMinor} ${p?.theirs}';
    expect(parts(equalParts(1000, you: true, people: [1, 2], payer: 2)), '333 {1: 333, 2: 334}');
    expect(parts(equalParts(1000, you: true, people: [1, 2])), '334 {1: 333, 2: 333}');
    expect(parts(equalParts(1000, you: false, people: [1, 2], payer: 9)), '0 {1: 500, 2: 500}');
    expect(parts(equalParts(1001, you: false, people: [1, 2])), '0 {1: 501, 2: 500}');
    expect(equalParts(1000, you: false, people: const []), isNull);
    expect(equalParts(-1, you: true, people: const [1]), isNull);
  });
}
