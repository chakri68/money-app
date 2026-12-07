/// The matcher: what one message's current reading does to the ledger.
/// Pure: reads a [LedgerView], returns a [Decision]; applying it is the
/// store's job (see [MemoryLedger] for the reference behaviour).
library;

import 'dart:convert';

import 'package:money_ingestion/money_ingestion.dart';

import 'ledger.dart';
import 'manual.dart';
import 'statement.dart';

/// Messages of two different source kinds (sms, email, notification) about
/// the same payment arrive within this of each other.
const smsEmailWindow = Duration(minutes: 30);

/// Any message paired with a statement line (statement dates are days).
const statementWindow = Duration(days: 3);

sealed class Decision {
  const Decision();
}

/// Nothing to do: not money that moved, or already linked with this reading.
final class Skip extends Decision {
  const Skip();
  @override
  bool operator ==(Object other) => other is Skip;
  @override
  int get hashCode => 0;
  @override
  String toString() => 'Skip()';
}

/// A new transaction evidenced by this message.
final class NewTxn extends Decision {
  const NewTxn();
  @override
  bool operator ==(Object other) => other is NewTxn;
  @override
  int get hashCode => 1;
  @override
  String toString() => 'NewTxn()';
}

/// Link this message to an existing transaction.
final class Attach extends Decision {
  final String txnId;
  const Attach(this.txnId);
  @override
  bool operator ==(Object other) => other is Attach && other.txnId == txnId;
  @override
  int get hashCode => Object.hash('attach', txnId);
  @override
  String toString() => 'Attach($txnId)';
}

/// The message stays linked; its new reading refreshes the transaction.
final class KeepAndRefresh extends Decision {
  final String txnId;
  const KeepAndRefresh(this.txnId);
  @override
  bool operator ==(Object other) => other is KeepAndRefresh && other.txnId == txnId;
  @override
  int get hashCode => Object.hash('keep', txnId);
  @override
  String toString() => 'KeepAndRefresh($txnId)';
}

/// Remove the message's evidence from [txnId] (void it if none is left),
/// then apply [next], decided as if the message were not linked.
final class Detach extends Decision {
  final String txnId;
  final Decision next;
  const Detach(this.txnId, this.next);
  @override
  bool operator ==(Object other) => other is Detach && other.txnId == txnId && other.next == next;
  @override
  int get hashCode => Object.hash('detach', txnId, next);
  @override
  String toString() => 'Detach($txnId, $next)';
}

/// Money that will move: an upcoming item, never posted.
final class Upcoming extends Decision {
  const Upcoming();
  @override
  bool operator ==(Object other) => other is Upcoming;
  @override
  int get hashCode => 2;
  @override
  String toString() => 'Upcoming()';
}

/// Cannot tell which transaction this is; ask. Changes nothing in the ledger.
final class Review extends Decision {
  /// Sorted.
  final List<String> candidateTxnIds;
  final String reason;
  const Review(this.candidateTxnIds, this.reason);
  @override
  bool operator ==(Object other) =>
      other is Review &&
      other.reason == reason &&
      other.candidateTxnIds.length == candidateTxnIds.length &&
      Iterable<int>.generate(candidateTxnIds.length).every((i) => other.candidateTxnIds[i] == candidateTxnIds[i]);
  @override
  int get hashCode => Object.hash(reason, Object.hashAll(candidateTxnIds));
  @override
  String toString() => 'Review($candidateTxnIds, $reason)';
}

/// What the person who owns the ledger said a message is, when it was in
/// review. Stored by the ledger and consulted by [decide] before anything
/// else: no reading (a re-read by the model or a rule, reconcile-all) ever
/// overrides it. Amounts still come only from the message's reading.
sealed class UserDecision {
  const UserDecision();

  /// Stored name (`payment`, `sameAs`, `notPayment`).
  String get name;

  /// The decision stored as [name] (and [txnId] for `sameAs`); null for a
  /// name this build does not know.
  static UserDecision? of(String name, String? txnId) => switch (name) {
    'payment' => const ItsPayment(),
    'sameAs' when txnId != null => SameAs(txnId),
    'notPayment' => const NotPayment(),
    _ => null,
  };
}

