/// Who owes whom, from split payments.
library;

import 'payment.dart';

/// Each person's balance with you over [payments]: positive, they owe you;
/// negative, you owe them. Open parts only ([Share.settled] and
/// [Payment.ownSettled] parts are paid back). Transfers are ignored.
///
/// When you paid ([Payment.paidBy] null), each other person owes you their
/// part of a spend, and you owe them their part of money you received (a
/// refund or a collection you split). When someone else paid, you owe them
/// your part ([Payment.ownShareMinor]) of a spend, and they owe you your part
/// of money they received; the others' parts are between them and that
/// person (see [netBalances]). Everyone who appears is listed, settled
/// people with 0. Exact in paise; independent of input order.
Map<String, int> balancesOf(Iterable<Payment> payments) {
  final out = <String, int>{};
  for (final p in payments) {
    if (p.flow == MoneyFlow.transfer) continue;
    final sign = p.flow == MoneyFlow.spend ? 1 : -1;
    if (p.paidBy case final payer?) {
      out[payer] = (out[payer] ?? 0) - (p.ownSettled ? 0 : sign * p.ownShareMinor);
    } else {
      for (final s in p.shares) {
        out[s.personId] = (out[s.personId] ?? 0) + (s.settled ? 0 : sign * s.amountMinor);
      }
    }
  }
  return out;
}

/// Everyone's net position over [payments], you included as [me]: positive
/// is owed money, negative owes. Sums to zero; feeds [settle] for a group.
/// Same rules as [balancesOf], with the parts between other people counted.
Map<String, int> netBalances(Iterable<Payment> payments, {String me = 'me'}) {
  final out = <String, int>{};
  void move(String owes, String owed, int amount) {
    if (amount == 0 || owes == owed) return;
    out[owes] = (out[owes] ?? 0) - amount;
    out[owed] = (out[owed] ?? 0) + amount;
  }

  for (final p in payments) {
    if (p.flow == MoneyFlow.transfer) continue;
    final holder = p.paidBy ?? me;
    for (final s in p.shares) {
      if (s.settled) continue;
      // A spend: the person owes the payer. Income: the receiver owes them.
      p.flow == MoneyFlow.spend ? move(s.personId, holder, s.amountMinor) : move(holder, s.personId, s.amountMinor);
    }
    if (p.paidBy != null && !p.ownSettled) {
      p.flow == MoneyFlow.spend ? move(me, holder, p.ownShareMinor) : move(holder, me, p.ownShareMinor);
    }
  }
  out.removeWhere((_, v) => v == 0);
  return out;
}

/// What people owe you and what you owe, from balances (as [balancesOf]
/// gives them).
({int owedToYou, int youOwe}) balanceTotals(Iterable<int> balances) {
  var owed = 0;
  var owe = 0;
  for (final b in balances) {
    if (b > 0) owed += b;
    if (b < 0) owe -= b;
  }
  return (owedToYou: owed, youOwe: owe);
}
