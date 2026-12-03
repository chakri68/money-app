/// Paybacks (T13): which money a friend sent you settles which of their
/// split parts. Pure: the caller says who each credit came from (by UPI id)
/// and applies what this proposes.
library;

import 'balances.dart';
import 'payment.dart';

/// What a credit from a person (who owes you) does to their splits.
sealed class Payback {
  const Payback({required this.creditId, required this.personId, required this.amountMinor, required this.at});

  /// The credit ([Payment.id]).
  final String creditId;

  /// Who sent it ([Share.personId]).
  final String personId;
  final int amountMinor;

  /// When it came.
  final DateTime at;
}

/// The credit pays exactly what [personId] owes on [paymentIds]: settle
/// their parts of those payments (and only those).
final class ExactPayback extends Payback {
  const ExactPayback({
    required super.creditId,
    required super.personId,
    required super.amountMinor,
    required super.at,
    required this.parts,
    this.whole = false,
    this.sameAmount = 1,
  });

  /// What it pays of each payment's part of [personId] (what was open of
  /// it), oldest first: one part, or (when [whole]) every open part between
  /// you and them.
  final Map<String, int> parts;

  /// The payments whose part it settles, oldest first.
  List<String> get paymentIds => [...parts.keys];

  /// It is their whole balance with you (no single part matched).
  final bool whole;

  /// How many open parts of theirs had exactly this amount: more than one
  /// and the oldest was settled ([ambiguous]; the nudge says which).
  final int sameAmount;

  bool get ambiguous => sameAmount > 1;

  @override
  String toString() => 'ExactPayback($creditId → $paymentIds${whole ? ', whole' : ''})';
}

/// The credit pays exactly what [personId] pays you in a group's settle-up
/// plan ([groupId], a [GroupLine]): it settles that line (their open parts
/// of your payments in the group first, the rest a settle-up; the caller's).
final class GroupPayback extends Payback {
  const GroupPayback({
    required super.creditId,
    required super.personId,
    required super.amountMinor,
    required super.at,
    required this.groupId,
  });
  final String groupId;

  @override
  String toString() => 'GroupPayback($creditId → group $groupId)';
}

/// What [personId] pays you in group [groupId]'s settle-up plan
/// ([amountMinor] > 0): a payment from them can settle it. Parts of
/// payments in a group are netted by its plan, so they are never matched
/// one by one: the line is.
final class GroupLine {
  const GroupLine({required this.groupId, required this.personId, required this.amountMinor, this.latestAt});
  final String groupId;
  final String personId;
  final int amountMinor;

  /// When the latest entry in the group with [personId] in it was made (a
  /// part of theirs, an expense they paid or share, a settle-up to or from
  /// them): money that came in before it never settles the line by itself
  /// (old money never settles a newer debt). Null: unknown, never.
  final DateTime? latestAt;
}

/// The credit is from someone who owes you, but matches neither what is open
/// of one part nor their whole balance (a part payment, an overpayment, or
/// money for something else): only a suggestion, never settled by itself
/// (the user may apply it with [applyPayment]).
final class InexactPayback extends Payback {
  const InexactPayback({
    required super.creditId,
    required super.personId,
    required super.amountMinor,
    required super.at,
    required this.owedMinor,
    this.groupIds = const [],
  });

  /// What they owed you before it (insights' balance with their group
  /// lines, positive).
  final int owedMinor;

  /// The groups where they pay you something (a [GroupLine] not settled by
  /// an earlier credit), which the user may settle with it.
  final List<String> groupIds;

  @override
  String toString() => 'InexactPayback($creditId, owed $owedMinor)';
}