/// "It's a payment": its own transaction, never merged into another by
/// reference or window (a merge the app already made is undone: "Not the
/// same payment"). Posts only while the reading has an amount and a
/// direction; otherwise the message goes back to review
/// ([reviewNoCheckedAmount]).
final class ItsPayment extends UserDecision {
  const ItsPayment();
  @override
  String get name => 'payment';
  @override
  bool operator ==(Object other) => other is ItsPayment;
  @override
  int get hashCode => 11;
  @override
  String toString() => 'ItsPayment()';
}

/// "Same as …": the message is evidence of transaction [txnId], whatever the
/// window or source rules say. Attaches only while [txnId] has other live
/// evidence with the reading's amount and direction; otherwise the message
/// goes back to review ([reviewChosenPaymentDiffers]).
final class SameAs extends UserDecision {
  final String txnId;
  const SameAs(this.txnId);
  @override
  String get name => 'sameAs';
  @override
  bool operator ==(Object other) => other is SameAs && other.txnId == txnId;
  @override
  int get hashCode => Object.hash('sameAs', txnId);
  @override
  String toString() => 'SameAs($txnId)';
}

/// "Not a payment": never posted, no review, no upcoming item.
final class NotPayment extends UserDecision {
  const NotPayment();
  @override
  String get name => 'notPayment';
  @override
  bool operator ==(Object other) => other is NotPayment;
  @override
  int get hashCode => 12;
  @override
  String toString() => 'NotPayment()';
}

const reviewSameReferenceConflict = 'same reference, different amount or direction';
const reviewSeveralByReference = 'several transactions have this reference';
const reviewSeveralCandidates = 'several transactions match';

/// The user settled the message (It's a payment, Same as), but its reading
/// has no amount and direction checked against the text
/// ([Observation.amountChecked]): nothing is posted until one has.
const reviewNoCheckedAmount = 'you settled it, but the reading has no checked amount';

/// The user said "Same as" a transaction that no longer has other messages
/// with the reading's amount and direction.
const reviewChosenPaymentDiffers = 'the payment you chose no longer matches';

/// A payment entered by hand that a recorded payment (from a message) may
/// already be: never merged without the user ("Same as" or "It's a payment").
const reviewLooksRecorded = 'a payment like this is already recorded';

/// A message whose only candidate is a payment entered by hand that names
/// no account (or the message names none): attached only when both name the
/// same account, else the user says ("Same as", or "It's a payment": not
/// the same).
const reviewMaybeEnteredByHand = 'it may be a payment you entered by hand';

/// Confirmed rules, validated model readings and a checked statement import's
/// rows (D3: balance continuity or the printed totals checked every amount);
/// not the generic parser, not a match-only import's rows.
bool isTrustedReader(String parser) =>
    parser.startsWith('rule:') || parser.startsWith('ai:') || parser.startsWith(checkedStatementReaderPrefix);

/// Reference compared case-insensitively, trimmed; blank is none.
String? normalizeReference(String? reference) {
  final r = reference?.trim().toLowerCase();
  return r == null || r.isEmpty ? null : r;
}

/// Source kind of a message: the reading's, else the id's prefix (`sms:12`,
/// `stmt:<key>` for a statement row).
MessageSource sourceOf(String messageId, Observation o) {
  if (o.source != null) return o.source!;
  if (messageId.startsWith(statementMessagePrefix)) return MessageSource.statement;
  final prefix = messageId.split(':').first;
  for (final s in MessageSource.values) {
    if (s.name == prefix) return s;
  }
  return MessageSource.sms;
}

/// Time window within which messages of kinds [a] and [b] may describe the
/// same payment; null when they never window-match (same kind).
Duration? windowFor(MessageSource a, MessageSource b) {
  if (a == b) return null;
  if (a == MessageSource.statement || b == MessageSource.statement) return statementWindow;
  if (a == MessageSource.manual || b == MessageSource.manual) return manualWindow;
  return smsEmailWindow;
}

