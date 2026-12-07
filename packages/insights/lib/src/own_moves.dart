/// Moves between the owner's own accounts (F4h): a debit on one account
/// and a credit of the same amount on another, a few days apart at most,
/// are one move, counted as neither spend nor income (both legs
/// `MoneyFlow.transfer`). Bank to bank, a card bill's bank and card legs,
/// a wallet top-up.
///
/// Code decides (ADR-003): the legs come from messages, statements or hand
/// entries; the rules are below ([pairOwnMoves]). A pair is made by
/// itself only when it is *clear*; an ambiguous one is a question for the
/// owner, and the owner's answer (or undo of a clear pair) is a
/// [MoveDecision] that always wins.
library;

/// One payment as a possible leg of a move.
final class MoveLeg {
  MoveLeg({
    required this.id,
    required this.at,
    required this.amountMinor,
    required this.out,
    required this.account,
    this.accountMask,
    this.reference,
    this.text,
    this.paysCard,
    this.transferLike = false,
    this.hasPayee = false,
    this.vpa,
  });

  final String id;
  final DateTime at;
  final int amountMinor;

  /// Money out of [account] (a debit); else money into it.
  final bool out;

  /// The owner's account it is on (an account the ledger knows).
  final String account;

  /// [account]'s last digits, as a narration or message names it.
  final String? accountMask;

  /// Its reference (UPI RRN, IMPS or NEFT reference), when one was read.
  final String? reference;

  /// The words that say where the money went or came from (the payee, a
  /// statement's narration): only searched for the other account's mask.
  final String? text;

  /// The card whose bill it pays (T11), when one is named.
  final String? paysCard;

  /// Worded as money moved between accounts (IMPS, NEFT, RTGS, self, a
  /// wallet top-up) or a card bill (F4h review I3).
  final bool transferLike;

  /// It names someone it was paid to or came from (a payee, a merchant).
  final bool hasPayee;

  /// The UPI id it was paid to or came from, when that is not the owner's
  /// known one (lower case). A leg with one pairs only with a leg of the
  /// same UPI id (F4h re-review): money paid to `me@okotherbank` out of one
  /// account and received from it on another is the owner moving money by
  /// UPI between their own banks; anything else with a UPI id is another
  /// person's money.
  final String? vpa;
}

/// The owner's word on a debit and a credit: one move ([paired]), or not.
final class MoveDecision {
  const MoveDecision({required this.debitId, required this.creditId, required this.paired});
  final String debitId;
  final String creditId;
  final bool paired;
}

/// A move: its debit and credit legs, and whether the owner said so
/// ([confirmed]) or the rules found it clear.
final class OwnMove {
  const OwnMove({required this.debitId, required this.creditId, required this.confirmed});
  final String debitId;
  final String creditId;
  final bool confirmed;

  @override
  bool operator ==(Object other) =>
      other is OwnMove && other.debitId == debitId && other.creditId == creditId && other.confirmed == confirmed;

  @override
  int get hashCode => Object.hash(debitId, creditId, confirmed);

  @override
  String toString() => 'OwnMove($debitId → $creditId${confirmed ? ', confirmed' : ''})';
}

/// A debit that may be a move, to ask about: the credits it may have gone
/// to (oldest first).
final class MoveQuestion {
  const MoveQuestion({required this.debitId, required this.creditIds});
  final String debitId;
  final List<String> creditIds;

  @override
  bool operator ==(Object other) =>
      other is MoveQuestion && other.debitId == debitId && _sameList(other.creditIds, creditIds);

  @override
  int get hashCode => Object.hash(debitId, Object.hashAll(creditIds));

  @override
  String toString() => 'MoveQuestion($debitId → $creditIds)';
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The moves found, and the questions to ask.
final class OwnMoves {
  const OwnMoves({required this.moves, required this.questions});
  final List<OwnMove> moves;
  final List<MoveQuestion> questions;