/// What each credit in [payments] from a known person settles (spec §5:
/// auto-apply only on an exact amount).
///
/// A credit is considered when it is money received ([MoneyFlow.income],
/// never a transfer), not itself split, [senders] names who sent it (the
/// caller matched its UPI id to a person), it is not in [skip] (already
/// decided) and it is not before [since]. Credits are taken oldest first,
/// and each settles at most once; a part settled by an earlier credit (or
/// already settled) is never taken again. For a credit from person P:
///
/// * an open part P owes on a payment you made (a spend, made before the
///   credit) with exactly the credit's amount still open ([Share.openMinor]:
///   a part paid in part counts what is left) → [ExactPayback] of that
///   part; several with that amount → the oldest
///   ([ExactPayback.sameAmount]);
/// * else exactly one of P's [groupLines] (what they pay you in a group's
///   plan) with exactly the credit's amount, every entry of theirs in it
///   from before the credit ([GroupLine.latestAt]), not settled by an
///   earlier credit → [GroupPayback] (several: a suggestion);
/// * else, when P owes you (balance > 0) exactly the credit's amount and
///   every open part between you (both ways) is from before the credit, with
///   nothing else between you (no payment P paid for) → [ExactPayback.whole]
///   of all those parts;
/// * else, when P owes you anything (their balance and group lines) →
///   [InexactPayback] (a suggestion, naming their groups);
/// * else nothing (P owes you nothing: just money received).
///
/// [payments] must not hold payments in a group (their parts are the
/// group's, netted by its plan: [groupLines] stand for them). Ids must be
/// unique in [payments]. Exact in paise; independent of input order.
List<Payback> matchPaybacks(
  Iterable<Payment> payments, {
  required Map<String, String> senders,
  Set<String> skip = const {},
  DateTime? since,
  Iterable<GroupLine> groupLines = const [],
}) {
  final all = [...payments]..sort(byTime);
  final lines = <String, List<GroupLine>>{};
  for (final l in groupLines) {
    if (l.amountMinor > 0) (lines[l.personId] ??= []).add(l);
  }
  final linesTaken = <(String, String)>{};
  final balance = balancesOf(all);
  // Open parts between you and each person, in payments you made or
  // received (oldest first).
  final open = <String, List<(Payment, Share)>>{};
  // People with an open part in a payment they paid or received for you:
  // never settled whole here (shares are all this can settle).
  final paidByThem = <String>{};
  for (final p in all) {
    if (p.flow == MoneyFlow.transfer) continue;
    if (p.paidBy case final payer?) {
      if (!p.ownSettled && p.ownShareMinor > 0) paidByThem.add(payer);
      continue;
    }
    for (final s in p.shares) {
      if (s.openMinor > 0) (open[s.personId] ??= []).add((p, s));
    }
  }
  final taken = <(String, String)>{};
  final out = <Payback>[];
  for (final c in all) {
    if (c.flow != MoneyFlow.income || c.shares.isNotEmpty || c.paidBy != null) continue;
    final person = senders[c.id];
    if (person == null || skip.contains(c.id)) continue;
    if (since != null && c.at.isBefore(since)) continue;
    final left = [
      for (final (p, s) in open[person] ?? const <(Payment, Share)>[])
        if (!taken.contains((p.id, person))) (p, s),
    ];
    final openLines = [
      for (final l in lines[person] ?? const <GroupLine>[])
        if (!linesTaken.contains((l.groupId, person))) l,
    ];
    final sameLine = [
      for (final l in openLines)
        if (l.amountMinor == c.amountMinor && l.latestAt != null && l.latestAt!.isBefore(c.at)) l,
    ];
    final owed = (balance[person] ?? 0) + openLines.fold<int>(0, (a, l) => a + l.amountMinor);
    final same = [
      for (final (p, s) in left)
        if (p.flow == MoneyFlow.spend && p.at.isBefore(c.at) && s.openMinor == c.amountMinor) p,
    ];
    Payback? match;
    if (same.isNotEmpty) {
      match = ExactPayback(
        creditId: c.id,
        personId: person,
        amountMinor: c.amountMinor,
        at: c.at,
        parts: {same.first.id: c.amountMinor},
        sameAmount: same.length,
      );
    } else if (sameLine.length == 1) {
      match = GroupPayback(
        creditId: c.id,
        personId: person,
        amountMinor: c.amountMinor,
        at: c.at,
        groupId: sameLine.single.groupId,
      );
    } else if ((balance[person] ?? 0) > 0 &&
        balance[person] == c.amountMinor &&
        left.isNotEmpty &&
        !paidByThem.contains(person) &&
        left.every((x) => x.$1.at.isBefore(c.at))) {
      match = ExactPayback(
        creditId: c.id,
        personId: person,
        amountMinor: c.amountMinor,
        at: c.at,
        parts: {for (final (p, s) in left) p.id: s.openMinor},
        whole: true,
      );
    } else if (owed > 0) {
      match = InexactPayback(
        creditId: c.id,
        personId: person,
        amountMinor: c.amountMinor,
        at: c.at,
        owedMinor: owed,
        groupIds: [for (final l in openLines) l.groupId],
      );
    }
    if (match == null) continue;
    out.add(match);
    if (match is GroupPayback) linesTaken.add((match.groupId, person));
    if (match is ExactPayback) {
      for (final id in match.paymentIds) {
        final (p, s) = left.firstWhere((x) => x.$1.id == id);
        taken.add((id, person));
        balance[person] = (balance[person] ?? 0) - (p.flow == MoneyFlow.spend ? s.openMinor : -s.openMinor);
      }
    }
  }
  return out;
}

/// [amountMinor] a person paid, applied to their open [parts] (a payment id
/// and what is open of their part of it) in the order given (the caller
/// gives oldest first): each takes what is open of it until the money runs
/// out. [PaymentApplied.applied] is what each part took (only parts that
/// took something, in order); [PaymentApplied.leftMinor] is what was more
/// than they owed on them (never applied: no part goes below 0). Exact in
/// paise.
PaymentApplied applyPayment(Iterable<(String, int)> parts, int amountMinor) {
  if (amountMinor < 0) throw ArgumentError.value(amountMinor, 'amountMinor', 'must be >= 0');
  final applied = <String, int>{};
  var left = amountMinor;
  for (final (id, open) in parts) {
    if (left == 0) break;
    if (open <= 0) continue;
    final take = open < left ? open : left;
    applied[id] = (applied[id] ?? 0) + take;
    left -= take;
  }
  return PaymentApplied(applied, left);
}

/// What [applyPayment] did.
final class PaymentApplied {
  const PaymentApplied(this.applied, this.leftMinor);

  /// By payment id, in the order applied.
  final Map<String, int> applied;

  /// More than was owed on the parts given.
  final int leftMinor;

  int get appliedMinor => applied.values.fold(0, (a, b) => a + b);
}