/// Transaction [id] as its live evidence describes it. Fields come from the
/// most trusted evidence (messages before statement rows, D5; then
/// [isTrustedReader] first, then earliest, then message id); optional fields
/// it lacks fall back to the next in that order. So a statement row never
/// changes a message's time, payee or reference (amount and direction are
/// equal anyway: a row attaches only with both), it only fills what the
/// messages left empty; a checked row still makes the payment `verified`.
/// No live evidence: [previous] voided (null if there was none).
LedgerTxn? deriveTxn(String id, Iterable<Evidence> live, {LedgerTxn? previous}) {
  final ordered = live.where((e) => e.isLive).toList()..sort(_byTrust);
  if (ordered.isEmpty) return previous?.voided();
  final best = ordered.first.observation;
  T? firstOf<T>(T? Function(Observation) f) {
    for (final e in ordered) {
      final v = f(e.observation);
      if (v != null) return v;
    }
    return null;
  }

  return LedgerTxn(
    id: id,
    amountMinor: best.amountMinor!,
    currency: best.currency,
    direction: best.direction!,
    occurredAt:
        best.occurredAt ??
        firstOf((o) => o.occurredAt) ??
        previous?.occurredAt ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    accountId: firstOf((o) => accountOf(o)?.id),
    counterparty: firstOf((o) => o.counterparty),
    reference: firstOf((o) => o.reference),
    verified: ordered.any(_trusted),
  );
}

/// A confirmed rule's or validated model reading: a trusted reader and a
/// `parsed` reading (a user decision can link a `needsReview` one).
bool _trusted(Evidence e) => isTrustedReader(e.reader) && e.observation.status == ObservationStatus.parsed;

int _byTrust(Evidence a, Evidence b) {
  final sa = a.source == MessageSource.statement ? 1 : 0;
  final sb = b.source == MessageSource.statement ? 1 : 0;
  if (sa != sb) return sa - sb;
  final ta = _trusted(a) ? 0 : 1;
  final tb = _trusted(b) ? 0 : 1;
  if (ta != tb) return ta - tb;
  final da = a.observation.occurredAt;
  final db = b.observation.occurredAt;
  if (da != db) {
    if (da == null) return 1;
    if (db == null) return -1;
    final c = da.compareTo(db);
    if (c != 0) return c;
  }
  return a.messageId.compareTo(b.messageId);
}

