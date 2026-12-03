/// Splitting one payment between you and other people (spec §5, the manual
/// first slice): equal, by amounts, or by shares (weights). Exact in minor
/// units: the parts always add up to the payment, and the paise that do not
/// divide evenly are yours (you paid; you never ask anyone for a rounding
/// paisa).
library;

import 'money.dart';

/// How a split's parts were chosen.
enum SplitMethod {
  /// Everyone the same; the remainder paise are yours.
  equal,

  /// Each other person's amount entered; yours is what is left.
  amounts,

  /// Each person (you included) a number of shares; the remainder paise are
  /// yours.
  shares,
}

/// A split that does not add up, or has a negative or empty part.
class InvalidSplit implements Exception {
  const InvalidSplit(this.message);
  final String message;
  @override
  String toString() => 'InvalidSplit($message)';
}

/// Your part and each other person's part of a payment, in minor units.
final class SplitParts {
  const SplitParts(this.yourMinor, this.othersMinor);
  final int yourMinor;

  /// In the order the people were given.
  final List<int> othersMinor;

  int get totalMinor => othersMinor.fold(yourMinor, (a, b) => a + b);

  @override
  bool operator ==(Object o) {
    if (o is! SplitParts || o.yourMinor != yourMinor || o.othersMinor.length != othersMinor.length) return false;
    for (var i = 0; i < othersMinor.length; i++) {
      if (o.othersMinor[i] != othersMinor[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(yourMinor, Object.hashAll(othersMinor));

  @override
  String toString() => 'SplitParts($yourMinor, $othersMinor)';
}

/// [totalMinor] split equally between you and [others] people: each of them
/// gets `total ~/ (others + 1)`, you get the rest (at most [others] paise
/// more than them).
SplitParts splitEqually(int totalMinor, int others) {
  _checkTotal(totalMinor);
  if (others < 1) throw const InvalidSplit('split with at least one other person');
  final each = totalMinor ~/ (others + 1);
  return SplitParts(totalMinor - each * others, List.filled(others, each));
}

/// [totalMinor] split equally between [people] (person ids; [you]: the
/// owner too), exact in paise: each gets the floor, and the remainder paise
/// go to [payer] (who paid never asks anyone for a rounding paisa; the
/// owner's rule for splits, [splitEqually]). Null when nobody is in it or
/// [totalMinor] is negative.
({int yourMinor, Map<int, int> theirs})? equalParts(
  int totalMinor, {
  required bool you,
  required List<int> people,
  int? payer,
}) {
  final n = people.length + (you ? 1 : 0);
  if (n == 0 || totalMinor < 0) return null;
  final each = totalMinor ~/ n;
  final rest = totalMinor - each * n;
  final theirs = {for (final p in people) p: each};
  var yours = you ? each : 0;
  if (payer != null && theirs.containsKey(payer)) {
    theirs[payer] = theirs[payer]! + rest;
  } else if (you || people.isEmpty) {
    yours += rest;
  } else {
    theirs[people.first] = theirs[people.first]! + rest;
  }
  return (yourMinor: yours, theirs: theirs);
}

/// [totalMinor] split by shares: you have [you] shares, the others [others].
/// Each other person gets `floor(total * w / W)` (exact, BigInt), you get the
/// rest, so you never get less than your proportion and at most
/// `others.length` paise more.
SplitParts splitByShares(int totalMinor, {required int you, required List<int> others}) {
  _checkTotal(totalMinor);
  if (others.isEmpty) throw const InvalidSplit('split with at least one other person');
  if (you < 0 || others.any((w) => w < 0)) throw const InvalidSplit('shares must not be negative');
  final sum = others.fold(you, (a, b) => a + b);
  if (sum == 0) throw const InvalidSplit('at least one share');
  final total = BigInt.from(totalMinor);
  final w = BigInt.from(sum);
  final parts = [for (final s in others) (total * BigInt.from(s) ~/ w).toInt()];
  return SplitParts(totalMinor - parts.fold(0, (a, b) => a + b), parts);
}

/// [totalMinor] split by amounts: the others' parts are [others]; yours is
/// what is left. Throws [InvalidSplit] when a part is negative or they come
/// to more than the payment.
SplitParts splitByAmounts(int totalMinor, List<int> others) {
  _checkTotal(totalMinor);
  if (others.isEmpty) throw const InvalidSplit('split with at least one other person');
  if (others.any((a) => a < 0)) throw const InvalidSplit('amounts must not be negative');
  final theirs = others.fold(0, (a, b) => a + checkedMinor(b));
  if (theirs > totalMinor) throw const InvalidSplit('the amounts come to more than the payment');
  return SplitParts(totalMinor - theirs, List.of(others));
}

/// Checks a split to be stored: at least one other person, each other
/// person's part above zero (someone with nothing to pay is not in the
/// split), yours not negative, and the parts add up to [totalMinor] exactly.
/// Throws [InvalidSplit].
void checkSplit(int totalMinor, SplitParts parts) {
  _checkTotal(totalMinor);
  if (parts.othersMinor.isEmpty) throw const InvalidSplit('split with at least one other person');
  if (parts.yourMinor < 0 || parts.othersMinor.any((a) => a < 0)) {
    throw const InvalidSplit('parts must not be negative');
  }
  if (parts.othersMinor.any((a) => a == 0)) throw const InvalidSplit("another person's part is zero");
  if (parts.totalMinor != totalMinor) throw const InvalidSplit('the parts do not add up to the payment');
}

void _checkTotal(int totalMinor) {
  checkedMinor(totalMinor);
  if (totalMinor <= 0) throw const InvalidSplit('only a positive amount can be split');
}
