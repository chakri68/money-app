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
    required this.paymentIds,
    this.whole = false,
    this.sameAmount = 1,
  });

  /// The payments whose part of [personId] it settles, oldest first: one
  /// part, or (when [whole]) every open part between you and them.
  final List<String> paymentIds;

  /// It is their whole balance with you (no single part matched).
  final bool whole;

  /// How many open parts of theirs had exactly this amount: more than one
  /// and the oldest was settled ([ambiguous]; the nudge says which).
  final int sameAmount;

  bool get ambiguous => sameAmount > 1;

  @override
  String toString() => 'ExactPayback($creditId → $paymentIds${whole ? ', whole' : ''})';
}

/// The credit is from someone who owes you, but matches neither one open
/// part nor their whole balance (a part payment, an overpayment, or money
/// for something else): only a suggestion, never settled by itself.
final class InexactPayback extends Payback {
  const InexactPayback({
    required super.creditId,
    required super.personId,
    required super.amountMinor,
    required super.at,
    required this.owedMinor,
  });

  /// What they owed you before it (insights' balance, positive).
  final int owedMinor;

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
///   credit) with exactly the credit's amount → [ExactPayback] of that part;
///   several with that amount → the oldest ([ExactPayback.sameAmount]);
/// * else, when P owes you (balance > 0) exactly the credit's amount and
///   every open part between you (both ways) is from before the credit, with
///   nothing else between you (no payment P paid for) → [ExactPayback.whole]
///   of all those parts;
/// * else, when P owes you anything → [InexactPayback] (a suggestion);
/// * else nothing (P owes you nothing: just money received).
///
/// Ids must be unique in [payments]. Exact in paise; independent of input
/// order.
List<Payback> matchPaybacks(
  Iterable<Payment> payments, {
  required Map<String, String> senders,
  Set<String> skip = const {},
  DateTime? since,
}) {
  final all = [...payments]..sort(byTime);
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
      if (!s.settled && s.amountMinor > 0) (open[s.personId] ??= []).add((p, s));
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
    final owed = balance[person] ?? 0;
    final same = [
      for (final (p, s) in left)
        if (p.flow == MoneyFlow.spend && p.at.isBefore(c.at) && s.amountMinor == c.amountMinor) p,
    ];
    Payback? match;
    if (same.isNotEmpty) {
      match = ExactPayback(
        creditId: c.id,
        personId: person,
        amountMinor: c.amountMinor,
        at: c.at,
        paymentIds: [same.first.id],
        sameAmount: same.length,
      );
    } else if (owed > 0 &&
        owed == c.amountMinor &&
        left.isNotEmpty &&
        !paidByThem.contains(person) &&
        left.every((x) => x.$1.at.isBefore(c.at))) {
      match = ExactPayback(
        creditId: c.id,
        personId: person,
        amountMinor: c.amountMinor,
        at: c.at,
        paymentIds: [for (final (p, _) in left) p.id],
        whole: true,
      );
    } else if (owed > 0) {
      match = InexactPayback(creditId: c.id, personId: person, amountMinor: c.amountMinor, at: c.at, owedMinor: owed);
    }
    if (match == null) continue;
    out.add(match);
    if (match is ExactPayback) {
      for (final id in match.paymentIds) {
        final (p, s) = left.firstWhere((x) => x.$1.id == id);
        taken.add((id, person));
        balance[person] = (balance[person] ?? 0) - (p.flow == MoneyFlow.spend ? s.amountMinor : -s.amountMinor);
      }
    }
  }
  return out;
}