/// What [o], the current reading of [messageId] by [reader], does to the
/// ledger seen through [view].
///
/// 0. A link a user decision made ([EvidenceBy.user]) lives only while that
///    decision stands: when [decisionChanged] (the user just changed or
///    removed their decision) or there is no decision (undo), it is detached
///    and the message decided without it. Then a [UserDecision] for the
///    message comes before everything else (see [_decideByUser]).
///    A payment entered by hand that the user deleted, or a statement row
///    whose import was undone (a reading that moves no money, source
///    [MessageSource.manual] or [MessageSource.statement], D6f) comes first
///    of all: unlinked, [Skip], whatever was decided about it.
/// 1. Linked already: an entry by hand that is its transaction's only live
///    evidence stays linked whatever the user changed (editing the entry
///    edits the payment: [KeepAndRefresh], same id). A match-only statement
///    row that is its transaction's only live evidence (the message it
///    matched went) is unlinked and decided again (D3: never a payment by
///    itself). Otherwise: still a parsed transaction with the txn's amount
///    and direction, and its reference names no other compatible posted txn
///    → [Skip] if the reading is unchanged, else [KeepAndRefresh].
///    Otherwise [Detach] with the decision for the message unlinked (so a
///    reference found on re-read merges it into the payment that has it).
/// 2. Unlinked: parsed upcoming → [Upcoming] (a held `needsReview` upcoming
///    may be a real payment: [Skip]); anything but a parsed transaction
///    with amount and direction → [Skip].
/// 3. Reference: posted txns with live evidence carrying the same reference
///    and a compatible institution. One with the same amount and direction
///    and no conflicting one → [Attach]; otherwise [Review]. When the
///    message or that evidence is a statement row, the evidence counts only
///    in the same direction (D6b: a reversal shares its debit's reference)
///    and within [statementReferenceWindow] (D6a: a mandate id repeats
///    monthly).
/// 4. Window: posted txns with the same amount and direction, a compatible
///    account (or one the owner linked to it), no live evidence from the
///    message's source kind, and some evidence within the source-pair
///    window. One → [Attach], several → [Review], none → [NewTxn]. No time
///    → [NewTxn]. A cash payment entered by hand never window-matches (no
///    message is about cash). A payment entered by hand with candidates
///    goes to [Review] ([reviewLooksRecorded]), even with one: the user said
///    it happened, so only they merge it. A message whose single candidate
///    a hand entry backs attaches only when both name the same account
///    (masks present and equal); otherwise [Review]
///    ([reviewMaybeEnteredByHand]).
///    Statement rows (F4c, review fix wave): a pair with a row is within
///    [statementWindowDays] calendar days (M1). For a message that is not a
///    row, rows count only on a payment no message backs, so rows never
///    widen matching between messages (I1). For a row, a payment that has a
///    row already is a candidate only when all its rows are of other
///    imports (another reader) and the same movement: same account, day,
///    amount and direction (I2; keys can differ between imports). When rows
///    are paired (the message is a row, or the candidate has rows only):
///    only candidates on the nearest day count (D6c); several there that
///    are interchangeable (one account or linked ones, no hand entry) →
///    [Attach] to the earliest, so the next identical row takes the next
///    (D6d). A payment of the same amount and direction on another account
///    that may be at the same bank (types not known to differ), as near as
///    any candidate or with none → [Review] ([reviewOtherAccount], or
///    [reviewLooksRecorded] for a hand entry), whichever came first (D6e,
///    C1, C2). The owner's account links count only in row pairs (I5). A
///    match-only row's [NewTxn] is [Review] ([reviewNotOnAnyMessage]); a
///    checked row's link is kept against a match-only reading of it (I3).
Decision decide(
  String messageId,
  Observation o,
  LedgerView view, {
  required String reader,
  bool decisionChanged = false,
}) {
  final user = view.userDecision(messageId);
  final linked = view.liveEvidenceFor(messageId);
  final source = sourceOf(messageId, o);
  final manual = source == MessageSource.manual;
  final withdrawable = manual || source == MessageSource.statement;
  if (withdrawable && !o.movesMoney) return linked == null ? const Skip() : Detach(linked.txnId, const Skip());
  if (linked != null && linked.createdBy == EvidenceBy.user && (decisionChanged || user == null)) {
    return Detach(linked.txnId, decide(messageId, o, _Without(view, linked), reader: reader));
  }
  if (user != null) return _decideByUser(messageId, o, view, user, reader);
  if (linked != null) {
    final txn = view.txn(linked.txnId);
    final without = _Without(view, linked);
    final keep = linked.reader == reader && _sameReading(linked.observation, o)
        ? const Skip()
        : KeepAndRefresh(linked.txnId);
    final alone = txn != null && without.liveEvidenceOf(txn.id).isEmpty;
    if (manual && alone) return keep;
    // A checked row is never replaced by a match-only reading of itself
    // (review I3: a key without a balance can come from either import).
    if (source == MessageSource.statement &&
        !identical(
          statementReadingToKeep(stored: linked.observation, storedReader: linked.reader, o: o, reader: reader).reading,
          o,
        )) {
      return const Skip();
    }
    if (alone && isUncheckedStatementReader(reader)) {
      return Detach(linked.txnId, _decideUnlinked(messageId, o, without, reader));
    }
    if (txn != null &&
        o.movesMoney &&
        o.amountMinor == txn.amountMinor &&
        o.direction == txn.direction &&
        !_referencesAnotherTxn(messageId, o, without, txn.id)) {
      return keep;
    }
    return Detach(linked.txnId, _decideUnlinked(messageId, o, without, reader));
  }
  return _decideUnlinked(messageId, o, view, reader);
}

