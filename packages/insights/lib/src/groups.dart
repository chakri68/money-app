/// Groups and trips (T14): who paid what in a group, each member's share,
/// everyone's net and the settle-up plan; and the owner's balances with
/// people when some payments belong to groups.
library;

import 'balances.dart';
import 'payment.dart';
import 'settlement.dart';

/// One group's payments for [groupSummary] and [balancesWithGroups]: the
/// payments split in it (the owner's, from the ledger, and those a member
/// paid, with [Payment.paidBy]) and the transfers already made between
/// members to settle up ([settled]; `from` paid `to`).
final class GroupPayments {
  const GroupPayments(this.payments, {this.settled = const []});
  final List<Payment> payments;
  final List<Transfer> settled;
}

/// A group in figures. Ids are [Share.personId]s, with the owner as the
/// `me` given to [groupSummary].
final class GroupSummary {
  const GroupSummary({
    required this.totalMinor,
    required this.paidMinor,
    required this.shareMinor,
    required this.net,
    required this.transfers,
  });

  /// What the group spent: spends less money received (a refund split in
  /// the group). Settle-up transfers are not spending.
  final int totalMinor;

  /// What each person paid for the group (money they received counts
  /// against it). Sums to [totalMinor].
  final Map<String, int> paidMinor;

  /// Each person's part of what was spent. Sums to [totalMinor].
  final Map<String, int> shareMinor;

  /// What each person is owed (positive) or owes (negative) now: open parts
  /// only (what was paid back of a part is honoured), less what was settled
  /// up. Sums to zero; people at zero are left out.
  final Map<String, int> net;

  /// The fewest transfers that settle [net] ([settle]: largest debtor pays
  /// largest creditor; at most n − 1; exact paise; deterministic).
  final List<Transfer> transfers;
}

/// [group] in figures, the owner as [me]. Transfers between accounts are
/// ignored. Exact in paise; independent of input order.
GroupSummary groupSummary(GroupPayments group, {String me = 'me'}) {
  final paid = <String, int>{};
  final share = <String, int>{};
  var total = 0;
  void add(Map<String, int> m, String id, int v) => m[id] = (m[id] ?? 0) + v;
  for (final p in group.payments) {
    if (p.flow == MoneyFlow.transfer) continue;
    final sign = p.flow == MoneyFlow.spend ? 1 : -1;
    total += sign * p.amountMinor;
    add(paid, p.paidBy ?? me, sign * p.amountMinor);
    add(share, me, sign * p.ownShareMinor);
    for (final s in p.shares) {
      add(share, s.personId, sign * s.amountMinor);
    }
  }
  final net = netBalances(group.payments, me: me);
  for (final t in group.settled) {
    if (t.amountMinor <= 0) throw ArgumentError.value(t.amountMinor, 'settled', 'must be above 0');
    if (t.from == t.to) continue;
    add(net, t.from, t.amountMinor);
    add(net, t.to, -t.amountMinor);
  }
  net.removeWhere((_, v) => v == 0);
  return GroupSummary(totalMinor: total, paidMinor: paid, shareMinor: share, net: net, transfers: settle(net));
}

/// The owner's balance with each person (positive: they owe the owner;
/// negative: the owner owes them) when some payments belong to groups:
/// [loose] (in no group) count person by person ([balancesOf]); each of
/// [groups] counts through its settle-up plan ([groupSummary]'s
/// transfers), so what the Splits tab says someone owes is what the group
/// says they pay the owner, even when the plan routes a debt through
/// someone else. Everyone in a group's payments is listed, at 0 when the
/// plan has no line with them. [me] is the owner's id.
Map<String, int> balancesWithGroups(Iterable<Payment> loose, Iterable<GroupPayments> groups, {String me = 'me'}) {
  final out = balancesOf(loose);
  for (final g in groups) {
    for (final p in g.payments) {
      if (p.paidBy case final payer? when payer != me) out.putIfAbsent(payer, () => 0);
      for (final s in p.shares) {
        if (s.personId != me) out.putIfAbsent(s.personId, () => 0);
      }
    }
    for (final t in groupSummary(g, me: me).transfers) {
      if (t.from == me) out[t.to] = (out[t.to] ?? 0) - t.amountMinor;
      if (t.to == me) out[t.from] = (out[t.from] ?? 0) + t.amountMinor;
    }
  }
  return out;
}
