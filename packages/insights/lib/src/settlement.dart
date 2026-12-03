/// Settling up a group: few transfers, exact in paise.
library;

/// [from] pays [to] [amountMinor].
final class Transfer {
  const Transfer(this.from, this.to, this.amountMinor);
  final String from;
  final String to;
  final int amountMinor;

  @override
  bool operator ==(Object other) =>
      other is Transfer && other.from == from && other.to == to && other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(from, to, amountMinor);

  @override
  String toString() => 'Transfer($from -> $to, $amountMinor)';
}

/// Transfers that bring every balance in [balances] to zero (positive: is
/// owed money; negative: owes). The balances must sum to zero. Greedy,
/// largest first (ties by id): the largest debtor pays the largest creditor,
/// so each transfer clears at least one person and there are at most n − 1
/// transfers for n people with a balance. Deterministic.
List<Transfer> settle(Map<String, int> balances) {
  final sum = balances.values.fold(0, (a, b) => a + b);
  if (sum != 0) throw ArgumentError.value(balances, 'balances', 'must sum to zero (sum $sum)');
  final left = {
    for (final MapEntry(:key, :value) in balances.entries)
      if (value != 0) key: value,
  };
  final out = <Transfer>[];
  while (left.isNotEmpty) {
    String pick(bool owed) {
      final ids = [
        for (final MapEntry(:key, :value) in left.entries)
          if (owed ? value > 0 : value < 0) key,
      ];
      ids.sort((a, b) {
        final c = left[b]!.abs().compareTo(left[a]!.abs());
        return c != 0 ? c : a.compareTo(b);
      });
      return ids.first;
    }

    final debtor = pick(false);
    final creditor = pick(true);
    final amount = [-left[debtor]!, left[creditor]!].reduce((a, b) => a < b ? a : b);
    out.add(Transfer(debtor, creditor, amount));
    for (final (id, delta) in [(debtor, amount), (creditor, -amount)]) {
      final v = left[id]! + delta;
      if (v == 0) {
        left.remove(id);
      } else {
        left[id] = v;
      }
    }
  }
  return out;
}