/// [o] under the user's decision [user]:
/// - [NotPayment]: unlinked ([Detach] if linked), [Skip].
/// - [ItsPayment]: needs the reading's amount and direction, else
///   [Review] ([reviewNoCheckedAmount]). Linked to a txn whose other live
///   evidence (if any) has that amount and direction: kept ([Skip] or
///   [KeepAndRefresh]). Otherwise [NewTxn] (after a [Detach]).
/// - [SameAs]: the chosen txn's other live evidence must have the reading's
///   amount and direction ([Attach], or kept when already linked there);
///   otherwise [Review] ([reviewChosenPaymentDiffers]) with the chosen txn as
///   the candidate if it still exists.
Decision _decideByUser(String messageId, Observation o, LedgerView view, UserDecision user, String reader) {
  final linked = view.liveEvidenceFor(messageId);
  final without = linked == null ? view : _Without(view, linked);
  final amount = o.amountMinor;
  final direction = o.direction;
  // Only an amount checked against the text: a decision never lets an
  // unvalidated reading (e.g. "model amount disagrees with text") post.
  final hasAmount = amount != null && direction != null && o.amountChecked;

  /// [txnId]'s live evidence other than this message agrees with [o].
  bool othersAgree(String txnId) => without
      .liveEvidenceOf(txnId)
      .every((e) => e.observation.amountMinor == amount && e.observation.direction == direction);

  Decision keep(String txnId) =>
      linked!.reader == reader && _sameReading(linked.observation, o) ? const Skip() : KeepAndRefresh(txnId);
  Decision after(Decision next) => linked == null ? next : Detach(linked.txnId, next);

  switch (user) {
    case NotPayment():
      return after(const Skip());
    case ItsPayment():
      if (!hasAmount) return after(const Review([], reviewNoCheckedAmount));
      // Its own transaction: a link the app made (a window or reference
      // merge) is undone; one made under this decision is kept.
      if (linked != null && linked.createdBy == EvidenceBy.user && othersAgree(linked.txnId)) {
        return keep(linked.txnId);
      }
      return after(const NewTxn());
    case SameAs(:final txnId):
      final chosen = without.liveEvidenceOf(txnId);
      if (hasAmount && chosen.isNotEmpty && othersAgree(txnId)) {
        return linked?.txnId == txnId ? keep(txnId) : after(Attach(txnId));
      }
      final candidates = [if (view.txn(txnId) != null) txnId];
      return after(Review(candidates, hasAmount ? reviewChosenPaymentDiffers : reviewNoCheckedAmount));
  }
}

/// [o]'s reference names a compatible posted txn other than [linkedTxnId]
/// (a re-read found the reference of a payment already in the ledger).
bool _referencesAnotherTxn(String messageId, Observation o, LedgerView view, String linkedTxnId) {
  final ref = normalizeReference(o.reference);
  if (ref == null) return false;
  return _byReference(messageId, o, ref, view).any((t) => t.id != linkedTxnId);
}

/// Posted txns with a compatible institution whose live evidence carries
/// [ref], [o]'s normalised reference. Between messages that are not
/// statement rows any such evidence counts, as before F4c. When [o] or the
/// evidence is a statement row, it counts only in the same direction (D6b)
/// and within [statementReferenceWindow] (D6a).
List<LedgerTxn> _byReference(String messageId, Observation o, String ref, LedgerView view) {
  final source = sourceOf(messageId, o);
  bool counts(Evidence e, LedgerTxn t) {
    if (normalizeReference(e.observation.reference) != ref) return false;
    if (source != MessageSource.statement && e.source != MessageSource.statement) return true;
    final a = o.occurredAt;
    final b = e.observation.occurredAt;
    return o.direction == t.direction && a != null && b != null && a.difference(b).abs() <= statementReferenceWindow;
  }

  return [
    for (final t in view.postedByReference(ref))
      if (_institutionCompatible(o, view, t) && view.liveEvidenceOf(t.id).any((e) => counts(e, t))) t,
  ];
}

/// A window candidate: the txn, its live evidence, and how many calendar
/// days its nearest evidence within the window is from the message.
typedef _Candidate = ({LedgerTxn txn, List<Evidence> live, int days});