  /// The ids of every leg of [moves] (both are transfers).
  Set<String> get legs => {for (final m in moves) ...[m.debitId, m.creditId]};
}

/// How far apart two legs may be: a transfer that takes a few days (NEFT on
/// a holiday, a statement's value date).
const ownMoveWindow = Duration(days: 3);

/// Whether [text] names the account ending [mask]: the digits after a run
/// of masking characters (`XX2222`, `**2222`, `xxxx2222`) or after "A/c",
/// "acct", "account" or "card" (with "no", "ending" or a colon between),
/// never inside a longer number.
bool namesAccount(String? text, String? mask) {
  if (text == null || mask == null || mask.length < 3 || !RegExp(r'^\d+$').hasMatch(mask)) return false;
  return RegExp(
    '(?:[xX*•]{2,}|\\b(?:a/?c|acct|account|card)\\b\\.?(?:\\s*(?:no\\.?|number|ending(?:\\s+in)?|:|-))?\\s*[xX*•]*)$mask(?!\\d)',
    caseSensitive: false,
  ).hasMatch(text);
}

/// The moves among [legs] and the questions about them, with [decisions]
/// (the owner's) first. The rules, in order:
///
/// 1. A pair the owner confirmed is a move; a pair the owner said is not
///    is never one (nor asked again).
/// 2. Candidates: a debit and a credit, both legs not taken by rule 1, on
///    two different accounts, the same amount, at most [window] apart, at
///    least one of them worded as a transfer ([MoveLeg.transferLike]) or
///    neither naming a payee ([MoveLeg.hasPayee]). The caller leaves out
///    legs that are not the owner's money moving at all: payments to or
///    from people, other people's UPI ids, purchases and refunds.
/// 3. A debit with exactly one candidate credit that has exactly one
///    candidate debit (them) is *unique*. A unique pair is a move when it
///    is *clear*: the same reference, or one leg worded as a transfer names
///    the other's account, or the debit pays the bill of the card the
///    credit is on.
/// 4. Every other debit with candidates is a question (its candidates).
///
/// The result does not depend on the order of [legs] (ties break by id).
OwnMoves pairOwnMoves(
  Iterable<MoveLeg> legs, {
  Iterable<MoveDecision> decisions = const [],
  Duration window = ownMoveWindow,
}) {
  final byId = {for (final l in legs) l.id: l};
  final moves = <OwnMove>[];
  final taken = <String>{};
  final apart = <(String, String)>{};
  for (final d in [...decisions]..sort((a, b) => '${a.debitId}|${a.creditId}'.compareTo('${b.debitId}|${b.creditId}'))) {
    if (!d.paired) {
      apart.add((d.debitId, d.creditId));
      continue;
    }
    final debit = byId[d.debitId];
    final credit = byId[d.creditId];
    // Only what a question could offer: a debit and a credit of the same
    // amount on two accounts.
    if (debit == null || credit == null || !debit.out || credit.out) continue;
    if (debit.amountMinor != credit.amountMinor || debit.account == credit.account) continue;
    if (taken.contains(debit.id) || taken.contains(credit.id)) continue;
    taken.addAll([debit.id, credit.id]);
    moves.add(OwnMove(debitId: debit.id, creditId: credit.id, confirmed: true));
  }
  int byTimeThenId(MoveLeg a, MoveLeg b) => a.at != b.at ? a.at.compareTo(b.at) : a.id.compareTo(b.id);
  final debits = [for (final l in byId.values) if (l.out && !taken.contains(l.id)) l]..sort(byTimeThenId);
  final credits = [for (final l in byId.values) if (!l.out && !taken.contains(l.id)) l]..sort(byTimeThenId);
  final creditsOf = <String, List<MoveLeg>>{};
  final debitsOf = <String, List<MoveLeg>>{};
  for (final d in debits) {
    for (final c in credits) {
      if (c.account == d.account || c.amountMinor != d.amountMinor) continue;
      if (c.at.difference(d.at).abs() > window) continue;
      if (apart.contains((d.id, c.id))) continue;
      if (d.vpa != null || c.vpa != null) {
        // A UPI self-transfer: the same UPI id on both legs (asked; paired
        // by itself only when clear, e.g. the same reference).
        if (d.vpa != c.vpa) continue;
      } else if (!d.transferLike && !c.transferLike && (d.hasPayee || c.hasPayee)) {
        // Only legs that look like a move (F4h review I3): one worded as a
        // transfer, or neither naming anyone else.
        continue;
      }
      (creditsOf[d.id] ??= []).add(c);
      (debitsOf[c.id] ??= []).add(d);
    }
  }
  final questions = <MoveQuestion>[];
  for (final d in debits) {
    final cs = creditsOf[d.id];
    if (cs == null) continue;
    if (cs.length == 1 && debitsOf[cs.single.id]!.length == 1 && _clear(d, cs.single)) {
      moves.add(OwnMove(debitId: d.id, creditId: cs.single.id, confirmed: false));
      continue;
    }
    questions.add(MoveQuestion(debitId: d.id, creditIds: [for (final c in cs) c.id]));
  }
  moves.sort((a, b) => '${a.debitId}|${a.creditId}'.compareTo('${b.debitId}|${b.creditId}'));
  return OwnMoves(moves: List.unmodifiable(moves), questions: List.unmodifiable(questions));
}

/// Rule 3's "clear": the legs say they are one move. A text names the
/// other account only when it is worded as a transfer (F4h review M1: a
/// card number in a POS narration names the card paid with, not where the
/// money went).
bool _clear(MoveLeg debit, MoveLeg credit) {
  final ref = debit.reference;
  if (ref != null && ref.isNotEmpty && ref == credit.reference) return true;
  if ((debit.transferLike && namesAccount(debit.text, credit.accountMask)) ||
      (credit.transferLike && namesAccount(credit.text, debit.accountMask))) {
    return true;
  }
  return debit.paysCard != null && debit.paysCard == credit.accountMask;
}
