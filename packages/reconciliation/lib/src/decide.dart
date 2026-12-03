/// The matcher: what one message's current reading does to the ledger.
/// Pure: reads a [LedgerView], returns a [Decision]; applying it is the
/// store's job (see [MemoryLedger] for the reference behaviour).
library;

import 'package:money_ingestion/money_ingestion.dart';

import 'ledger.dart';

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

const reviewSameReferenceConflict = 'same reference, different amount or direction';
const reviewSeveralByReference = 'several transactions have this reference';
const reviewSeveralCandidates = 'several transactions match';

/// Confirmed rules and validated model readings; not the generic parser.
bool isTrustedReader(String parser) => parser.startsWith('rule:') || parser.startsWith('ai:');

/// Reference compared case-insensitively, trimmed; blank is none.
String? normalizeReference(String? reference) {
  final r = reference?.trim().toLowerCase();
  return r == null || r.isEmpty ? null : r;
}

/// Source kind of a message: the reading's, else the id's prefix (`sms:12`).
MessageSource sourceOf(String messageId, Observation o) {
  if (o.source != null) return o.source!;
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
  return smsEmailWindow;
}

/// Transaction [id] as its live evidence describes it. Fields come from the
/// most trusted evidence ([isTrustedReader] first, then earliest, then
/// message id); optional fields it lacks fall back to the next in that order.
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
    verified: ordered.any((e) => isTrustedReader(e.reader)),
  );
}

int _byTrust(Evidence a, Evidence b) {
  final ta = isTrustedReader(a.reader) ? 0 : 1;
  final tb = isTrustedReader(b.reader) ? 0 : 1;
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
/// 1. Linked already: still a parsed transaction with the txn's amount and
///    direction, and its reference names no other compatible posted txn →
///    [Skip] if the reading is unchanged, else [KeepAndRefresh]. Otherwise
///    [Detach] with the decision for the message unlinked (so a reference
///    found on re-read merges it into the payment that has it).
/// 2. Unlinked: parsed upcoming → [Upcoming] (a held `needsReview` upcoming
///    may be a real payment: [Skip]); anything but a parsed transaction
///    with amount and direction → [Skip].
/// 3. Reference: posted txns with live evidence carrying the same reference
///    and a compatible institution. One with the same amount and direction
///    and no conflicting one → [Attach]; otherwise [Review].
/// 4. Window: posted txns with the same amount and direction, a compatible
///    account, no live evidence from the message's source kind, and some
///    evidence within the source-pair window. One → [Attach], several →
///    [Review], none → [NewTxn]. No time → [NewTxn].
Decision decide(String messageId, Observation o, LedgerView view, {required String reader}) {
  final linked = view.liveEvidenceFor(messageId);
  if (linked != null) {
    final txn = view.txn(linked.txnId);
    final without = _Without(view, linked);
    if (txn != null &&
        o.movesMoney &&
        o.amountMinor == txn.amountMinor &&
        o.direction == txn.direction &&
        !_referencesAnotherTxn(o, without, txn.id)) {
      return linked.reader == reader && _sameReading(linked.observation, o) ? const Skip() : KeepAndRefresh(txn.id);
    }
    return Detach(linked.txnId, _decideUnlinked(messageId, o, without));
  }
  return _decideUnlinked(messageId, o, view);
}

/// [o]'s reference names a compatible posted txn other than [linkedTxnId]
/// (a re-read found the reference of a payment already in the ledger).
bool _referencesAnotherTxn(Observation o, LedgerView view, String linkedTxnId) {
  final ref = normalizeReference(o.reference);
  if (ref == null) return false;
  return view.postedByReference(ref).any((t) => t.id != linkedTxnId && _institutionCompatible(o, view, t));
}

Decision _decideUnlinked(String messageId, Observation o, LedgerView view) {
  if (o.kind == ObservationKind.upcoming && o.status == ObservationStatus.parsed && o.amountMinor != null) {
    return const Upcoming();
  }
  if (!o.movesMoney) return const Skip();
  final amount = o.amountMinor;
  final direction = o.direction;
  if (amount == null || direction == null) return const Skip();

  final ref = normalizeReference(o.reference);
  if (ref != null) {
    final sameRef = view.postedByReference(ref).where((t) => _institutionCompatible(o, view, t)).toList();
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
  if (at == null) return const NewTxn();
  final source = sourceOf(messageId, o);
  final reach = statementWindow * 2;
  final candidates = <LedgerTxn>[];
  for (final t in view.postedNear(
    amountMinor: amount,
    direction: direction,
    from: at.subtract(reach),
    to: at.add(reach),
  )) {
    if (t.amountMinor != amount || t.direction != direction || t.state != TxnState.posted) continue;
    if (!_accountCompatible(o, view, t)) continue;
    final live = view.liveEvidenceOf(t.id).toList();
    if (live.isEmpty) continue;
    if (live.any((e) => e.source == source)) continue;
    final near = live.any((e) {
      final w = windowFor(source, e.source);
      final et = e.observation.occurredAt;
      return w != null && et != null && at.difference(et).abs() <= w;
    });
    if (near) candidates.add(t);
  }
  if (candidates.isEmpty) return const NewTxn();
  if (candidates.length == 1) return Attach(candidates.single.id);
  return Review(_ids(candidates), reviewSeveralCandidates);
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

/// Same mask with a compatible institution, or one side has no account.
bool _accountCompatible(Observation o, LedgerView view, LedgerTxn t) {
  final mine = accountOf(o);
  final id = t.accountId;
  if (mine == null || id == null) return true;
  if (id == mine.id) return true;
  final theirs = view.account(id);
  if (theirs == null) return true;
  return theirs.mask == mine.mask && (theirs.institutionId == null || mine.institutionId == null);
}

bool _sameReading(Observation a, Observation b) {
  final ja = a.toJson();
  final jb = b.toJson();
  if (ja.length != jb.length) return false;
  for (final k in ja.keys) {
    if (ja[k] != jb[k]) return false;
  }
  return true;
}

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
}