Decision _decideUnlinked(String messageId, Observation o, LedgerView view, String reader) {
  if (o.kind == ObservationKind.upcoming && o.status == ObservationStatus.parsed && o.amountMinor != null) {
    return const Upcoming();
  }
  if (!o.movesMoney) return const Skip();
  final amount = o.amountMinor;
  final direction = o.direction;
  if (amount == null || direction == null) return const Skip();
  // What would otherwise be a new payment: a match-only row waits in Review.
  final fresh = isUncheckedStatementReader(reader) ? const Review([], reviewNotOnAnyMessage) : const NewTxn();

  final ref = normalizeReference(o.reference);
  if (ref != null) {
    final sameRef = _byReference(messageId, o, ref, view);
    if (sameRef.isNotEmpty) {
      final matching = [
        for (final t in sameRef)
          if (t.amountMinor == amount && t.direction == direction) t,
      ];
      if (matching.length == 1 && matching.length == sameRef.length) return Attach(matching.single.id);
      return Review(_ids(sameRef), matching.length > 1 ? reviewSeveralByReference : reviewSameReferenceConflict);
    }
  }

  final at = o.occurredAt;
  if (at == null || isCash(o)) return fresh;
  final source = sourceOf(messageId, o);
  final statement = source == MessageSource.statement;
  final reach = statementWindow * 2;
  final candidates = <_Candidate>[];
  // Same amount and direction on another account that may be at the same
  // bank, when a row is paired with a payment (D6e, in both directions).
  final elsewhere = <_Candidate>[];
  for (final t in view.postedNear(
    amountMinor: amount,
    direction: direction,
    from: at.subtract(reach),
    to: at.add(reach),
  )) {
    if (t.amountMinor != amount || t.direction != direction || t.state != TxnState.posted) continue;
    final live = view.liveEvidenceOf(t.id).toList();
    if (live.isEmpty) continue;
    if (live.any((e) => isCash(e.observation))) continue;
    final rowsOnly = live.every((e) => e.source == MessageSource.statement);
    // The evidence this message may pair with.
    final List<Evidence> pairWith;
    if (statement) {
      // A payment with a row already: only a row of another import that is
      // the same movement (same account, day, amount and direction; review
      // I2: keys can differ between imports). Two rows of one import
      // (one reader) never share a payment.
      final rows = [
        for (final e in live)
          if (e.source == MessageSource.statement) e,
      ];
      if (rows.any((e) => e.reader == reader)) continue;
      if (rows.isNotEmpty && !rows.every((e) => _sameMovement(o, e.observation))) continue;
      pairWith = live;
    } else {
      if (live.any((e) => e.source == source)) continue;
      // Rows widen nothing between messages: they count only on a payment
      // no message backs (review I1).
      pairWith = rowsOnly
          ? live
          : [
              for (final e in live)
                if (e.source != MessageSource.statement) e,
            ];
    }
    int? days;
    for (final e in pairWith) {
      final et = e.observation.occurredAt;
      if (et == null) continue;
      final gap = _dayGap(at, et);
      final bool near;
      if (statement || e.source == MessageSource.statement) {
        near = gap <= statementWindowDays;
      } else {
        final w = windowFor(source, e.source);
        near = w != null && at.difference(et).abs() <= w;
      }
      if (near && (days == null || gap < days)) days = gap;
    }
    if (days == null) continue;
    final rowPairing = statement || rowsOnly;
    if (rowPairing && !_linked(o, view, t) && _importLacksBank(o, statement, view, t, rowsOnly)) {
      elsewhere.add((txn: t, live: live, days: days));
      continue;
    }
    if (!_accountCompatible(o, view, t, links: rowPairing)) {
      if (rowPairing && _maybeSameBank(o, view, t)) elsewhere.add((txn: t, live: live, days: days));
      continue;
    }
    candidates.add((txn: t, live: live, days: days));
  }
  int nearest(List<_Candidate> cs) => cs.map((c) => c.days).reduce((a, b) => a < b ? a : b);
  final all = _ids(candidates.map((c) => c.txn));
  // A payment on another account nearer than any on this one, or none on
  // this one: ask (D6e, review C1, C2), never attach to a farther one or
  // post a second. On a tie the own account's wins (review R3).
  if (elsewhere.isNotEmpty && (candidates.isEmpty || nearest(elsewhere) < nearest(candidates))) {
    final ids = _ids([
      for (final c in [...candidates, ...elsewhere]) c.txn,
    ]);
    return Review(ids, source == MessageSource.manual ? reviewLooksRecorded : reviewOtherAccount);
  }
  if (candidates.isEmpty) return fresh;
  if (source == MessageSource.manual) return Review(all, reviewLooksRecorded);
  // Statement rows are dated by day: pair by the nearest day (D6c, D6d).
  final rows = statement || candidates.every((c) => c.live.every((e) => e.source == MessageSource.statement));
  var pool = candidates;
  if (rows) {
    final n = nearest(candidates);
    pool = [
      for (final c in candidates)
        if (c.days == n) c,
    ];
  }
  // A candidate is a hand entry the message cannot be tied to by account.
  final unsure = pool.any(
    (c) => c.live.any((e) => e.source == MessageSource.manual && !_sameAccount(o, e.observation)),
  );
  if (pool.length == 1 && unsure) return Review(_ids([pool.single.txn]), reviewMaybeEnteredByHand);
  if (pool.length == 1) return Attach(pool.single.txn.id);
  if (rows && _interchangeable(pool, view)) {
    final earliest = [...pool]..sort((a, b) => _byTime(a.txn, b.txn));
    return Attach(earliest.first.txn.id);
  }
  return Review(all, reviewSeveralCandidates);
}

/// [o] (a statement row) and [other] (a row of another import) are the same
/// movement: the same account (masks equal, institutions equal or one
/// unknown: whether an unknown one may be another bank is asked at the
/// account, [_importLacksBank]), the same day, amount and direction
/// (review I2).
bool _sameMovement(Observation o, Observation other) {
  final a = accountOf(o);
  final b = accountOf(other);
  final at = o.occurredAt;
  final bt = other.occurredAt;
  if (a == null || b == null || at == null || bt == null) return false;
  if (a.mask != b.mask) return false;
  if (a.institutionId != null && b.institutionId != null && a.institutionId != b.institutionId) return false;
  return o.amountMinor == other.amountMinor && o.direction == other.direction && _dayGap(at, bt) == 0;
}

/// The owner linked [o]'s account and [t]'s.
bool _linked(Observation o, LedgerView view, LedgerTxn t) {
  final mine = accountOf(o);
  final id = t.accountId;
  return mine != null && id != null && id != mine.id && view.accountsLinked(mine.id, id);
}

/// In a row pair, [o]'s account and [t]'s have the same last 4 but only one
/// institution is known, and the unknown one is a statement import's
/// ([o] a row with none, or [t] backed by rows only on an account with
/// none): maybe two banks' accounts, so ask, never merge (review R5).
bool _importLacksBank(Observation o, bool statement, LedgerView view, LedgerTxn t, bool rowsOnly) {
  final mine = accountOf(o);
  final id = t.accountId;
  if (mine == null || id == null || id == mine.id) return false;
  final theirs = view.account(id);
  if (theirs == null || theirs.mask != mine.mask) return false;
  if (mine.institutionId == null && theirs.institutionId != null) return statement;
  if (theirs.institutionId == null && mine.institutionId != null) return rowsOnly;
  return false;
}

/// Calendar days between [a] and [b], in local time (statement rows are
/// dated local noon of their day).
int _dayGap(DateTime a, DateTime b) {
  final x = a.toLocal();
  final y = b.toLocal();
  return DateTime.utc(x.year, x.month, x.day).difference(DateTime.utc(y.year, y.month, y.day)).inDays.abs();
}

/// Candidates that are one payment as good as another (D6d): the same
/// account, or accounts the owner linked (amount and direction are already
/// equal), and no hand entry.
bool _interchangeable(List<_Candidate> pool, LedgerView view) {
  final account = pool.first.txn.accountId;
  bool same(String? id) => id == account || (id != null && account != null && view.accountsLinked(id, account));
  return pool.every((c) => same(c.txn.accountId) && c.live.every((e) => e.source != MessageSource.manual));
}

/// Earlier first; equal times by id, numbers compared as numbers
/// (`txn:9` before `txn:10`).
int _byTime(LedgerTxn a, LedgerTxn b) {
  final c = a.occurredAt.compareTo(b.occurredAt);
  if (c != 0) return c;
  final na = _idNumber.firstMatch(a.id);
  final nb = _idNumber.firstMatch(b.id);
  if (na != null && nb != null && na.group(1) == nb.group(1)) {
    final d = int.parse(na.group(2)!).compareTo(int.parse(nb.group(2)!));
    if (d != 0) return d;
  }
  return a.id.compareTo(b.id);
}

final _idNumber = RegExp(r'^(.*?)(\d{1,15})$');

/// [t]'s account is another account than [o]'s that may be at the same
/// bank: both known, different masks, types not known to differ (a credit
/// card is no card on a bank account; review I5), and the same institution
/// or one of them unknown (D6e).
bool _maybeSameBank(Observation o, LedgerView view, LedgerTxn t) {
  final mine = accountOf(o);
  final id = t.accountId;
  if (mine == null || id == null) return false;
  final theirs = view.account(id);
  if (theirs == null || theirs.mask == null || theirs.mask == mine.mask) return false;
  if (typesDiffer(view.account(mine.id)?.type, theirs.type)) return false;
  return theirs.institutionId == null || mine.institutionId == null || theirs.institutionId == mine.institutionId;
}

/// Both name an account and it is the same one (mask, and institution when
/// both know it).
bool _sameAccount(Observation a, Observation b) {
  final ma = a.accountLast4?.trim();
  final mb = b.accountLast4?.trim();
  if (ma == null || mb == null || ma.isEmpty || ma != mb) return false;
  return a.institutionId == null || b.institutionId == null || a.institutionId == b.institutionId;
}

List<String> _ids(Iterable<LedgerTxn> ts) => {for (final t in ts) t.id}.toList()..sort();

/// Equal, or one side unknown. A txn's institutions are its live evidence's.
bool _institutionCompatible(Observation o, LedgerView view, LedgerTxn t) {
  final mine = o.institutionId;
  if (mine == null) return true;
  final theirs = {
    for (final e in view.liveEvidenceOf(t.id))
      if (e.observation.institutionId != null) e.observation.institutionId!,
  };
  return theirs.isEmpty || theirs.contains(mine);
}

/// Same mask with a compatible institution, or one side has no account, or
/// ([links]: a statement row paired with a payment) the owner linked the
/// two accounts ([LedgerView.accountsLinked]; never between messages).
bool _accountCompatible(Observation o, LedgerView view, LedgerTxn t, {required bool links}) {
  final mine = accountOf(o);
  final id = t.accountId;
  if (mine == null || id == null) return true;
  if (id == mine.id) return true;
  if (links && view.accountsLinked(mine.id, id)) return true;
  final theirs = view.account(id);
  if (theirs == null) return true;
  return theirs.mask == mine.mask && (theirs.institutionId == null || mine.institutionId == null);
}

/// Compared as encoded JSON: nested values (a card bill, a card payment)
/// are maps, never `==` to an equal copy.
bool _sameReading(Observation a, Observation b) => jsonEncode(a.toJson()) == jsonEncode(b.toJson());

/// [view] with [removed] (a message's live evidence) taken away, as the
/// ledger will be after the detach.
final class _Without implements LedgerView {
  _Without(this.view, this.removed);
  final LedgerView view;
  final Evidence removed;

  bool _isRemoved(Evidence e) => e.messageId == removed.messageId && e.txnId == removed.txnId;

  @override
  Evidence? liveEvidenceFor(String messageId) =>
      messageId == removed.messageId ? null : view.liveEvidenceFor(messageId);

  @override
  Iterable<Evidence> liveEvidenceOf(String txnId) => view.liveEvidenceOf(txnId).where((e) => !_isRemoved(e));

  @override
  LedgerTxn? txn(String id) {
    final t = view.txn(id);
    if (t == null || id != removed.txnId) return t;
    return deriveTxn(id, liveEvidenceOf(id), previous: t);
  }

  bool _stillPosted(LedgerTxn t) => t.id != removed.txnId || liveEvidenceOf(t.id).isNotEmpty;

  @override
  Iterable<LedgerTxn> postedByReference(String reference) => view
      .postedByReference(reference)
      .where((t) => liveEvidenceOf(t.id).any((e) => normalizeReference(e.observation.reference) == reference))
      .map((t) => txn(t.id)!);

  @override
  Iterable<LedgerTxn> postedNear({
    required int amountMinor,
    required Direction direction,
    required DateTime from,
    required DateTime to,
  }) => view
      .postedNear(amountMinor: amountMinor, direction: direction, from: from, to: to)
      .where(_stillPosted)
      .map((t) => txn(t.id)!);

  @override
  Account? account(String id) => view.account(id);

  @override
  UserDecision? userDecision(String messageId) => view.userDecision(messageId);

  @override
  bool accountsLinked(String a, String b) => view.accountsLinked(a, b);
}
