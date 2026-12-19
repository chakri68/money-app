/// The ledger persisted in Drift: [LedgerStore.record] stores a message's
/// current reading, decides it and applies the decision in one database
/// transaction, with the same outcome as `MemoryLedger`.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';

import 'attachment_records.dart';
import 'database.dart';
import 'group_records.dart';
import 'manual_records.dart';
import 'payee_records.dart';
import 'people_records.dart';
import 'split_records.dart';
import 'statement_records.dart';

part 'notes_store.dart';
part 'own_moves_store.dart';
part 'statement_store.dart';

/// Counts for the home screen.
final class LedgerSummary {
  /// Posted transactions.
  final int posted;

  /// Posted transactions backed by a confirmed rule or validated model reading.
  final int verified;

  /// Messages linked (live evidence) to a posted transaction.
  final int linkedMessages;

  /// Messages waiting for review.
  final int review;

  /// Upcoming items.
  final int upcoming;

  const LedgerSummary({
    required this.posted,
    required this.verified,
    required this.linkedMessages,
    required this.review,
    required this.upcoming,
  });

  @override
  String toString() =>
      'LedgerSummary(posted: $posted, verified: $verified, linked: $linkedMessages, '
      'review: $review, upcoming: $upcoming)';
}

/// A message's stored reading and what the ledger did with it.
final class ObservationRecord {
  final String messageId;
  final String reader;
  final Observation observation;

  /// [decisionName] of the last decision (a detach is stored as what followed it).
  final String decision;

  /// The transaction the message is linked to now, if any.
  final String? txnId;

  /// Review only.
  final String? reason;

  /// Review only; sorted.
  final List<String> candidateTxnIds;
  final DateTime updatedAt;

  const ObservationRecord({
    required this.messageId,
    required this.reader,
    required this.observation,
    required this.decision,
    this.txnId,
    this.reason,
    this.candidateTxnIds = const [],
    required this.updatedAt,
  });
}

/// A message the user settled, with its stored reading.
final class DecidedRecord {
  final ObservationRecord record;
  final UserDecision decision;
  final DateTime decidedAt;

  const DecidedRecord({required this.record, required this.decision, required this.decidedAt});
}

/// A posted transaction as the screens show it.
final class PostedTxn {
  final LedgerTxn txn;

  /// Its account, if the readings named one.
  final Account? account;

  /// Readers of its live evidence (`rule:<id>`, `ai:<model>`, the generic
  /// parser), sorted.
  final List<String> readers;

  /// The merchant its most trusted live reading suggests (a confirmed format,
  /// else the model, else the parser), for display; null when none does.
  final String? merchant;

  /// The category its most trusted live reading suggests (the model's, one
  /// of `readingCategories`), for display; null when none does.
  final String? category;

  /// The payment the user entered by hand that is evidence of it, if any.
  final ManualEntry? manual;

  /// A live reading of it says it came through a mandate, AutoPay or a
  /// standing instruction (`Observation.viaMandate`, in the stored JSON).
  final bool mandate;

  /// A live reading of it says it pays a credit card's bill
  /// (`Observation.cardPayment`, in the stored JSON; T11), naming the card
  /// when the text does.
  final CardPayment? cardPayment;

  /// The rail its live readings' messages name (`Observation.rail`, in the
  /// stored JSON; T20): UPI when any says so, else another rail when any
  /// does, else a bank account when any does; null when none names one.
  final PayRail? rail;

  /// Only statement rows back it (no message, no hand entry): the app keeps
  /// such payments out of nudges (plan D12; F4f wires it).
  final bool statementOnly;

  /// A live reading of it says it was a cash withdrawal
  /// (`Observation.cashWithdrawal`, in the stored JSON; F4h).
  final bool cashWithdrawal;

  /// A live reading says it is a loan EMI or an insurance premium on a
  /// mandate (`Observation.loanPayment`; owner 2026-12-07).
  final bool loanPayment;

  /// A live reading is worded as money moved between accounts
  /// (`Observation.transferWording`; F4h review I3).
  final bool transferWording;

  const PostedTxn({
    required this.txn,
    this.account,
    this.readers = const [],
    this.merchant,
    this.category,
    this.manual,
    this.mandate = false,
    this.cardPayment,
    this.rail,
    this.statementOnly = false,
    this.cashWithdrawal = false,
    this.loanPayment = false,
    this.transferWording = false,
  });

  /// Only an entry by hand backs it (it can be edited and deleted).
  bool get byHandOnly => manual != null && readers.length == 1 && readers.single == manualReader;
}

/// A card bill a message gave (T11): the bill, read by code and agreed by
/// the model (`Observation.bill`), and the message it came in.
final class CardBillRecord {
  final String messageId;
  final CardBill bill;
  final String? institutionId;
  final DateTime? occurredAt;

  const CardBillRecord({required this.messageId, required this.bill, this.institutionId, this.occurredAt});
}

/// Stored name of [d]; a [Detach] is named after what followed it.
String decisionName(Decision d) => switch (d) {
  Skip() => 'skip',
  NewTxn() => 'newTxn',
  Attach() => 'attach',
  KeepAndRefresh() => 'keep',
  Upcoming() => 'upcoming',
  Review() => 'review',
  Detach(:final next) => decisionName(next),
};

/// Reach of the window prefetch: at least what `decide` asks `postedNear` for
/// (twice the widest source-pair window). A wider superset is harmless.
const _reach = Duration(days: 7);

final class LedgerStore {
  LedgerStore._(this._db, this._clock);

  final LedgerDatabase _db;
  final DateTime Function() _clock;

  /// While above 0 (an import's chunk being decided), the nearby re-decide
  /// of a statement row that posts or joins a payment waits in
  /// [_nearbyLater] and runs once per distinct (amount, direction, day,
  /// reader) at the end of the chunk (F4d re-review: cost).
  int _deferNearby = 0;
  final _nearbyLater = <(String, Observation)>[];

  /// The ledger on [e] (the app passes an encrypted file executor; tests an
  /// in-memory one). Tables are created on first use.
  static LedgerStore open(QueryExecutor e, {DateTime Function()? clock}) =>
      LedgerStore._(LedgerDatabase(e), clock ?? DateTime.now);

  /// [open] on a fresh executor from [connect], then opens it (key check,
  /// tables created on first use) before returning. Two engines may open a
  /// fresh file at the same moment; a first open that loses that race is
  /// closed and tried again, up to [attempts] times.
  static Future<LedgerStore> openReady(
    QueryExecutor Function() connect, {
    DateTime Function()? clock,
    int attempts = 5,
  }) async {
    for (var i = 1; ; i++) {
      final store = open(connect(), clock: clock);
      try {
        await store._db.customSelect('SELECT count(*) FROM txns').get();
        return store;
      } on Object {
        try {
          await store.close();
        } on Object {
          // Closing a connection that never opened.
        }
        if (i >= attempts) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 50 * i));
      }
    }
  }

  Future<void> close() => _db.close();

  /// Stores [reading], the current reading of [m] (never [m]'s body), decides
  /// it and applies the decision, all in one database transaction. The reader
  /// is `reading.parser`. The reading is dated and attributed from [m] here
  /// (`Observation.withMessage`, idempotent), so callers cannot lose that.
  /// A decision the user made about [m] stands (`decide` reads it).
  ///
  /// A statement row (`stmt:`) keeps a checked reading against a later
  /// match-only one (`statementReadingToKeep`, F4c R6): the kept reading is
  /// what is stored and decided. A card bill's reading marks its card's
  /// account a card (`AccountType.card`; only credit cards have bills).
  Future<Decision> record(SourceMessage m, Observation reading) => _db.transaction(() async {
    var o = reading.withMessage(m);
    final now = _clock();
    // R6 matters only for a reading of money that moved (a withdrawn one
    // always replaces the kept reading).
    final stored = m.id.startsWith(statementMessagePrefix) && o.movesMoney ? await observation(m.id) : null;
    // A write first, so the transaction holds the write lock (waiting out
    // another engine's write with busy_timeout) before anything is read.
    await _db.into(_db.observations).insertOnConflictUpdate(_observationRow(m.id, o, now, decision: 'pending'));
    if (stored != null) {
      o = statementReadingToKeep(
        stored: stored.observation,
        storedReader: stored.reader,
        o: o,
        reader: o.parser,
      ).reading;
      // The names pass's display fields (F4g) stay when the same row is
      // read again (a re-import, another import of it).
      final s = stored.observation;
      if (o.merchantSuggestion == null &&
          o.categorySuggestion == null &&
          (s.merchantSuggestion != null || s.categorySuggestion != null) &&
          s.amountMinor == o.amountMinor &&
          s.direction == o.direction) {
        o = Observation.fromJson({
          ...o.toJson(),
          'merchantSuggestion': s.merchantSuggestion,
          'categorySuggestion': s.categorySuggestion,
        });
      }
    }
    if (o.bill?.card case final card?) {
      await _setAccountType(accountIdFor(o.institutionId, card), o.institutionId, card, AccountType.card);
    }
    final kept = o;
    return _decideAndApply(m.id, kept, now, (mem) => mem.record(m.id, kept, reader: kept.parser));
  });

  /// Sets account [id]'s type to [type] when it has none yet (`unknown`), or
  /// adds the account; a known type is never changed.
  Future<void> _setAccountType(String id, String? institutionId, String mask, AccountType type) async {
    await _db
        .into(_db.accounts)
        .insert(
          AccountsCompanion.insert(id: id, institutionId: Value(institutionId), mask: Value(mask), type: type.name),
          mode: InsertMode.insertOrIgnore,
        );
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id) & a.type.equals(AccountType.unknown.name))).write(
      AccountsCompanion(type: Value(type.name)),
    );
  }

  /// Stores the user's decision [decision] about [messageId] (null removes
  /// it: undo) and decides the message's stored reading again under it, in
  /// one database transaction. A link made under an earlier decision is
  /// dropped first (`MemoryLedger.settle`). Throws [StateError] when the
  /// message was never recorded (there is no reading to decide).
  ///
  /// A statement row the owner settles **It's a payment** or **Same as**
  /// (with no earlier decision of theirs) must still be waiting in Review
  /// (F4d review C1, re-review 2): one stored as waiting is decided again
  /// first (a late SMS or another import may have recorded it since); if
  /// it is not waiting (then or after that), nothing is settled and
  /// [StatementRowNotWaiting] gives the payment it is on (`txnId`: "Already
  /// recorded"). So a question tapped from an older Review list can never
  /// post a movement twice. Separating a row the matcher attached ("Not the
  /// same payment", from the payment sheet) is an explicit [separate]:
  /// then a row not waiting is settled as asked.
  Future<Decision> settle(String messageId, UserDecision? decision, {bool separate = false}) async {
    if (messageId.startsWith(statementMessagePrefix) &&
        (decision is ItsPayment || decision is SameAs) &&
        await userDecision(messageId) == null) {
      final before = await observation(messageId);
      if (before != null) {
        if (before.decision == 'review') await StatementStore(this)._rerecord(messageId);
        final now = (await observation(messageId))!;
        if (now.decision != 'review' && (before.decision == 'review' || !separate)) {
          throw StatementRowNotWaiting(now.decision, now.txnId);
        }
      }
    }
    return _settle(messageId, decision);
  }

  Future<Decision> _settle(String messageId, UserDecision? decision) => _db.transaction(() async {
    final now = _clock();
    // A write first (the write lock), as in [record].
    final touched = await (_db.update(_db.observations)..where((r) => r.messageId.equals(messageId))).write(
      ObservationsCompanion(updatedAt: Value(now.millisecondsSinceEpoch)),
    );
    if (touched == 0) throw StateError('no reading recorded for this message');
    final o = (await observation(messageId))!.observation;
    final d = await _decideAndApply(
      messageId,
      o,
      now,
      (mem) => mem.settle(messageId, decision, o, reader: o.parser),
      extraTxnIds: [if (decision is SameAs) decision.txnId],
    );
    if (decision == null) {
      await (_db.delete(_db.userDecisions)..where((r) => r.messageId.equals(messageId))).go();
    } else {
      await _db
          .into(_db.userDecisions)
          .insertOnConflictUpdate(
            UserDecisionsCompanion.insert(
              messageId: messageId,
              decision: decision.name,
              txnId: Value(decision is SameAs ? decision.txnId : null),
              decidedAt: now.millisecondsSinceEpoch,
            ),
          );
    }
    if (manualEntryId(messageId) case final entryId?) await _followEntry(entryId);
    return d;
  });

  /// "Not the same payment": hand entry [entryId], merged with the messages
  /// of its transaction, becomes its own payment (It's a payment). A message
  /// the user put on that transaction ("Same as" it) and still on it keeps
  /// it, now as It's a payment: its "Same as" would follow the entry away, or
  /// ask again, on its next read. One in review keeps its "Same as". One
  /// write. Returns those messages, for [rejoinManual].
  Future<List<String>> separateManual(int entryId) => _db.transaction(() async {
    await _writeLock();
    final messageId = manualMessageId(entryId);
    final txnId = (await observation(messageId))?.txnId;
    final converted = <String>[];
    if (txnId != null) {
      final rows =
          await (_db.select(_db.userDecisions)
                ..where((r) => r.decision.equals('sameAs') & r.txnId.equals(txnId))
                ..where((r) => r.messageId.equals(messageId).not()))
              .get();
      for (final r in rows) {
        // Only a message on that payment now: one waiting in review keeps
        // its "Same as" and asks again.
        if ((await observation(r.messageId))?.txnId != txnId) continue;
        await (_db.update(_db.userDecisions)..where((x) => x.messageId.equals(r.messageId))).write(
          UserDecisionsCompanion(
            decision: Value(const ItsPayment().name),
            txnId: const Value(null),
            decidedAt: Value(_clock().millisecondsSinceEpoch),
          ),
        );
        converted.add(r.messageId);
      }
    }
    await settle(messageId, const ItsPayment());
    return converted;
  });

  /// Undo of [separateManual]: entry [entryId] is the payment [txnId] again,
  /// and the messages it changed ([messages]) are "Same as" it again. One
  /// write.
  Future<void> rejoinManual(int entryId, String txnId, {List<String> messages = const []}) => _db.transaction(() async {
    await _writeLock();
    for (final m in messages) {
      await (_db.update(
        _db.userDecisions,
      )..where((x) => x.messageId.equals(m) & x.decision.equals(const ItsPayment().name))).write(
        UserDecisionsCompanion(
          decision: Value(SameAs(txnId).name),
          txnId: Value(txnId),
          decidedAt: Value(_clock().millisecondsSinceEpoch),
        ),
      );
    }
    await settle(manualMessageId(entryId), SameAs(txnId));
  });

  /// Loads the working set for [messageId] (with its stored user decision),
  /// runs [run] on it, writes back what changed and the observation row.
  Future<Decision> _decideAndApply(
    String messageId,
    Observation o,
    DateTime now,
    Decision Function(MemoryLedger) run, {
    Iterable<String> extraTxnIds = const [],
  }) async {
    final ws = await _WorkingSet.load(_db, messageId, o, extraTxnIds: extraTxnIds);
    var next = ws.nextN;
    final newNs = <String, int>{};
    String newTxnId() {
      final n = next++;
      newNs['txn:$n'] = n;
      return 'txn:$n';
    }

    // The working set holds one message's user decision only, so it must not
    // decide other messages: the store re-decides the rows a message left,
    // rows waiting on a voided candidate and rows waiting near a payment
    // itself ([_refreshLeft], [_refreshReviews], [_refreshNearbyRowReviews]),
    // each with its own decision and observation row, as `MemoryLedger`
    // does in one ledger (F4d review parity test).
    final mem = MemoryLedger(clock: _clock, newTxnId: newTxnId, redecideRows: false);
    mem.load(
      txns: ws.txns.values,
      evidence: ws.evidence,
      accounts: ws.accounts.values,
      userDecisions: {if (ws.userDecision != null) messageId: ws.userDecision!},
      accountLinks: ws.links,
    );
    final d = run(mem);
    await _writeBack(messageId, ws, mem, newNs);
    final voided = {
      for (final t in mem.txns)
        if (t.state == TxnState.void_ && ws.txns[t.id]?.state == TxnState.posted) t.id,
    };

    final review = _finalDecision(d);
    await _db
        .into(_db.observations)
        .insertOnConflictUpdate(
          _observationRow(
            messageId,
            o,
            now,
            decision: decisionName(d),
            txnId: mem.liveEvidenceFor(messageId)?.txnId,
            review: review is Review ? review : null,
          ),
        );
    // Receipts follow the message to a new payment (T19): "Not a payment"
    // then Undo, or a re-read that changed the amount or direction, leaves
    // the old one void and posts a new one.
    if (mem.liveEvidenceFor(messageId)?.txnId case final live?) await _followMessage(messageId, live);
    if (voided.isNotEmpty) await _refreshReviews(voided, now);
    final left = {for (Decision x = d; x is Detach; x = x.next) x.txnId};
    if (left.isNotEmpty) await _refreshLeft(messageId, left, left.difference(voided), now);
    final last = _finalDecision(d);
    if (last is NewTxn || last is Attach) {
      if (_deferNearby > 0 && messageId.startsWith(statementMessagePrefix)) {
        _nearbyLater.add((messageId, o));
      } else {
        await _refreshNearbyRowReviews(messageId, o, now);
      }
    }
    return d;
  }

  /// Statement rows waiting in Review with [o]'s amount and direction, at
  /// most [statementWindowDays] calendar days from it, decided again: a
  /// payment just posted or joined there (an SMS, a hand entry, a row of
  /// another import) may be theirs (F4d review C1; `MemoryLedger` does the
  /// same). Rows are dated local noon, so the range is noon of the days 3
  /// before and after; served by the partial index `observations_review`.
  Future<void> _refreshNearbyRowReviews(String messageId, Observation o, DateTime now) async {
    final amount = o.amountMinor;
    final at = o.occurredAt?.toLocal();
    final direction = o.direction;
    if (amount == null || at == null || direction == null) return;
    final from = DateTime(at.year, at.month, at.day - statementWindowDays, 12);
    final to = DateTime(at.year, at.month, at.day + statementWindowDays, 12);
    // A waiting row of the same import (the trigger's reader) can never
    // share that payment; at most `nearbyRowReviewsCap` are decided again
    // (oldest first), as `MemoryLedger` does.
    final skipReader = messageId.startsWith(statementMessagePrefix) ? o.parser : null;
    final rows = await _db
        .customSelect(
          "SELECT message_id, reader FROM observations WHERE decision = 'review' AND amount_minor = ?1 "
          "AND occurred_at BETWEEN ?2 AND ?3 AND message_id LIKE 'stmt:%' AND message_id <> ?4 "
          'ORDER BY occurred_at, message_id',
          variables: [
            Variable.withInt(amount),
            Variable.withInt(from.millisecondsSinceEpoch),
            Variable.withInt(to.millisecondsSinceEpoch),
            Variable.withString(messageId),
          ],
          readsFrom: {_db.observations},
        )
        .get();
    final waiting = <String>[];
    for (final r in rows) {
      if (waiting.length >= nearbyRowReviewsCap) break;
      if (r.read<String>('reader') == skipReader) continue;
      final id = r.read<String>('message_id');
      final row = await (_db.select(_db.observations)..where((x) => x.messageId.equals(id))).getSingleOrNull();
      if (row == null || _record(row).observation.direction != direction) continue;
      waiting.add(id);
    }
    for (final id in waiting) {
      final row = await (_db.select(_db.observations)..where((x) => x.messageId.equals(id))).getSingleOrNull();
      if (row == null || row.decision != 'review') continue;
      final kept = _record(row).observation;
      await _decideAndApply(id, kept, now, (mem) => mem.record(id, kept, reader: row.reader));
    }
  }

  /// Runs the nearby re-decides [_deferNearby] held back, once per
  /// distinct (amount, direction, local day, reader).
  Future<void> _flushNearby() async {
    final later = [..._nearbyLater];
    _nearbyLater.clear();
    final amounts = {
      for (final (_, o) in later) ?o.amountMinor,
    };
    if (amounts.isEmpty) return;
    // Usually nothing waits at those amounts: one query on the partial
    // index, and done.
    final waiting = await _db
        .customSelect(
          "SELECT 1 FROM observations WHERE decision = 'review' AND message_id LIKE 'stmt:%' "
          'AND amount_minor IN (${List.filled(amounts.length, '?').join(', ')}) LIMIT 1',
          variables: [for (final a in amounts) Variable.withInt(a)],
          readsFrom: {_db.observations},
        )
        .get();
    if (waiting.isEmpty) return;
    final seen = <(int?, Direction?, String, String)>{};
    final now = _clock();
    await _db.transaction(() async {
      await _writeLock();
      for (final (id, o) in later) {
        final at = o.occurredAt;
        if (at == null || !seen.add((o.amountMinor, o.direction, statementDay(at), o.parser))) continue;
        await _refreshNearbyRowReviews(id, o, now);
      }
    });
  }

  /// What stays on the transactions [left] that [messageId] just left
  /// (one indexed query, `observations_txn`):
  /// - hand entries still on one of them that is not void ([detached]) are
  ///   decided again: no reconcile pass re-reads them, and an entry the user
  ///   put "Same as" that message's payment no longer matches it (it goes
  ///   to review rather than count the payment twice);
  /// - statement rows on any of them are decided again from their stored
  ///   reading and reader: a match-only row left alone is unlinked and
  ///   asked about (F4c D3, I4), as `MemoryLedger` does; a checked row
  ///   stays.
  /// In message id order, hand entries first.
  Future<void> _refreshLeft(String messageId, Set<String> left, Set<String> detached, DateTime now) async {
    final rows =
        await (_db.select(_db.observations)
              ..where((o) => o.txnId.isIn(left) & o.messageId.equals(messageId).not())
              ..where((o) => o.messageId.like('manual:%') | o.messageId.like('stmt:%')))
            .get()
          ..sort((a, b) => a.messageId.compareTo(b.messageId));
    for (final r in rows) {
      if (!r.messageId.startsWith('manual:') || !detached.contains(r.txnId)) continue;
      final o = _record(r).observation;
      await _decideAndApply(r.messageId, o, now, (mem) => mem.record(r.messageId, o, reader: manualReader));
      if (manualEntryId(r.messageId) case final id?) await _followEntry(id);
    }
    for (final r in rows) {
      if (!r.messageId.startsWith(statementMessagePrefix)) continue;
      final o = _record(r).observation;
      await _decideAndApply(r.messageId, o, now, (mem) => mem.record(r.messageId, o, reader: r.reader));
    }
  }

  /// Hand entries and statement rows waiting in review on a transaction in
  /// [voided] are decided again (no reconcile pass re-reads them from a
  /// capture queue), each with its stored reader.
  Future<void> _refreshReviews(Set<String> voided, DateTime now) async {
    // Through the partial index `observations_review` (reviews only); in
    // message id order, sorted here so the query keeps to that index.
    final rows = await (_db.select(
      _db.observations,
    )..where((o) => o.decision.equals('review') & (o.messageId.like('manual:%') | o.messageId.like('stmt:%')))).get()
      ..sort((a, b) => a.messageId.compareTo(b.messageId));
    for (final r in rows) {
      if (!_candidates(r.candidates).any(voided.contains)) continue;
      final o = _record(r).observation;
      await _decideAndApply(r.messageId, o, now, (mem) => mem.record(r.messageId, o, reader: r.reader));
      if (manualEntryId(r.messageId) case final id?) await _followEntry(id);
    }
  }

  static Decision _finalDecision(Decision d) => d is Detach ? _finalDecision(d.next) : d;

  ObservationsCompanion _observationRow(
    String messageId,
    Observation o,
    DateTime now, {
    required String decision,
    String? txnId,
    Review? review,
  }) => ObservationsCompanion.insert(
    messageId: messageId,
    reader: o.parser,
    json: jsonEncode(o.toJson()),
    kind: o.kind.name,
    status: o.status.name,
    occurredAt: Value(o.occurredAt?.millisecondsSinceEpoch),
    amountMinor: Value(o.amountMinor),
    reference: Value(o.reference),
    decision: decision,
    txnId: Value(txnId),
    reason: Value(review?.reason),
    candidates: Value(review == null ? null : jsonEncode(review.candidateTxnIds)),
    updatedAt: now.millisecondsSinceEpoch,
  );

  /// Writes what [mem] changed relative to [ws]. Only the recorded message's
  /// evidence and upcoming item, and the txns and accounts it touches, change.
  Future<void> _writeBack(String messageId, _WorkingSet ws, MemoryLedger mem, Map<String, int> newNs) async {
    for (final t in mem.txns) {
      if (identical(ws.txns[t.id], t)) continue;
      final n = ws.txnN[t.id] ?? newNs[t.id]!;
      await _db.into(_db.txns).insertOnConflictUpdate(_txnRow(n, t));
    }

    final evidence = mem.evidence;
    for (var i = 0; i < evidence.length; i++) {
      final e = evidence[i];
      if (i < ws.evidence.length) {
        if (identical(ws.evidence[i], e)) continue;
        await (_db.update(_db.evidenceRows)..where((r) => r.id.equals(ws.evidenceIds[i]))).write(_evidenceRow(e));
      } else {
        await _db.into(_db.evidenceRows).insert(_evidenceRow(e));
      }
    }

    for (final a in mem.accounts) {
      if (ws.accounts.containsKey(a.id)) continue;
      await _db
          .into(_db.accounts)
          .insert(
            AccountsCompanion.insert(
              id: a.id,
              institutionId: Value(a.institutionId),
              mask: Value(a.mask),
              type: a.type.name,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }

    await (_db.delete(_db.upcomingItems)..where((u) => u.messageId.equals(messageId))).go();
    for (final u in mem.upcoming) {
      await _db
          .into(_db.upcomingItems)
          .insert(
            UpcomingItemsCompanion.insert(
              messageId: u.messageId,
              amountMinor: u.amountMinor,
              occurredAt: Value(u.occurredAt?.millisecondsSinceEpoch),
              counterparty: Value(u.counterparty),
              institutionId: Value(u.institutionId),
            ),
          );
    }
  }

  static TxnsCompanion _txnRow(int n, LedgerTxn t) => TxnsCompanion.insert(
    n: Value(n),
    id: t.id,
    amountMinor: t.amountMinor,
    currency: t.currency,
    direction: t.direction.name,
    occurredAt: t.occurredAt.millisecondsSinceEpoch,
    accountId: Value(t.accountId),
    counterparty: Value(t.counterparty),
    reference: Value(t.reference),
    state: t.state.name,
    verified: t.verified,
  );

  static EvidenceRowsCompanion _evidenceRow(Evidence e) => EvidenceRowsCompanion.insert(
    messageId: e.messageId,
    source: e.source.name,
    txnId: e.txnId,
    reader: e.reader,
    createdBy: e.createdBy.name,
    removedAt: Value(e.removedAt?.millisecondsSinceEpoch),
    observation: jsonEncode(e.observation.toJson()),
    occurredAt: Value(e.observation.occurredAt?.millisecondsSinceEpoch),
    referenceKey: Value(normalizeReference(e.observation.reference)),
  );

  // --- Reads ---------------------------------------------------------------

  /// All transactions, void ones included, in creation order.
  Future<List<LedgerTxn>> txns() async => [
    for (final r in await (_db.select(_db.txns)..orderBy([(t) => OrderingTerm(expression: t.n)])).get()) _txn(r),
  ];

  /// Posted transactions, in creation order.
  Future<List<LedgerTxn>> posted() async => [
    for (final r
        in await (_db.select(_db.txns)
              ..where((t) => t.state.equals(TxnState.posted.name))
              ..orderBy([(t) => OrderingTerm(expression: t.n)]))
            .get())
      _txn(r),
  ];

  Future<LedgerTxn?> txn(String id) async {
    final r = await (_db.select(_db.txns)..where((t) => t.id.equals(id))).getSingleOrNull();
    return r == null ? null : _txn(r);
  }

  /// All evidence, removed included, in creation order.
  Future<List<Evidence>> evidence() async => [
    for (final r in await (_db.select(_db.evidenceRows)..orderBy([(e) => OrderingTerm(expression: e.id)])).get())
      _evidence(r),
  ];

  /// The live evidence of transaction [txnId] (the messages linked to it
  /// now), oldest message first. Reads only.
  Future<List<Evidence>> evidenceOf(String txnId) async => [
    for (final r
        in await (_db.select(_db.evidenceRows)
              ..where((e) => e.txnId.equals(txnId) & e.removedAt.isNull())
              ..orderBy([(e) => OrderingTerm.asc(e.occurredAt), (e) => OrderingTerm.asc(e.id)]))
            .get())
      _evidence(r),
  ];

  Future<List<Account>> accounts() async => [for (final r in await _db.select(_db.accounts).get()) _account(r)];

  /// Upcoming items. With [since], only those whose message time is at or
  /// after it (an item without a time always counts, as in [summary]), newest
  /// first.
  Future<List<UpcomingItem>> upcoming({DateTime? since}) async {
    final q = _db.select(_db.upcomingItems);
    if (since != null) {
      q
        ..where((u) => u.occurredAt.isNull() | u.occurredAt.isBiggerOrEqualValue(since.millisecondsSinceEpoch))
        ..orderBy([(u) => OrderingTerm.desc(u.occurredAt)]);
    }
    return [
      for (final r in await q.get())
        UpcomingItem(
          messageId: r.messageId,
          amountMinor: r.amountMinor,
          occurredAt: _time(r.occurredAt),
          counterparty: r.counterparty,
          institutionId: r.institutionId,
        ),
    ];
  }

  /// Posted transactions whose time is in [[since], [until]) (either bound
  /// optional), newest first, each with its account and the readers of its
  /// live evidence. Reads only.
  Future<List<PostedTxn>> postedBetween({DateTime? since, DateTime? until}) async {
    final q = _db.select(_db.txns)..where((t) => t.state.equals(TxnState.posted.name));
    if (since != null) q.where((t) => t.occurredAt.isBiggerOrEqualValue(since.millisecondsSinceEpoch));
    if (until != null) q.where((t) => t.occurredAt.isSmallerThanValue(until.millisecondsSinceEpoch));
    q.orderBy([(t) => OrderingTerm.desc(t.occurredAt), (t) => OrderingTerm.desc(t.n)]);
    final rows = await q.get();
    if (rows.isEmpty) return const [];
    final ids = {for (final r in rows) r.id};
    final readers = <String, Set<String>>{};
    final merchants = <String, (int, String)>{};
    final categories = <String, (int, String)>{};
    final entryOf = <int, String>{};
    final mandates = <String>{};
    final cashOut = <String>{};
    final loans = <String>{};
    final transferWorded = <String>{};
    final cardPayments = <String, CardPayment>{};
    final rails = <String, PayRail>{};
    final messageBacked = <String>{};
    for (final e in await (_db.select(
      _db.evidenceRows,
    )..where((e) => e.txnId.isIn(ids) & e.removedAt.isNull())).get()) {
      (readers[e.txnId] ??= {}).add(e.reader);
      if (e.source != MessageSource.statement.name) messageBacked.add(e.txnId);
      if (manualEntryId(e.messageId) case final id?) entryOf[id] = e.txnId;
      // One decode per reading (PERF-1): the display names and the marks.
      final facts = _EvidenceFacts.of(e.observation);
      final (m, c) = (facts.merchant, facts.category);
      final rank = _readerRank(e.reader);
      if (m != null && (merchants[e.txnId]?.$1 ?? -2) < rank) merchants[e.txnId] = (rank, m);
      if (c != null && (categories[e.txnId]?.$1 ?? -2) < rank) categories[e.txnId] = (rank, c);
      if (facts.mandate) mandates.add(e.txnId);
      if (facts.cash) cashOut.add(e.txnId);
      if (facts.loan) loans.add(e.txnId);
      if (facts.transferWording) transferWorded.add(e.txnId);
      if (facts.rail case final r?) {
        // UPI over another rail over a bank account (the enum's order).
        if (rails[e.txnId] == null || r.index < rails[e.txnId]!.index) rails[e.txnId] = r;
      }
      if (facts.cardPayment case final c?) {
        // A reading that names the card wins over one that does not.
        if (cardPayments[e.txnId]?.card == null) cardPayments[e.txnId] = c;
      }
    }
    final accountIds = {for (final r in rows) ?r.accountId};
    final accounts = {
      if (accountIds.isNotEmpty)
        for (final a in await (_db.select(_db.accounts)..where((a) => a.id.isIn(accountIds))).get()) a.id: _account(a),
    };
    final manual = {
      if (entryOf.isNotEmpty)
        for (final m in await (_db.select(_db.manualEntries)..where((m) => m.id.isIn(entryOf.keys))).get())
          entryOf[m.id]!: _manual(m),
    };
    return [
      for (final r in rows)
        PostedTxn(
          txn: _txn(r),
          account: accounts[r.accountId],
          readers: (readers[r.id]?.toList() ?? <String>[])..sort(),
          merchant: merchants[r.id]?.$2,
          category: categories[r.id]?.$2,
          manual: manual[r.id],
          mandate: mandates.contains(r.id),
          cardPayment: cardPayments[r.id],
          rail: rails[r.id],
          statementOnly: readers.containsKey(r.id) && !messageBacked.contains(r.id),
          cashWithdrawal: cashOut.contains(r.id),
          loanPayment: loans.contains(r.id),
          transferWording: transferWorded.contains(r.id),
        ),
    ];
  }

  /// The card bills messages gave (T11: readings with a bill), whose message
  /// time is at or after [since] (one without a time always counts), newest
  /// first; a message the user said is not a payment is left out. Reads the
  /// stored reading's bill with JSON1; no schema change.
  Future<List<CardBillRecord>> cardBills({DateTime? since}) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM observations o WHERE json_extract(o.json, \'\$.bill\') IS NOT NULL '
          "AND o.message_id NOT IN (SELECT message_id FROM user_decisions WHERE decision = 'notPayment') "
          '${since == null ? '' : 'AND (o.occurred_at IS NULL OR o.occurred_at >= ?1) '}'
          'ORDER BY o.occurred_at DESC, o.message_id DESC',
          variables: [if (since != null) Variable.withInt(since.millisecondsSinceEpoch)],
          readsFrom: {_db.observations, _db.userDecisions},
        )
        .get();
    return [
      for (final r in rows.map((r) => _db.observations.map(r.data)))
        if (_billOf(r.json) case final bill?)
          CardBillRecord(
            messageId: r.messageId,
            bill: bill,
            institutionId: _institutionOf(r.json),
            occurredAt: _time(r.occurredAt),
          ),
    ];
  }

  /// The merchant suggestion of each of [messageIds]' stored readings that
  /// has one (for display: Upcoming names). Reads only.
  Future<Map<String, String>> merchantSuggestions(Iterable<String> messageIds) async {
    final ids = messageIds.toSet();
    if (ids.isEmpty) return const {};
    return {
      for (final r in await (_db.select(_db.observations)..where((o) => o.messageId.isIn(ids))).get())
        if (_displayOf(r.json).$1 case final m?) r.messageId: m,
    };
  }

  /// Messages waiting for review whose time is at or after [since] (one
  /// without a time always counts, as in [summary]), newest first.
  Future<List<ObservationRecord>> inReview({DateTime? since}) async {
    final q = _db.select(_db.observations)..where((o) => o.decision.equals('review'));
    if (since != null) {
      q.where((o) => o.occurredAt.isNull() | o.occurredAt.isBiggerOrEqualValue(since.millisecondsSinceEpoch));
    }
    q.orderBy([(o) => OrderingTerm.desc(o.occurredAt), (o) => OrderingTerm.desc(o.messageId)]);
    return [for (final r in await q.get()) _record(r)];
  }

  /// Readings held for a person: `needsReview` readings (the model or the
  /// parser could not confirm them), which the ledger skipped, whose time is
  /// at or after [since] (one without a time always counts), newest first.
  /// Messages the user settled are left out (their decision stands; "Not a
  /// payment" is listed by [decided]). Reads the stored reading's status
  /// with JSON1; no schema change.
  Future<List<ObservationRecord>> heldForReview({DateTime? since}) async {
    final rows = await _db
        .customSelect(
          "SELECT * FROM observations o WHERE o.decision = 'skip' "
          "AND json_extract(o.json, '\$.status') = 'needsReview' "
          'AND o.message_id NOT IN (SELECT message_id FROM user_decisions) '
          '${since == null ? '' : 'AND (o.occurred_at IS NULL OR o.occurred_at >= ?1) '}'
          'ORDER BY o.occurred_at DESC, o.message_id DESC',
          variables: [if (since != null) Variable.withInt(since.millisecondsSinceEpoch)],
          readsFrom: {_db.observations, _db.userDecisions},
        )
        .get();
    return [for (final r in rows) _record(_db.observations.map(r.data))];
  }

  /// Posted transactions with [amountMinor] and [direction] whose time is in
  /// [from]..[to] (inclusive), oldest first: what a held message may be the
  /// same as. Reads only.
  Future<List<LedgerTxn>> postedMatching({
    required int amountMinor,
    required Direction direction,
    required DateTime from,
    required DateTime to,
  }) async => [
    for (final r
        in await (_db.select(_db.txns)
              ..where(
                (t) =>
                    t.state.equals(TxnState.posted.name) &
                    t.amountMinor.equals(amountMinor) &
                    t.direction.equals(direction.name) &
                    t.occurredAt.isBetweenValues(from.millisecondsSinceEpoch, to.millisecondsSinceEpoch),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.occurredAt), (t) => OrderingTerm.asc(t.n)]))
            .get())
      _txn(r),
  ];

  /// Messages waiting for review, by message id.
  Future<Map<String, Review>> reviews() async => {
    for (final r in await (_db.select(_db.observations)..where((o) => o.decision.equals('review'))).get())
      r.messageId: Review(_candidates(r.candidates), r.reason ?? ''),
  };

  /// What the user decided [messageId] is, if they settled it.
  Future<UserDecision?> userDecision(String messageId) async {
    final r = await (_db.select(_db.userDecisions)..where((d) => d.messageId.equals(messageId))).getSingleOrNull();
    return r == null ? null : UserDecision.of(r.decision, r.txnId);
  }

  /// The user's decisions about [messageIds] (those settled), by message id.
  Future<Map<String, UserDecision>> userDecisionsOf(Iterable<String> messageIds) async {
    final ids = messageIds.toSet();
    if (ids.isEmpty) return const {};
    return {
      for (final r in await (_db.select(_db.userDecisions)..where((d) => d.messageId.isIn(ids))).get())
        if (UserDecision.of(r.decision, r.txnId) case final d?) r.messageId: d,
    };
  }

  /// Messages the user settled whose time is at or after [since] (one
  /// without a time always counts), with their stored reading, newest first.
  Future<List<DecidedRecord>> decided({DateTime? since}) async {
    final q = _db.select(_db.userDecisions).join([
      innerJoin(_db.observations, _db.observations.messageId.equalsExp(_db.userDecisions.messageId)),
    ]);
    if (since != null) {
      q.where(
        _db.observations.occurredAt.isNull() |
            _db.observations.occurredAt.isBiggerOrEqualValue(since.millisecondsSinceEpoch),
      );
    }
    q.orderBy([OrderingTerm.desc(_db.observations.occurredAt), OrderingTerm.desc(_db.observations.messageId)]);
    final out = <DecidedRecord>[];
    for (final row in await q.get()) {
      final u = row.readTable(_db.userDecisions);
      final d = UserDecision.of(u.decision, u.txnId);
      if (d == null) continue;
      out.add(
        DecidedRecord(
          record: _record(row.readTable(_db.observations)),
          decision: d,
          decidedAt: DateTime.fromMillisecondsSinceEpoch(u.decidedAt, isUtc: true),
        ),
      );
    }
    return out;
  }

  /// The stored reading of [messageId], if it was ever recorded.
  Future<ObservationRecord?> observation(String messageId) async {
    final r = await (_db.select(_db.observations)..where((o) => o.messageId.equals(messageId))).getSingleOrNull();
    return r == null ? null : _record(r);
  }

  /// Counts for the home screen. With [since] (the user's "track from" date),
  /// only transactions, reviews and upcoming items whose time is at or after
  /// it count; older rows stay stored and are ignored.
  Future<LedgerSummary> summary({DateTime? since}) async {
    final from = since?.millisecondsSinceEpoch;
    final t = from == null ? '' : 'AND t.occurred_at >= ?1';
    // A review or upcoming item without a time (none today: every reading
    // carries its message's time) always counts.
    final o = from == null ? '' : 'AND (occurred_at IS NULL OR occurred_at >= ?1)';
    final row = await _db
        .customSelect(
          '''
      SELECT
        (SELECT count(*) FROM txns t WHERE t.state = 'posted' $t) AS posted,
        (SELECT count(*) FROM txns t WHERE t.state = 'posted' AND t.verified $t) AS verified,
        (SELECT count(DISTINCT e.message_id) FROM evidence e JOIN txns t ON t.id = e.txn_id
           WHERE e.removed_at IS NULL AND t.state = 'posted' AND e.message_id NOT LIKE 'manual:%' $t) AS linked,
        (SELECT count(*) FROM observations WHERE decision = 'review' $o) AS review,
        (SELECT count(*) FROM upcoming WHERE 1 $o) AS upcoming
    ''',
          variables: [if (from != null) Variable.withInt(from)],
        )
        .getSingle();
    return LedgerSummary(
      posted: row.read<int>('posted'),
      verified: row.read<int>('verified'),
      linkedMessages: row.read<int>('linked'),
      review: row.read<int>('review'),
      upcoming: row.read<int>('upcoming'),
    );
  }

  // --- Payments entered by hand ---------------------------------------------

  /// Stores a payment the user entered by hand and records it in the ledger
  /// as the message `manual:<id>` (one database transaction). It is decided
  /// like any message: posted as its own transaction, or, when a recorded
  /// payment may already be it, left in review for the user. Throws
  /// [ArgumentError] for an amount not above zero or an unknown account.
  Future<ManualSaved> addManual(ManualInput input) => _saveManual(null, input: input);

  /// Changes entry [id] to [input]. While it is the only evidence of its
  /// transaction the transaction keeps its id. Throws [StateError] when there
  /// is no such entry or it is deleted.
  Future<ManualSaved> editManual(int id, ManualInput input) => _saveManual(id, input: input);

  /// Deletes entry [id]: a revision, not a drop. The row stays (marked
  /// deleted), its reading becomes "no payment", so its transaction is
  /// voided (or keeps only its messages). [restoreManual] undoes it.
  Future<ManualSaved> deleteManual(int id) => _saveManual(id, deleted: true);

  /// Undoes [deleteManual]. The entry is decided again (a new transaction id
  /// when it posts); a split or a category chosen for the transaction it had
  /// moves to the new one.
  Future<ManualSaved> restoreManual(int id) => _saveManual(id, deleted: false);

  Future<ManualSaved> _saveManual(int? id, {ManualInput? input, bool? deleted}) => _db.transaction(() async {
    await _writeLock();
    final now = _clock();
    final ms = now.millisecondsSinceEpoch;
    if (input != null) await _checkManual(input);
    final ManualEntryRow before;
    // The payment the entry is on before this write, and its note: the
    // note the entry sheet showed (F5).
    String? beforePayment;
    String? shownNote;
    if (id == null) {
      final i = input!;
      cleanPaymentNote(i.note);
      final newId = await _db
          .into(_db.manualEntries)
          .insert(
            ManualEntriesCompanion.insert(
              amountMinor: i.amountMinor,
              direction: i.direction.name,
              payee: Value(_blankNull(i.payee)),
              occurredAt: i.occurredAt.millisecondsSinceEpoch,
              accountId: Value(i.accountId),
              note: Value(_blankNull(i.note)),
              createdAt: ms,
              updatedAt: ms,
            ),
          );
      before = (await (_db.select(_db.manualEntries)..where((m) => m.id.equals(newId))).getSingle());
    } else {
      final found = await (_db.select(_db.manualEntries)..where((m) => m.id.equals(id))).getSingleOrNull();
      if (found == null) throw StateError('no such entry');
      if (input != null && found.deletedAt != null) throw StateError('the entry is deleted');
      before = found;
      beforePayment = (await observation(manualMessageId(id)))?.txnId;
      if (beforePayment != null) shownNote = await paymentNote(beforePayment);
      // A new or changed note is at most the limit; one kept as stored
      // (from before F5, or joined) may be longer.
      if (input != null) cleanPaymentNote(input.note, current: shownNote ?? found.note);
      await (_db.update(_db.manualEntries)..where((m) => m.id.equals(id))).write(
        ManualEntriesCompanion(
          updatedAt: Value(ms),
          deletedAt: deleted == null ? const Value.absent() : Value(deleted ? ms : null),
          amountMinor: input == null ? const Value.absent() : Value(input.amountMinor),
          direction: input == null ? const Value.absent() : Value(input.direction.name),
          payee: input == null ? const Value.absent() : Value(_blankNull(input.payee)),
          occurredAt: input == null ? const Value.absent() : Value(input.occurredAt.millisecondsSinceEpoch),
          accountId: input == null ? const Value.absent() : Value(input.accountId),
          // The note is the payment's (F5): written below, never over a
          // note waiting on the entry.
        ),
      );
    }
    // Undo of a delete puts back the attachments the delete took off (they
    // then follow the entry to its new transaction, [_carryOver]).
    if (deleted == false && before.deletedAt != null && before.txnId != null) {
      await _reviveAttachments(before.txnId!, before.deletedAt!);
    }
    final entryId = before.id;
    var entry = _manual(await (_db.select(_db.manualEntries)..where((m) => m.id.equals(entryId))).getSingle());
    final messageId = entry.messageId;
    final o = await _manualReading(entry);
    await _db.into(_db.observations).insertOnConflictUpdate(_observationRow(messageId, o, now, decision: 'pending'));
    final d = await _decideAndApply(messageId, o, now, (mem) => mem.record(messageId, o, reader: manualReader));
    final txnId = await _followEntry(entryId);
    // An edit's note is the payment's note (F5): on the payment it was
    // on, it replaces the note the sheet showed (blank clears it).
    // Otherwise (it moved, or has no payment now) a changed note joins
    // what is there, so no note the sheet did not show is lost.
    if (id != null && input != null) {
      final typed = _blankNull(input.note)?.trim();
      if (txnId != null && txnId == beforePayment) {
        await _setNote(txnId, typed);
      } else if (typed != null && typed != shownNote) {
        final waiting = (await (_db.select(_db.manualEntries)..where((m) => m.id.equals(entryId))).getSingle()).note;
        await (_db.update(_db.manualEntries)..where((m) => m.id.equals(entryId))).write(
          ManualEntriesCompanion(note: Value(joinNotes(waiting, typed))),
        );
        if (txnId != null) await _settleEntryNote(entryId, txnId);
      }
    }
    // A payment deleted takes its attachments off with it (kept for the
    // grace period, so Undo brings them back); one a message still backs
    // keeps them.
    if (deleted == true && before.deletedAt == null && before.txnId != null) {
      if ((await txn(before.txnId!))?.state == TxnState.void_) await _releaseAttachments(before.txnId!, ms);
    }
    entry = _manual(await (_db.select(_db.manualEntries)..where((m) => m.id.equals(entryId))).getSingle());
    if (input?.category case final category?) {
      if (input!.categoryPayee case final payee?) {
        // The newer choice, for the payee, shows: this payment's own goes.
        await _setPayeeCategory(payee, category, [messageId, ?txnId == null ? null : txnCategoryKey(txnId)]);
      } else {
        await _choose(messageId, category);
      }
    }
    // An edit keeps its transaction whatever changed: say when a payment
    // like it is already recorded (it may be counted twice).
    final lookalikes = <String>[];
    if (id != null && input != null && txnId != null && input.accountId != cashAccountId) {
      for (final t in await postedMatching(
        amountMinor: input.amountMinor,
        direction: input.direction,
        from: input.occurredAt.subtract(manualWindow),
        to: input.occurredAt.add(manualWindow),
      )) {
        if (t.id != txnId) lookalikes.add(t.id);
      }
    }
    return ManualSaved(entry: entry, decision: d, txnId: txnId, lookalikes: lookalikes);
  });

  /// Keeps entry [entryId]'s last transaction current, and when it is now
  /// linked to another transaction while the old one is void (undo of a
  /// delete, "Same as" after one), moves what the user hung on the old one
  /// (split, category) to it. Returns the transaction it is linked to now.
  Future<String?> _followEntry(int entryId) async {
    final row = await (_db.select(_db.manualEntries)..where((m) => m.id.equals(entryId))).getSingleOrNull();
    if (row == null) return null;
    final txnId = (await observation(manualMessageId(entryId)))?.txnId;
    final old = row.txnId;
    if (txnId != null && old != null && old != txnId && (await txn(old))?.state == TxnState.void_) {
      await _carryOver(old, txnId);
    }
    if (txnId != null && txnId != old) {
      await (_db.update(
        _db.manualEntries,
      )..where((m) => m.id.equals(entryId))).write(ManualEntriesCompanion(txnId: Value(txnId)));
    }
    // A note given while the entry had no payment becomes its payment's (F5).
    if (txnId != null) await _settleEntryNote(entryId, txnId);
    return txnId;
  }

  Future<void> _checkManual(ManualInput i) async {
    if (i.amountMinor <= 0) throw ArgumentError.value(i.amountMinor, 'amountMinor', 'must be above zero');
    final a = i.accountId;
    if (a == null || a == cashAccountId) return;
    final found = await (_db.select(_db.accounts)..where((r) => r.id.equals(a))).getSingleOrNull();
    if (found == null) throw ArgumentError.value(a, 'accountId', 'unknown account');
  }

  /// The ledger reading of [e]: its account's mask and institution, cash's
  /// institution, or none.
  Future<Observation> _manualReading(ManualEntry e) async {
    String? last4;
    String? institution;
    if (e.accountId == cashAccountId) {
      institution = cashInstitutionId;
    } else if (e.accountId case final id?) {
      final a = await (_db.select(_db.accounts)..where((r) => r.id.equals(id))).getSingleOrNull();
      last4 = a?.mask;
      institution = a?.institutionId;
    }
    return manualReading(
      amountMinor: e.amountMinor,
      direction: e.direction,
      at: e.occurredAt,
      payee: e.payee,
      accountLast4: last4,
      institutionId: institution,
      withdrawn: e.deleted,
    );
  }

  /// Moves the split and the category chosen for transaction [from] to [to],
  /// unless [to] has its own, and its attachments and note (F5).
  Future<void> _carryOver(String from, String to) async {
    await _moveAttachments(from, to);
    await _moveNote(from, to);
    final theirs = await (_db.select(_db.splits)..where((r) => r.txnId.equals(to))).getSingleOrNull();
    if (theirs == null) {
      await (_db.update(_db.splits)..where((r) => r.txnId.equals(from))).write(SplitsCompanion(txnId: Value(to)));
    }
    final choice = await (_db.select(
      _db.categoryChoices,
    )..where((r) => r.key.equals(txnCategoryKey(from)))).getSingleOrNull();
    if (choice != null) {
      await _db
          .into(_db.categoryChoices)
          .insert(
            CategoryChoicesCompanion.insert(
              key: txnCategoryKey(to),
              category: choice.category,
              updatedAt: choice.updatedAt,
            ),
            mode: InsertMode.insertOrIgnore,
          );
      await (_db.delete(_db.categoryChoices)..where((r) => r.key.equals(txnCategoryKey(from)))).go();
    }
  }

  /// Attachments (receipts) of [from] move to [to], after [to]'s own,
  /// taken-off ones too (their grace runs on); one already on [to] stays as
  /// it is. With [addedBy], only those added by then (milliseconds).
  Future<void> _moveAttachments(String from, String to, {int? addedBy}) async {
    final when = addedBy == null ? '' : ' AND added_at <= ?';
    await _db.customStatement(
      'INSERT OR IGNORE INTO attachments (txn_id, blob_hash, position, added_at, removed_at) '
      'SELECT ?, blob_hash, position + (SELECT coalesce(max(position) + 1, 0) FROM attachments WHERE txn_id = ?), '
      'added_at, removed_at FROM attachments WHERE txn_id = ?$when',
      [to, to, from, ?addedBy],
    );
    await _db.customStatement('DELETE FROM attachments WHERE txn_id = ?$when', [from, ?addedBy]);
  }

  /// Message [messageId] is now on payment [live]: a void payment it was
  /// the **last** to leave (its evidence there has the latest removal of
  /// all that payment's evidence) gives [live] the receipts added to it
  /// before it left. A payment still posted keeps its own; one a message
  /// left long before another (which then voided it) is that other's.
  Future<void> _followMessage(String messageId, String live) async {
    final rows = await _db.customSelect(
      'SELECT e.txn_id AS txn_id, max(e.removed_at) AS left_at, '
      '(SELECT max(o.removed_at) FROM evidence o WHERE o.txn_id = e.txn_id) AS last_left '
      'FROM evidence e WHERE e.message_id = ? AND e.txn_id != ? AND e.removed_at IS NOT NULL '
      'AND (EXISTS (SELECT 1 FROM attachments a WHERE a.txn_id = e.txn_id) '
      'OR EXISTS (SELECT 1 FROM own_moves m WHERE m.debit_txn_id = e.txn_id OR m.credit_txn_id = e.txn_id) '
      'OR EXISTS (SELECT 1 FROM payment_notes n WHERE n.txn_id = e.txn_id)) '
      'GROUP BY e.txn_id',
      variables: [Variable.withString(messageId), Variable.withString(live)],
      readsFrom: {_db.evidenceRows, _db.attachments, _db.ownMoves, _db.paymentNotes},
    ).get();
    for (final r in rows) {
      final old = r.read<String>('txn_id');
      final leftAt = r.read<int>('left_at');
      if (leftAt != r.read<int?>('last_left')) continue;
      // Still backed by another message: not left at all.
      final backed = await _db.customSelect(
        'SELECT 1 FROM evidence WHERE txn_id = ? AND removed_at IS NULL LIMIT 1',
        variables: [Variable.withString(old)],
        readsFrom: {_db.evidenceRows},
      ).getSingleOrNull();
      if (backed != null) continue;
      if ((await txn(old))?.state != TxnState.void_) continue;
      await _moveAttachments(old, live, addedBy: leftAt);
      // The owner's word on a move follows the payment too (F4h review M2),
      // and the owner's note (F5).
      await _moveOwnMoves(old, live);
      await _moveNote(old, live);
    }
  }

  /// Entry [id], deleted or not.
  Future<ManualEntry?> manualEntry(int id) async {
    final r = await (_db.select(_db.manualEntries)..where((m) => m.id.equals(id))).getSingleOrNull();
    return r == null ? null : _manual(r);
  }

  // --- Categories the user chose for one payment ------------------------

  /// The categories the user chose for single payments, by key (the app's:
  /// `txn:<id>`, or a hand entry's message id for one entered without a
  /// payee). Choices for a payee are payee memory's ([payeeProfiles]); the
  /// payee keys this table held up to schema 4 are not read.
  Future<Map<String, String>> categoryChoices() async => {
    for (final r in await _db.select(_db.categoryChoices).get())
      if (!r.key.startsWith('payee:')) r.key: r.category,
  };

  /// Remembers [category] for the payment [key] (null forgets it: undo).
  /// Throws [ArgumentError] for a payee key: those go to payee memory
  /// ([setPayeeCategory]).
  Future<void> chooseCategory(String key, String? category) => _db.transaction(() async {
    await _writeLock();
    await _choose(key, category);
  });

  Future<void> _choose(String key, String? category) async {
    if (key.startsWith('payee:')) throw ArgumentError.value(key, 'key', 'a payee choice goes to payee memory');
    if (category == null) {
      await (_db.delete(_db.categoryChoices)..where((r) => r.key.equals(key))).go();
    } else {
      await _db
          .into(_db.categoryChoices)
          .insertOnConflictUpdate(
            CategoryChoicesCompanion.insert(key: key, category: category, updatedAt: _clock().millisecondsSinceEpoch),
          );
    }
  }

  /// Forgets every choice of [category] (a category the owner removed or
  /// hid): the single payments' and the payees', in one transaction, so
  /// those payments show the app's pick again. Returns what
  /// [undoForgetCategory] needs.
  Future<CategoryForgotten> forgetCategory(String category) => _db.transaction(() async {
    await _writeLock();
    final payments = {
      for (final r in await (_db.select(_db.categoryChoices)..where((r) => r.category.equals(category))).get())
        if (!r.key.startsWith('payee:')) r.key: r.category,
    };
    for (final key in payments.keys) {
      await _choose(key, null);
    }
    final rows = await (_db.select(_db.payeeProfiles)..where((r) => r.category.equals(category))).get();
    final now = _clock().millisecondsSinceEpoch;
    for (final r in rows) {
      await (_db.update(_db.payeeProfiles)
            ..where((p) => p.direction.equals(r.direction) & p.payeeKey.equals(r.payeeKey)))
          .write(PayeeProfilesCompanion(category: const Value(null), categoryAt: const Value(null), updatedAt: Value(now)));
    }
    return CategoryForgotten(category, payments, [
      for (final r in rows) (direction: r.direction, key: r.payeeKey, at: r.categoryAt),
    ]);
  });

  /// Puts back what [forgetCategory] took away, in one transaction. A
  /// payee that has chosen another category since keeps that one.
  Future<void> undoForgetCategory(CategoryForgotten f) => _db.transaction(() async {
    await _writeLock();
    for (final MapEntry(:key, :value) in f.payments.entries) {
      final row = await (_db.select(_db.categoryChoices)..where((r) => r.key.equals(key))).getSingleOrNull();
      if (row == null) await _choose(key, value);
    }
    final now = _clock().millisecondsSinceEpoch;
    for (final p in f.payees) {
      await (_db.update(_db.payeeProfiles)
            ..where((r) => r.direction.equals(p.direction) & r.payeeKey.equals(p.key) & r.category.isNull()))
          .write(PayeeProfilesCompanion(category: Value(f.category), categoryAt: Value(p.at), updatedAt: Value(now)));
    }
  });

  // --- Payee memory (foundation F2): what the user chose per payee ---------

  /// The profile of [payee]: the one stored under its name key, else one in
  /// its direction seen with its raw key (the display name changed; the most
  /// recently updated wins, ties by key). Null when the user chose nothing.
  Future<PayeeRecord?> payeeProfile(PayeeKey payee) async => (await payeeProfiles([payee]))[payee];

  /// [payeeProfile] for each of [payees] (one read), only those found.
  Future<Map<PayeeKey, PayeeRecord>> payeeProfiles(Iterable<PayeeKey> payees) async {
    final all = await allPayeeProfiles();
    return {
      for (final p in payees)
        if (_find(all, p) case final r?) p: r,
    };
  }

  /// Every stored profile, by direction then key.
  Future<List<PayeeRecord>> allPayeeProfiles() async {
    final raws = <(String, String), Set<String>>{};
    for (final r in await _db.select(_db.payeeRawKeys).get()) {
      (raws[(r.direction, r.payeeKey)] ??= {}).add(r.rawKey);
    }
    final rows = await (_db.select(
      _db.payeeProfiles,
    )..orderBy([(r) => OrderingTerm.asc(r.direction), (r) => OrderingTerm.asc(r.payeeKey)])).get();
    return [for (final r in rows) _payee(r, raws[(r.direction, r.payeeKey)] ?? const {})];
  }

  /// Notes the raw keys of [payees] on the profiles stored under their names
  /// (a profile moved from schema 4 has none; one seen in a new message form
  /// gains it), so a later change of display name still finds them. Writes
  /// only what is missing (none: no write); one database transaction.
  Future<void> notePayeeRawKeys(Iterable<PayeeKey> payees) async {
    final missing = <PayeeKey>{};
    final all = await allPayeeProfiles();
    final byName = {for (final p in all) (p.direction, p.key): p};
    for (final p in payees) {
      final raw = p.raw;
      final found = byName[(p.direction, p.name)];
      if (raw != null && found != null && !found.rawKeys.contains(raw)) missing.add(p);
    }
    if (missing.isEmpty) return;
    await _db.transaction(() async {
      await _writeLock();
      final now = _clock().millisecondsSinceEpoch;
      for (final p in missing) {
        await _addRaw(p, now);
      }
    });
  }

  /// The user's category for every payment with [payee] in its direction
  /// (`Category.name`); null forgets it. Chosen on a payment, [payments] are
  /// that payment's own choice keys (`txn:<id>`, a hand entry's message id):
  /// they are cleared in the same transaction, so the newer choice shows.
  /// Returns what [undoPayeeCategory] needs.
  Future<PayeeCategoryChange> setPayeeCategory(
    PayeeKey payee,
    String? category, {
    Iterable<String> payments = const [],
  }) => _db.transaction(() async {
    await _writeLock();
    return _setPayeeCategory(payee, category, payments);
  });

  /// Undoes [change]: the payee's category as it was, and the payment
  /// choices it cleared, in one transaction.
  Future<void> undoPayeeCategory(PayeeCategoryChange change) => _db.transaction(() async {
    await _writeLock();
    await _payeeUpdate(change.payee, _categoryChange(change.before));
    for (final MapEntry(:key, value: c) in change.payments.entries) {
      await _choose(key, c);
    }
  });

  Future<PayeeCategoryChange> _setPayeeCategory(PayeeKey payee, String? category, Iterable<String> payments) async {
    final before = _find(await allPayeeProfiles(), payee)?.category;
    final cleared = <String, String>{};
    for (final key in payments.toSet()) {
      final row = await (_db.select(_db.categoryChoices)..where((r) => r.key.equals(key))).getSingleOrNull();
      if (row == null) continue;
      cleared[key] = row.category;
      await _choose(key, null);
    }
    await _payeeUpdate(payee, _categoryChange(category));
    return PayeeCategoryChange(payee, before, cleared);
  }

  static PayeeProfilesCompanion Function(int now) _categoryChange(String? category) =>
      (now) => PayeeProfilesCompanion(category: Value(category), categoryAt: Value(category == null ? null : now));

  /// An amount the user chose or confirmed as usual for [payee] (above zero);
  /// null forgets it. Throws [ArgumentError] for an amount not above zero.
  Future<void> setPayeeUsualAmount(PayeeKey payee, int? amountMinor) {
    if (amountMinor != null && amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must be above zero');
    }
    return _payeeWrite(payee, (_) => PayeeProfilesCompanion(usualMinor: Value(amountMinor)));
  }

  /// A name the user gave [payee] (blank or null forgets it).
  Future<void> setPayeeDisplayName(PayeeKey payee, String? name) =>
      _payeeWrite(payee, (_) => PayeeProfilesCompanion(displayName: Value(_blankNull(name))));

  /// Notes that the user was asked to pick [payee]'s category now (ask once).
  Future<void> markPayeeAsked(PayeeKey payee) =>
      _payeeWrite(payee, (now) => PayeeProfilesCompanion(askedCategoryAt: Value(now)));

  /// Whether the unusual-charge [reason] (`AnomalyReason.name`) is fine for
  /// [payee] ("This is fine"), or another flag by name is set
  /// (`notSubscription`); false takes it back. [amountMinor] (not below
  /// zero) is kept with it: the amount the user accepted (T17); a flag set
  /// again without one drops the old amount. Throws [ArgumentError] for a
  /// negative amount.
  Future<void> setPayeeFine(PayeeKey payee, String reason, {required bool fine, int? amountMinor}) {
    if (amountMinor != null && amountMinor < 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must not be negative');
    }
    return _payeeWrite(
      payee,
      (_) => const PayeeProfilesCompanion(),
      fine: (old) {
        final m = {...old};
        if (fine) {
          m[reason] = (_clock().toUtc(), amountMinor);
        } else {
          m.remove(reason);
        }
        return m;
      },
    );
  }

  /// One write to [payee]'s profile, in one database transaction.
  Future<void> _payeeWrite(
    PayeeKey payee,
    PayeeProfilesCompanion Function(int now) change, {
    _FineChange? fine,
  }) => _db.transaction(() async {
    await _writeLock();
    await _payeeUpdate(payee, change, fine: fine);
  });

  /// [_payeeWrite] inside the caller's database transaction: the row under
  /// [payee]'s name key, else a new one. A new row starts from the profile
  /// found by its raw key, if any (the display name changed: the choices
  /// carry over), which stays as it was: another payee may still show that
  /// way (a raw counterparty is not always one payee). [payee]'s raw key is
  /// added to the row's.
  Future<void> _payeeUpdate(
    PayeeKey payee,
    PayeeProfilesCompanion Function(int now) change, {
    _FineChange? fine,
  }) async {
    final now = _clock().millisecondsSinceEpoch;
    final direction = payee.direction.name;
    final found = _find(await allPayeeProfiles(), payee);
    var c = change(now).copyWith(updatedAt: Value(now));
    if (fine != null) {
      final m = fine({
        for (final MapEntry(:key, :value) in (found?.fine ?? const <String, DateTime>{}).entries)
          key: (value, found?.fineAmounts[key]),
      });
      c = c.copyWith(fine: Value(m.isEmpty ? null : jsonEncode({for (final e in m.entries) e.key: _fineJson(e.value)})));
    }
    if (found == null || found.key != payee.name) {
      final seed = found == null
          ? const PayeeProfilesCompanion()
          : (await (_db.select(
              _db.payeeProfiles,
            )..where((r) => r.direction.equals(direction) & r.payeeKey.equals(found.key))).getSingle()).toCompanion(
              false,
            );
      await _db
          .into(_db.payeeProfiles)
          .insert(
            _merge(seed, c).copyWith(direction: Value(direction), payeeKey: Value(payee.name), createdAt: Value(now)),
          );
    } else {
      await (_db.update(
        _db.payeeProfiles,
      )..where((r) => r.direction.equals(direction) & r.payeeKey.equals(payee.name))).write(c);
    }
    await _addRaw(payee, now);
  }

  Future<void> _addRaw(PayeeKey payee, int now) async {
    final raw = payee.raw;
    if (raw == null) return;
    await _db
        .into(_db.payeeRawKeys)
        .insert(
          PayeeRawKeysCompanion.insert(
            direction: payee.direction.name,
            payeeKey: payee.name,
            rawKey: raw,
            addedAt: now,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  /// [base] with the values present in [over].
  static PayeeProfilesCompanion _merge(PayeeProfilesCompanion base, PayeeProfilesCompanion over) {
    Value<T> pick<T>(Value<T> a, Value<T> b) => b.present ? b : a;
    return PayeeProfilesCompanion(
      direction: pick(base.direction, over.direction),
      payeeKey: pick(base.payeeKey, over.payeeKey),
      category: pick(base.category, over.category),
      categoryAt: pick(base.categoryAt, over.categoryAt),
      usualMinor: pick(base.usualMinor, over.usualMinor),
      displayName: pick(base.displayName, over.displayName),
      askedCategoryAt: pick(base.askedCategoryAt, over.askedCategoryAt),
      fine: pick(base.fine, over.fine),
      createdAt: pick(base.createdAt, over.createdAt),
      updatedAt: pick(base.updatedAt, over.updatedAt),
    );
  }

  /// The profile of [payee] among [all]: by name key, else by one of its
  /// raw keys (newest first, ties by key) when no profile has the name key.
  static PayeeRecord? _find(List<PayeeRecord> all, PayeeKey payee) {
    PayeeRecord? byRaw;
    for (final r in all) {
      if (r.direction != payee.direction) continue;
      if (r.key == payee.name) return r;
      if (payee.raw != null && r.rawKeys.contains(payee.raw)) {
        if (byRaw == null ||
            r.updatedAt.isAfter(byRaw.updatedAt) ||
            (r.updatedAt == byRaw.updatedAt && r.key.compareTo(byRaw.key) < 0)) {
          byRaw = r;
        }
      }
    }
    return byRaw;
  }

  // --- People (foundation F7: the one way to read and write people; no
  // record or reconcile pass touches them) -----------------------------------

  /// Everyone the user has split a payment with or added, by name, with
  /// their phone and UPI ids.
  Future<List<Person>> people() async {
    final rows = await (_db.select(_db.people)..orderBy([(p) => OrderingTerm.asc(p.nameKey)])).get();
    final vpas = await _vpasOf(null);
    return [for (final r in rows) _person(r, vpas[r.id])];
  }

  /// The person with id [id], if any.
  Future<Person?> person(int id) async {
    final r = await (_db.select(_db.people)..where((p) => p.id.equals(id))).getSingleOrNull();
    return r == null ? null : _person(r, (await _vpasOf({id}))[id]);
  }

  /// The person named [name] (compared by `personKey`), remembered now if
  /// new. Throws [ArgumentError] when [name] is blank.
  Future<Person> personNamed(String name) => _db.transaction(() async {
    await _writeLock();
    return _named(name, _clock().millisecondsSinceEpoch);
  });

  /// The person with phone [rawPhone] (any way it is written:
  /// `normalisePhone`): the one already known by that number, else the one
  /// named [name] if they have no number yet (it is added), else someone new
  /// (named [name], or the number when it is blank). When [name] belongs to
  /// someone with another number, the new person's name is told apart by the
  /// number's last four digits ("Asha (…3210)"). A [rawPhone] that is not a
  /// phone number is dropped: the person named [name]. Throws
  /// [ArgumentError] when there is neither a number nor a name.
  Future<Person> personWithPhone(String rawPhone, {String? name}) => _db.transaction(() async {
    await _writeLock();
    final now = _clock().millisecondsSinceEpoch;
    final phone = normalisePhone(rawPhone);
    final given = cleanPersonName(name ?? '');
    if (phone == null) return _named(given, now);
    final known = await (_db.select(_db.people)..where((p) => p.phone.equals(phone))).getSingleOrNull();
    if (known != null) return (await person(known.id))!;
    final wanted = given.isEmpty ? phone : given;
    final named = await _rowNamed(wanted);
    if (named != null && named.phone == null) {
      await (_db.update(_db.people)..where((p) => p.id.equals(named.id))).write(PeopleCompanion(phone: Value(phone)));
      return (await person(named.id))!;
    }
    // Told apart from the one with that name, as they are written.
    final base = named?.name ?? wanted;
    var candidate = base;
    final last4 = phone.substring(phone.length - 4);
    for (var n = 1; await _rowNamed(candidate) != null; n++) {
      candidate = n == 1 ? '$base (…$last4)' : '$base (…$last4) $n';
    }
    final id = await _db
        .into(_db.people)
        .insert(
          PeopleCompanion.insert(name: candidate, nameKey: personKey(candidate), createdAt: now, phone: Value(phone)),
        );
    return (await person(id))!;
  });

  /// The person UPI id [rawVpa] belongs to (`personForVpa`: the one it is
  /// on, else the one whose phone it is named after; it is added to them),
  /// else the person named [name] (or the UPI id's name part when blank),
  /// remembered if new, with it added. Throws [ArgumentError] when [rawVpa]
  /// is not a UPI id.
  Future<Person> personWithVpa(String rawVpa, {String? name}) => _db.transaction(() async {
    await _writeLock();
    final vpa = _checkedVpa(rawVpa);
    final now = _clock().millisecondsSinceEpoch;
    final owner = personForVpa(vpa, await _handles());
    final id = owner ?? (await _named(cleanPersonName(name ?? '').isEmpty ? vpa.split('@').first : name!, now)).id;
    await _db
        .into(_db.personVpas)
        .insert(
          PersonVpasCompanion.insert(vpa: vpa, personId: id, addedAt: now),
          mode: InsertMode.insertOrIgnore,
        );
    return (await person(id))!;
  });

  /// Adds UPI id [rawVpa] to person [id] (moved from whoever had it: the
  /// user said whose it is). Throws [ArgumentError] when it is not a UPI id,
  /// [StateError] when there is no such person.
  Future<Person> addPersonVpa(int id, String rawVpa) => _db.transaction(() async {
    await _writeLock();
    final vpa = _checkedVpa(rawVpa);
    await _existing(id);
    await _db
        .into(_db.personVpas)
        .insertOnConflictUpdate(
          PersonVpasCompanion.insert(vpa: vpa, personId: id, addedAt: _clock().millisecondsSinceEpoch),
        );
    await (_db.delete(_db.personVpaRefusals)..where((r) => r.vpa.equals(vpa) & r.personId.equals(id))).go();
    return (await person(id))!;
  });

  /// Removes UPI id [vpa] from person [id] and remembers it is not theirs:
  /// VPA memory never adds it back by their phone (adding it by hand does).
  /// Throws [StateError] when there is no such person.
  Future<Person> removePersonVpa(int id, String vpa) => _db.transaction(() async {
    await _writeLock();
    await _existing(id);
    final v = normaliseVpa(vpa) ?? vpa.trim().toLowerCase();
    await (_db.delete(_db.personVpas)..where((r) => r.vpa.equals(v) & r.personId.equals(id))).go();
    await _db
        .into(_db.personVpaRefusals)
        .insertOnConflictUpdate(
          PersonVpaRefusalsCompanion.insert(vpa: v, personId: id, refusedAt: _clock().millisecondsSinceEpoch),
        );
    return (await person(id))!;
  });

  /// Sets person [id]'s phone to [rawPhone] (any way it is written), or
  /// clears it (null or blank). The UPI ids named after their old number
  /// (`<number>@<handle>`, learned from it) go with it. Throws
  /// [ArgumentError] when [rawPhone] is not a phone number, [StateError]
  /// when there is no such person, and [PersonConflict] when someone else
  /// has that number (merge them instead).
  Future<Person> setPersonPhone(int id, String? rawPhone) => _db.transaction(() async {
    await _writeLock();
    final row = await _existing(id);
    String? phone;
    if (rawPhone != null && rawPhone.trim().isNotEmpty) {
      final p = normalisePhone(rawPhone) ?? (throw ArgumentError.value(rawPhone, 'phone', 'not a phone number'));
      final other = await (_db.select(_db.people)..where((r) => r.phone.equals(p))).getSingleOrNull();
      if (other != null && other.id != id) throw const PersonConflict(PersonConflictKind.numberTaken);
      phone = p;
    }
    if (phone == row.phone) return (await person(id))!;
    if (row.phone case final old?) {
      if (indianNationalNumber(old) case final number?) {
        await (_db.delete(_db.personVpas)..where((r) => r.personId.equals(id) & r.vpa.like('$number@%'))).go();
      }
    }
    await (_db.update(_db.people)..where((p) => p.id.equals(id))).write(PeopleCompanion(phone: Value(phone)));
    return (await person(id))!;
  });

  /// Renames person [id] (their splits follow: they hang off the id).
  /// Throws [ArgumentError] when [name] is blank, [StateError] when there is
  /// no such person, and [PersonConflict] when someone else has that name
  /// (merge them instead).
  Future<Person> renamePerson(int id, String name) => _db.transaction(() async {
    await _writeLock();
    await _existing(id);
    final clean = _checkedName(name);
    final other = await _rowNamed(clean);
    if (other != null && other.id != id) throw const PersonConflict(PersonConflictKind.nameTaken);
    await (_db.update(
      _db.people,
    )..where((p) => p.id.equals(id))).write(PeopleCompanion(name: Value(clean), nameKey: Value(personKey(clean))));
    return (await person(id))!;
  });

  /// Merges person [from] into [into] (one person entered twice): [from]'s
  /// parts of splits, UPI ids, phone (when [into] has none), the entries
  /// they paid and their groups move to [into], and [from] is forgotten.
  /// Where both have a part of one split, the parts are added up exactly
  /// (paise, what was paid of each, and shares; an equal split becomes a
  /// split by amounts, since the parts are no longer equal), so every split
  /// still adds up to its payment; the sum is settled when what was paid
  /// covers it (T14: a settled part and an open one merge into a part paid
  /// in part, so nothing paid is hidden or reopened). Throws [StateError]
  /// when either is missing or they are the same.
  Future<Person> mergePeople(int from, {required int into}) => _db.transaction(() async {
    await _writeLock();
    if (from == into) throw StateError('a person cannot be merged into themselves');
    final a = await _existing(from);
    final b = await _existing(into);
    final now = _clock().millisecondsSinceEpoch;
    final theirs = await (_db.select(_db.splitShares)..where((r) => r.personId.equals(from))).get();
    for (final x in theirs) {
      final mine = await (_db.select(
        _db.splitShares,
      )..where((r) => r.splitId.equals(x.splitId) & r.personId.equals(into))).getSingleOrNull();
      if (mine == null) {
        await (_db.update(_db.splitShares)..where((r) => r.splitId.equals(x.splitId) & r.personId.equals(from))).write(
          SplitSharesCompanion(personId: Value(into)),
        );
        continue;
      }
      final amount = mine.amountMinor + x.amountMinor;
      final paid = mine.paidMinor + x.paidMinor;
      final stamps = [?x.settledAt, ?mine.settledAt]..sort();
      await (_db.update(_db.splitShares)..where((r) => r.splitId.equals(x.splitId) & r.personId.equals(into))).write(
        SplitSharesCompanion(
          amountMinor: Value(amount),
          paidMinor: Value(paid),
          weight: Value(mine.weight == null || x.weight == null ? null : mine.weight! + x.weight!),
          // Settled when what was paid covers the sum: at the later of the
          // two settle times, or now when neither part was settled alone.
          settledAt: Value(paid >= amount ? (stamps.lastOrNull ?? now) : null),
        ),
      );
      await (_db.delete(_db.splitShares)..where((r) => r.splitId.equals(x.splitId) & r.personId.equals(from))).go();
      await (_db.update(_db.splits)..where((r) => r.id.equals(x.splitId) & r.method.equals(SplitMethod.equal.name)))
          .write(SplitsCompanion(method: Value(SplitMethod.amounts.name)));
    }
    await (_db.update(_db.splits)..where((r) => r.paidBy.equals(from))).write(SplitsCompanion(paidBy: Value(into)));
    await _db.customStatement(
      'INSERT OR IGNORE INTO group_members (group_id, person_id, added_at) '
      'SELECT group_id, ?, added_at FROM group_members WHERE person_id = ?',
      [into, from],
    );
    await (_db.delete(_db.groupMembers)..where((r) => r.personId.equals(from))).go();
    await (_db.update(
      _db.personVpas,
    )..where((r) => r.personId.equals(from))).write(PersonVpasCompanion(personId: Value(into)));
    await _db.customStatement(
      'INSERT OR IGNORE INTO person_vpa_refusals (vpa, person_id, refused_at) '
      'SELECT vpa, ?, refused_at FROM person_vpa_refusals WHERE person_id = ?',
      [into, from],
    );
    await (_db.delete(_db.personVpaRefusals)..where((r) => r.personId.equals(from))).go();
    await (_db.delete(_db.people)..where((p) => p.id.equals(from))).go();
    if (b.phone == null && a.phone != null) {
      await (_db.update(_db.people)..where((p) => p.id.equals(into))).write(PeopleCompanion(phone: Value(a.phone)));
    }
    return (await person(into))!;
  });

  /// The person UPI id [vpa] belongs to (`personForVpa`), if any. Reads
  /// only: VPA memory ([rememberVpas]) adds it to them.
  Future<Person?> personOfVpa(String vpa) async => switch (personForVpa(vpa, await _handles())) {
    final id? => person(id),
    null => null,
  };

  /// VPA memory: adds each UPI id in [counterparties] (payments'
  /// counterparty texts) that belongs to a person by phone
  /// (`vpasToRemember`) to them. Writes only what is missing (none: no
  /// write); returns how many were added.
  Future<int> rememberVpas(Iterable<String> counterparties) async {
    final texts = counterparties.toList();
    if (vpasToRemember(texts, await _handles()).isEmpty) return 0;
    return _db.transaction(() async {
      await _writeLock();
      final add = vpasToRemember(texts, await _handles());
      final now = _clock().millisecondsSinceEpoch;
      for (final MapEntry(key: vpa, value: id) in add.entries) {
        await _db
            .into(_db.personVpas)
            .insert(
              PersonVpasCompanion.insert(vpa: vpa, personId: id, addedAt: now),
              mode: InsertMode.insertOrIgnore,
            );
      }
      return add.length;
    });
  }

  /// Finds or remembers the person named [name] (in a write transaction).
  Future<Person> _named(String name, int now) async {
    final clean = _checkedName(name);
    final found = await _rowNamed(clean);
    if (found != null) return (await person(found.id))!;
    final id = await _db
        .into(_db.people)
        .insert(PeopleCompanion.insert(name: clean, nameKey: personKey(clean), createdAt: now));
    return (await person(id))!;
  }

  Future<PersonRow?> _rowNamed(String name) =>
      (_db.select(_db.people)..where((p) => p.nameKey.equals(personKey(name)))).getSingleOrNull();

  Future<PersonRow> _existing(int id) async =>
      await (_db.select(_db.people)..where((p) => p.id.equals(id))).getSingleOrNull() ??
      (throw StateError('no such person'));

  static String _checkedName(String name) {
    final clean = cleanPersonName(name);
    if (clean.isEmpty) throw ArgumentError.value(name, 'name', 'blank');
    return clean;
  }

  static String _checkedVpa(String raw) => normaliseVpa(raw) ?? (throw ArgumentError.value(raw, 'vpa', 'not a UPI id'));

  /// UPI ids by person, of [ids] (null: everyone).
  Future<Map<int, Set<String>>> _vpasOf(Set<int>? ids) async {
    final q = _db.select(_db.personVpas);
    if (ids != null) q.where((r) => r.personId.isIn(ids));
    final out = <int, Set<String>>{};
    for (final r in await q.get()) {
      (out[r.personId] ??= {}).add(r.vpa);
    }
    return out;
  }

  Future<List<PersonHandles>> _handles() async {
    final vpas = await _vpasOf(null);
    final refused = <int, Set<String>>{};
    for (final r in await _db.select(_db.personVpaRefusals).get()) {
      (refused[r.personId] ??= {}).add(r.vpa);
    }
    return [
      for (final r in await (_db.select(_db.people)..orderBy([(p) => OrderingTerm.asc(p.id)])).get())
        PersonHandles(r.id, phone: r.phone, vpas: vpas[r.id] ?? const {}, notTheirs: refused[r.id] ?? const {}),
    ];
  }

  static Person _person(PersonRow r, Set<String>? vpas) =>
      Person(id: r.id, name: r.name, phone: r.phone, vpas: vpas ?? const {});

  // --- Splits (the user's own records; no record or reconcile pass touches
  // them) ------------------------------------------------------------------

  /// Splits the posted transaction [txnId]: [yourMinor] is yours, [shares]
  /// the others' parts ([yourWeight] and the shares' weights for
  /// [SplitMethod.shares]). One database transaction: new names are
  /// remembered as people, and an existing split of the transaction is
  /// replaced; a share keeps what was paid of it (capped at its new amount),
  /// settled when that covers it. [groupId] is the group it is in (null:
  /// none). Throws [StateError] when the transaction is not posted or the
  /// group does not exist, [GroupConflict] when the group is archived (and
  /// the split was not in it already), and [InvalidSplit] when the parts do
  /// not add up to its amount exactly, a part is negative, or a name is
  /// blank or given twice.
  Future<StoredSplit> saveSplit(
    String txnId, {
    required SplitMethod method,
    required int yourMinor,
    int? yourWeight,
    required List<ShareInput> shares,
    int? groupId,
  }) => _db.transaction(() async {
    await _writeLock();
    final t = await txn(txnId);
    if (t == null || t.state != TxnState.posted) throw StateError('only a posted payment can be split');
    final old = await (_db.select(_db.splits)..where((r) => r.txnId.equals(txnId))).getSingleOrNull();
    if (groupId != null && groupId != old?.groupId) await _openGroup(groupId);
    final now = _clock().millisecondsSinceEpoch;
    final personIds = await _sharePeople(shares, now);
    checkSplit(t.amountMinor, SplitParts(yourMinor, [for (final s in shares) s.amountMinor]));
    await _writeSplit(
      old,
      SplitsCompanion(
        txnId: Value(txnId),
        totalMinor: Value(t.amountMinor),
        direction: Value(t.direction.name),
        method: Value(method.name),
        yourMinor: Value(yourMinor),
        yourWeight: Value(method == SplitMethod.shares ? yourWeight : null),
        groupId: Value(groupId),
        updatedAt: Value(now),
      ),
      method,
      shares,
      personIds,
    );
    return (await split(txnId))!;
  });

  /// Each share's person: by id when remembered, else by name (remembered
  /// now when new). Throws [InvalidSplit] when a name is blank or someone
  /// is given twice.
  Future<List<int>> _sharePeople(List<ShareInput> shares, int now) async {
    final byId = <int?>[
      for (final s in shares) s.personId != null && await person(s.personId!) != null ? s.personId : null,
    ];
    final keys = <String>{};
    for (final (i, s) in shares.indexed) {
      if (byId[i] != null) continue;
      final k = personKey(s.name);
      if (k.isEmpty) throw const InvalidSplit('a name is blank');
      if (!keys.add(k)) throw const InvalidSplit('a person is named twice');
    }
    final ids = [for (final (i, s) in shares.indexed) byId[i] ?? (await _named(s.name, now)).id];
    if (ids.toSet().length != ids.length) throw const InvalidSplit('a person is named twice');
    return ids;
  }

  /// Writes split [row] (a new one when [old] is null, else over it) and
  /// its shares; a share keeps what was paid of it, capped at its new
  /// amount, settled when that covers it. The split's row id.
  Future<int> _writeSplit(
    SplitRow? old,
    SplitsCompanion row,
    SplitMethod method,
    List<ShareInput> shares,
    List<int> personIds,
  ) async {
    final int splitId;
    var kept = <int, SplitShareRow>{};
    if (old == null) {
      splitId = await _db.into(_db.splits).insert(row.copyWith(createdAt: row.updatedAt));
    } else {
      splitId = old.id;
      kept = {
        for (final r in await (_db.select(_db.splitShares)..where((r) => r.splitId.equals(splitId))).get())
          r.personId: r,
      };
      await (_db.update(_db.splits)..where((r) => r.id.equals(splitId))).write(row);
      await (_db.delete(_db.splitShares)..where((r) => r.splitId.equals(splitId))).go();
    }
    for (final (i, s) in shares.indexed) {
      final before = kept[personIds[i]];
      await _db
          .into(_db.splitShares)
          .insert(
            SplitSharesCompanion.insert(
              splitId: splitId,
              personId: personIds[i],
              position: i,
              amountMinor: s.amountMinor,
              weight: Value(method == SplitMethod.shares ? s.weight : null),
              paidMinor: Value(
                before == null ? 0 : (before.paidMinor > s.amountMinor ? s.amountMinor : before.paidMinor),
              ),
              settledAt: Value(
                before != null && before.paidMinor >= s.amountMinor
                    ? before.settledAt ?? _clock().millisecondsSinceEpoch
                    : null,
              ),
            ),
          );
    }
    return splitId;
  }

  /// Removes the split of [txnId] (its people stay remembered). False when
  /// there was none; [StateError] for a group entry (see
  /// [deleteGroupEntry]).
  Future<bool> deleteSplit(String txnId) => _db.transaction(() async {
    await _writeLock();
    final old = await (_db.select(_db.splits)..where((r) => r.txnId.equals(txnId))).getSingleOrNull();
    if (old == null) return false;
    // A group entry is deleteGroupEntry's (it is no split of a payment).
    if (old.kind != null) throw StateError('a group entry, not a split');
    await (_db.delete(_db.splitShares)..where((r) => r.splitId.equals(old.id))).go();
    await (_db.delete(_db.splits)..where((r) => r.id.equals(old.id))).go();
    return true;
  });

  /// Marks [personId]'s share of the split of [txnId] paid back in full
  /// ([settled]: paid is its amount), or open again (paid 0). Throws
  /// [StateError] when there is no such share.
  Future<void> settleShare(String txnId, int personId, {required bool settled}) => _db.transaction(() async {
    await _writeLock();
    final row = await _share(txnId, personId);
    await _writePaid(row, settled ? row.amountMinor : 0);
  });

  /// Adds [deltaMinor] (negative: takes off) to what was paid of
  /// [personId]'s share of the split of [txnId], kept between 0 and its
  /// amount; settled when it covers it. With [expectedPaid], only when what
  /// was paid is still that (else [SharePaid.changed] is false and nothing is
  /// written): a part payment applied once, however often it is retried.
  /// When this settles it, its settle time is [at] (default now): a caller
  /// can tell afterwards that its own write settled it. Throws
  /// [StateError] when there is no such share.
  Future<SharePaid> payShare(String txnId, int personId, int deltaMinor, {int? expectedPaid, DateTime? at}) =>
      _db.transaction(() async {
        await _writeLock();
        final row = await _share(txnId, personId);
        if (expectedPaid != null && row.paidMinor != expectedPaid) {
          return SharePaid(appliedMinor: 0, paidMinor: row.paidMinor, changed: false, settledAt: _time(row.settledAt));
        }
        final target = (row.paidMinor + deltaMinor).clamp(0, row.amountMinor);
        final settledAt = await _writePaid(row, target, at: at);
        return SharePaid(appliedMinor: target - row.paidMinor, paidMinor: target, settledAt: _time(settledAt));
      });

  Future<SplitShareRow> _share(String txnId, int personId) async {
    final split = await (_db.select(_db.splits)..where((r) => r.txnId.equals(txnId))).getSingleOrNull();
    final row = split == null
        ? null
        : await (_db.select(
            _db.splitShares,
          )..where((r) => r.splitId.equals(split.id) & r.personId.equals(personId))).getSingleOrNull();
    return row ?? (throw StateError('no such share'));
  }

  /// Writes [paid] on [row]: settled (keeping an earlier settle time, else
  /// [at] or now) when it covers the amount, open otherwise. The settle
  /// time written.
  Future<int?> _writePaid(SplitShareRow row, int paid, {DateTime? at}) async {
    final settledAt = paid >= row.amountMinor ? row.settledAt ?? (at ?? _clock()).millisecondsSinceEpoch : null;
    await (_db.update(_db.splitShares)..where((r) => r.splitId.equals(row.splitId) & r.personId.equals(row.personId)))
        .write(SplitSharesCompanion(paidMinor: Value(paid), settledAt: Value(settledAt)));
    return settledAt;
  }

  /// The split of [txnId], if it is split.
  Future<StoredSplit?> split(String txnId) async {
    final r = await (_db.select(_db.splits)..where((s) => s.txnId.equals(txnId))).getSingleOrNull();
    if (r == null) return null;
    return (await _splitsOf([r])).single;
  }

  /// Every stored split of a ledger payment, newest first (whatever its
  /// transaction's state: a voided or missing one is the caller's to show,
  /// never dropped here). Group entries outside the ledger are
  /// [groupEntries].
  Future<List<StoredSplit>> splits() async => _splitsOf(
    await (_db.select(_db.splits)
          ..where((s) => s.kind.isNull())
          ..orderBy([(s) => OrderingTerm.desc(s.createdAt), (s) => OrderingTerm.desc(s.id)]))
        .get(),
  );

  Future<List<StoredSplit>> _splitsOf(List<SplitRow> rows) async {
    if (rows.isEmpty) return const [];
    final ids = {for (final r in rows) r.id};
    final q =
        _db.select(_db.splitShares).join([innerJoin(_db.people, _db.people.id.equalsExp(_db.splitShares.personId))])
          ..where(_db.splitShares.splitId.isIn(ids))
          ..orderBy([OrderingTerm.asc(_db.splitShares.position)]);
    final joined = await q.get();
    final payers = {for (final r in rows) ?r.paidBy};
    final vpas = await _vpasOf({for (final j in joined) j.readTable(_db.people).id, ...payers});
    final paidBy = {
      for (final p in await (_db.select(_db.people)..where((p) => p.id.isIn(payers))).get())
        p.id: _person(p, vpas[p.id]),
    };
    final shares = <int, List<StoredShare>>{};
    for (final j in joined) {
      final s = j.readTable(_db.splitShares);
      final p = j.readTable(_db.people);
      (shares[s.splitId] ??= []).add(
        StoredShare(
          person: _person(p, vpas[p.id]),
          amountMinor: s.amountMinor,
          weight: s.weight,
          settledAt: _time(s.settledAt),
          paidMinor: s.paidMinor,
        ),
      );
    }
    return [
      for (final r in rows)
        StoredSplit(
          txnId: r.txnId,
          totalMinor: r.totalMinor,
          direction: Direction.values.byName(r.direction),
          method: SplitMethod.values.byName(r.method),
          yourMinor: r.yourMinor,
          yourWeight: r.yourWeight,
          shares: shares[r.id] ?? const [],
          createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt, isUtc: true),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt, isUtc: true),
          groupId: r.groupId,
          paidBy: paidBy[r.paidBy],
          kind: r.kind == null ? null : EntryKind.values.asNameMap()[r.kind],
          title: r.title,
          occurredAt: _time(r.occurredAt),
        ),
    ];
  }

  // --- Groups and trips (T14; the owner is in every group) ----------------

  /// Every group with its members, newest first.
  Future<List<StoredGroup>> groups() async => _groupsOf(
    await (_db.select(
      _db.splitGroups,
    )..orderBy([(g) => OrderingTerm.desc(g.createdAt), (g) => OrderingTerm.desc(g.id)])).get(),
  );

  /// Group [id], if there is one.
  Future<StoredGroup?> group(int id) async {
    final r = await (_db.select(_db.splitGroups)..where((g) => g.id.equals(id))).getSingleOrNull();
    return r == null ? null : (await _groupsOf([r])).single;
  }

  /// Makes a group named [name] (trimmed; 1 to 60 characters) with
  /// [members] (person ids), from [startsOn] to [endsOn] when given (local
  /// days). Throws [ArgumentError] for a bad name or dates (the end before
  /// the start), [StateError] when a member does not exist.
  Future<StoredGroup> createGroup(
    String name, {
    DateTime? startsOn,
    DateTime? endsOn,
    Iterable<int> members = const [],
  }) => _db.transaction(() async {
    await _writeLock();
    final now = _clock().millisecondsSinceEpoch;
    final id = await _db
        .into(_db.splitGroups)
        .insert(
          SplitGroupsCompanion.insert(
            name: _groupName(name),
            startsOn: Value(_day(startsOn)),
            endsOn: Value(_day(endsOn, after: startsOn)),
            createdAt: now,
            updatedAt: now,
          ),
        );
    for (final m in members) {
      await _addMember(id, m, now);
    }
    return (await group(id))!;
  });

  /// Renames group [id] and sets its dates (null: none). Throws as
  /// [createGroup], and [StateError] when there is no such group.
  Future<StoredGroup> updateGroup(int id, {required String name, DateTime? startsOn, DateTime? endsOn}) =>
      _db.transaction(() async {
        await _writeLock();
        await _groupRow(id);
        await (_db.update(_db.splitGroups)..where((g) => g.id.equals(id))).write(
          SplitGroupsCompanion(
            name: Value(_groupName(name)),
            startsOn: Value(_day(startsOn)),
            endsOn: Value(_day(endsOn, after: startsOn)),
            updatedAt: Value(_clock().millisecondsSinceEpoch),
          ),
        );
        return (await group(id))!;
      });

  /// Adds person [personId] to group [id] (nothing when they are in it).
  Future<StoredGroup> addGroupMember(int id, int personId) => _db.transaction(() async {
    await _writeLock();
    await _groupRow(id);
    await _addMember(id, personId, _clock().millisecondsSinceEpoch);
    return (await group(id))!;
  });

  /// Takes person [personId] out of group [id]. Throws [GroupConflict]
  /// ([GroupConflictKind.memberHasEntries]) when they have a part of, or
  /// paid, one of its payments or entries: those stay theirs.
  Future<StoredGroup> removeGroupMember(int id, int personId) => _db.transaction(() async {
    await _writeLock();
    await _groupRow(id);
    final rows = await (_db.select(_db.splits)..where((r) => r.groupId.equals(id))).get();
    final ids = [for (final r in rows) r.id];
    final hasPart =
        ids.isNotEmpty &&
        (await (_db.select(_db.splitShares)
                  ..where((r) => r.splitId.isIn(ids) & r.personId.equals(personId))
                  ..limit(1))
                .get())
            .isNotEmpty;
    if (hasPart || rows.any((r) => r.paidBy == personId)) {
      throw const GroupConflict(GroupConflictKind.memberHasEntries);
    }
    await (_db.delete(_db.groupMembers)..where((r) => r.groupId.equals(id) & r.personId.equals(personId))).go();
    return (await group(id))!;
  });

  /// Archives group [id] ([archived]; settled and put away) or brings it
  /// back. Its payments and entries stay, counted as before.
  Future<StoredGroup> setGroupArchived(int id, {required bool archived}) => _db.transaction(() async {
    await _writeLock();
    final g = await _groupRow(id);
    final now = _clock().millisecondsSinceEpoch;
    await (_db.update(_db.splitGroups)..where((r) => r.id.equals(id))).write(
      SplitGroupsCompanion(archivedAt: Value(archived ? g.archivedAt ?? now : null), updatedAt: Value(now)),
    );
    return (await group(id))!;
  });

  /// Deletes group [id] and its members. Throws [GroupConflict]
  /// ([GroupConflictKind.notEmpty]) unless it has no payments or entries:
  /// what was split or settled is never dropped with a group.
  Future<void> deleteGroup(int id) => _db.transaction(() async {
    await _writeLock();
    await _groupRow(id);
    final any =
        await (_db.select(_db.splits)
              ..where((r) => r.groupId.equals(id))
              ..limit(1))
            .get();
    if (any.isNotEmpty) throw const GroupConflict(GroupConflictKind.notEmpty);
    await (_db.delete(_db.groupMembers)..where((r) => r.groupId.equals(id))).go();
    await (_db.delete(_db.splitGroups)..where((r) => r.id.equals(id))).go();
  });

  /// Adds the owner's posted payments [txnIds] to group [groupId] in one
  /// database transaction: a payment already split keeps its split (and
  /// joins the group); one not split is split equally between the owner and
  /// the group's members (the remainder paise are the owner's, `splitEqually`).
  /// A payment in the group already is left as it is. How many were added.
  /// Throws [StateError] for a payment not posted or no such group, and
  /// [GroupConflict] when one is in another group (nothing is added then),
  /// the group is archived, or it has no members to split with.
  Future<int> addToGroup(int groupId, Iterable<String> txnIds) => _db.transaction(() async {
    await _writeLock();
    await _openGroup(groupId);
    final members = [
      for (final m in await _membersOf({groupId})) m.personId,
    ];
    final now = _clock().millisecondsSinceEpoch;
    var added = 0;
    for (final id in {...txnIds}) {
      final t = await txn(id);
      if (t == null || t.state != TxnState.posted) throw StateError('only a posted payment can be added');
      final old = await (_db.select(_db.splits)..where((r) => r.txnId.equals(id))).getSingleOrNull();
      if (old?.groupId == groupId) continue;
      if (old != null) {
        if (old.groupId != null) throw const GroupConflict(GroupConflictKind.inAnotherGroup);
        await (_db.update(
          _db.splits,
        )..where((r) => r.id.equals(old.id))).write(SplitsCompanion(groupId: Value(groupId), updatedAt: Value(now)));
      } else {
        if (members.isEmpty) throw const GroupConflict(GroupConflictKind.noMembers);
        final parts = splitEqually(t.amountMinor, members.length);
        await _writeSplit(
          null,
          SplitsCompanion(
            txnId: Value(id),
            totalMinor: Value(t.amountMinor),
            direction: Value(t.direction.name),
            method: Value(SplitMethod.equal.name),
            yourMinor: Value(parts.yourMinor),
            groupId: Value(groupId),
            updatedAt: Value(now),
          ),
          SplitMethod.equal,
          [for (final (i, m) in members.indexed) ShareInput('', parts.othersMinor[i], personId: m)],
          members,
        );
      }
      added++;
    }
    return added;
  });

  /// Puts the split of [txnId] in group [groupId] (null: takes it out of
  /// its group; its split stays). Throws [StateError] when it is not split
  /// or there is no such group, [GroupConflict] when the group is archived.
  Future<void> moveSplitToGroup(String txnId, int? groupId) => _db.transaction(() async {
    await _writeLock();
    final old = await (_db.select(_db.splits)..where((r) => r.txnId.equals(txnId))).getSingleOrNull();
    if (old == null || old.kind != null) throw StateError('not the split of a payment');
    if (old.groupId == groupId) return;
    if (groupId != null) await _openGroup(groupId);
    await (_db.update(_db.splits)..where((r) => r.id.equals(old.id))).write(
      SplitsCompanion(groupId: Value(groupId), updatedAt: Value(_clock().millisecondsSinceEpoch)),
    );
  });

  /// Saves an expense a member paid for group [groupId] ([entryId]: edits
  /// that entry; else a new one). Never in the ledger, so never the owner's
  /// spend. What was paid of each share is kept (capped), as for a split.
  /// Throws [StateError] for no such group, entry or payer, [GroupConflict]
  /// when the group is archived or the payer or someone sharing it is no
  /// member ([GroupConflictKind.notMember]), [ArgumentError] for a blank
  /// title, and
  /// [InvalidSplit] when the parts do not add up exactly.
  Future<StoredSplit> saveExpense(int groupId, ExpenseInput input, {String? entryId}) => _db.transaction(() async {
    await _writeLock();
    final old = entryId == null ? null : await _entryRow(entryId, EntryKind.expense);
    if (old?.groupId != groupId) await _openGroup(groupId);
    if (await person(input.paidBy) == null) throw StateError('no such payer');
    final members = await _memberIds(groupId);
    if (!members.contains(input.paidBy)) throw const GroupConflict(GroupConflictKind.notMember);
    final title = input.title.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (title.isEmpty || title.length > 80)
      throw ArgumentError.value(input.title, 'title', 'must be 1 to 80 characters');
    final now = _clock().millisecondsSinceEpoch;
    final personIds = await _sharePeople(input.shares, now);
    if (!personIds.every(members.contains)) throw const GroupConflict(GroupConflictKind.notMember);
    checkSplit(input.totalMinor, SplitParts(input.yourMinor, [for (final s in input.shares) s.amountMinor]));
    final id = await _writeSplit(
      old,
      SplitsCompanion(
        txnId: Value(old?.txnId ?? '$groupEntryPrefix-new-$now'),
        totalMinor: Value(input.totalMinor),
        direction: Value(Direction.debit.name),
        method: Value(input.method.name),
        yourMinor: Value(input.yourMinor),
        yourWeight: Value(input.method == SplitMethod.shares ? input.yourWeight : null),
        groupId: Value(groupId),
        paidBy: Value(input.paidBy),
        kind: Value(EntryKind.expense.name),
        title: Value(title),
        occurredAt: Value(input.at.millisecondsSinceEpoch),
        updatedAt: Value(now),
      ),
      input.method,
      input.shares,
      personIds,
    );
    return _entryNamed(id);
  });

  /// Records that [from] paid [to] back [amountMinor] at [at] in group
  /// [groupId] (null: the owner), settling up outside the ledger ("Ravi
  /// paid Asha ₹300", "you paid Asha"); the plan counts it. With [entryId]
  /// (`entry:…`) the entry gets that id, and a second call with it returns
  /// the first entry (a retried write records once). Throws [ArgumentError]
  /// when the amount is not above 0 or both are the same, [StateError] for
  /// no such group or person, [GroupConflict] when the group is archived or
  /// either is no member.
  Future<StoredSplit> recordSettlement(
    int groupId, {
    required int? from,
    required int? to,
    required int amountMinor,
    required DateTime at,
    String? entryId,
  }) => _db.transaction(() async {
    await _writeLock();
    return _entryNamed(
      await _settlement(groupId, from: from, to: to, amountMinor: amountMinor, at: at, entryId: entryId),
    );
  });

  /// The row id of a new settle-up (or of the one already named [entryId]).
  Future<int> _settlement(
    int groupId, {
    required int? from,
    required int? to,
    required int amountMinor,
    required DateTime at,
    String? entryId,
  }) async {
    if (amountMinor <= 0) throw ArgumentError.value(amountMinor, 'amountMinor', 'must be above 0');
    if (from == to) throw ArgumentError('a person cannot pay themselves');
    if (entryId != null && !entryId.startsWith(groupEntryPrefix)) {
      throw ArgumentError.value(entryId, 'entryId', 'not an entry id');
    }
    if (entryId != null) {
      final had = await (_db.select(_db.splits)..where((r) => r.txnId.equals(entryId))).getSingleOrNull();
      if (had != null) {
        if (had.kind != EntryKind.settlement.name || had.groupId != groupId) throw StateError('another entry');
        return had.id;
      }
    }
    await _openGroup(groupId);
    final members = await _memberIds(groupId);
    for (final p in [?from, ?to]) {
      if (await person(p) == null) throw StateError('no such person');
      if (!members.contains(p)) throw const GroupConflict(GroupConflictKind.notMember);
    }
    final now = _clock().millisecondsSinceEpoch;
    return _writeSplit(
      null,
      SplitsCompanion(
        txnId: Value(entryId ?? '$groupEntryPrefix-new-$now'),
        totalMinor: Value(amountMinor),
        direction: Value(Direction.debit.name),
        method: Value(SplitMethod.amounts.name),
        yourMinor: Value(to == null ? amountMinor : 0),
        groupId: Value(groupId),
        paidBy: Value(from),
        kind: Value(EntryKind.settlement.name),
        occurredAt: Value(at.millisecondsSinceEpoch),
        updatedAt: Value(now),
      ),
      SplitMethod.amounts,
      [if (to != null) ShareInput('', amountMinor, personId: to)],
      [?to],
    );
  }

  /// Settles a line of group [groupId]'s plan in one transaction: pays
  /// [parts] (each only while what was paid of it is still what the caller
  /// read: a part changed meanwhile takes nothing), then records what of
  /// [amountMinor] they did not take as a settle-up from [from] to [to]
  /// (null: the owner). Either all of it is written or nothing (a failure
  /// rolls back). Throws as [recordSettlement]; [ArgumentError] when a part
  /// is not [from]'s share of a payment in the group, or they take more
  /// than [amountMinor].
  Future<GroupSettled> settleGroupLine(
    int groupId, {
    required int? from,
    required int? to,
    required int amountMinor,
    required DateTime at,
    List<ShareApply> parts = const [],
  }) => _db.transaction(() async {
    await _writeLock();
    if (amountMinor <= 0) throw ArgumentError.value(amountMinor, 'amountMinor', 'must be above 0');
    await _openGroup(groupId);
    if (parts.fold<int>(0, (a, p) => a + (p.deltaMinor > 0 ? p.deltaMinor : 0)) > amountMinor) {
      throw ArgumentError.value(parts, 'parts', 'more than the amount');
    }
    final applied = <ShareApplied>[];
    for (final p in parts) {
      final split = await (_db.select(_db.splits)..where((r) => r.txnId.equals(p.txnId))).getSingleOrNull();
      if (split == null || split.groupId != groupId || split.kind != null || p.personId != from || p.deltaMinor <= 0) {
        throw ArgumentError.value(p.txnId, 'parts', 'not their share of a payment in the group');
      }
      final row = await _share(p.txnId, p.personId);
      if (row.paidMinor != p.expectedPaid) continue;
      final target = (row.paidMinor + p.deltaMinor).clamp(0, row.amountMinor);
      if (target == row.paidMinor) continue;
      await _writePaid(row, target, at: at);
      applied.add(ShareApplied(p.txnId, p.personId, appliedMinor: target - row.paidMinor, paidAfter: target));
    }
    final rest = amountMinor - applied.fold<int>(0, (a, p) => a + p.appliedMinor);
    final entry = rest > 0
        ? await _entryNamed(await _settlement(groupId, from: from, to: to, amountMinor: rest, at: at))
        : null;
    return GroupSettled(parts: applied, entryId: entry?.txnId, entryMinor: rest);
  });

  /// Takes back what [settleGroupLine] wrote, in one transaction: each part
  /// only while what was paid of it is still what the settle left it at
  /// (else it is someone else's now and stays), and the settle-up entry.
  /// What was really taken back, in all (0: nothing).
  Future<int> undoGroupSettle(GroupSettled settled) => _db.transaction(() async {
    await _writeLock();
    var reverted = 0;
    for (final p in settled.parts) {
      final SplitShareRow row;
      try {
        row = await _share(p.txnId, p.personId);
      } on StateError {
        continue;
      }
      if (row.paidMinor != p.paidAfter) continue;
      final target = (row.paidMinor - p.appliedMinor).clamp(0, row.amountMinor).toInt();
      await _writePaid(row, target);
      reverted += row.paidMinor - target;
    }
    if (settled.entryId case final id?) {
      final old = await (_db.select(_db.splits)..where((r) => r.txnId.equals(id))).getSingleOrNull();
      if (old != null && old.kind == EntryKind.settlement.name) {
        reverted += old.totalMinor;
        await (_db.delete(_db.splitShares)..where((r) => r.splitId.equals(old.id))).go();
        await (_db.delete(_db.splits)..where((r) => r.id.equals(old.id))).go();
      }
    }
    return reverted;
  });

  Future<Set<int>> _memberIds(int groupId) async => {
    for (final m in await (_db.select(_db.groupMembers)..where((m) => m.groupId.equals(groupId))).get()) m.personId,
  };

  /// Deletes group entry [entryId] (an expense or a settle-up). False when
  /// there was none.
  Future<bool> deleteGroupEntry(String entryId) => _db.transaction(() async {
    await _writeLock();
    final old = await (_db.select(_db.splits)..where((r) => r.txnId.equals(entryId))).getSingleOrNull();
    if (old == null || old.kind == null) return false;
    await (_db.delete(_db.splitShares)..where((r) => r.splitId.equals(old.id))).go();
    await (_db.delete(_db.splits)..where((r) => r.id.equals(old.id))).go();
    return true;
  });

  /// Every group entry outside the ledger (expenses members paid,
  /// settle-ups), newest first.
  Future<List<StoredSplit>> groupEntries() async => _splitsOf(
    await (_db.select(_db.splits)
          ..where((s) => s.kind.isNotNull())
          ..orderBy([(s) => OrderingTerm.desc(s.occurredAt), (s) => OrderingTerm.desc(s.id)]))
        .get(),
  );

  /// A new entry's row [id] gets its id `entry:<id>`; the entry.
  Future<StoredSplit> _entryNamed(int id) async {
    final r = await (_db.select(_db.splits)..where((s) => s.id.equals(id))).getSingle();
    if (!r.txnId.startsWith('$groupEntryPrefix-new-')) return (await _splitsOf([r])).single;
    await (_db.update(
      _db.splits,
    )..where((s) => s.id.equals(id))).write(SplitsCompanion(txnId: Value('$groupEntryPrefix$id')));
    return (await split('$groupEntryPrefix$id'))!;
  }

  Future<SplitRow> _entryRow(String entryId, EntryKind kind) async {
    final r = await (_db.select(_db.splits)..where((s) => s.txnId.equals(entryId))).getSingleOrNull();
    return r != null && r.kind == kind.name ? r : throw StateError('no such entry');
  }

  Future<GroupRow> _groupRow(int id) async =>
      await (_db.select(_db.splitGroups)..where((g) => g.id.equals(id))).getSingleOrNull() ??
      (throw StateError('no such group'));

  /// Group [id], which must exist and not be archived.
  Future<GroupRow> _openGroup(int id) async {
    final g = await _groupRow(id);
    if (g.archivedAt != null) throw const GroupConflict(GroupConflictKind.archived);
    return g;
  }

  Future<void> _addMember(int groupId, int personId, int now) async {
    if (await person(personId) == null) throw StateError('no such person');
    await _db
        .into(_db.groupMembers)
        .insert(
          GroupMembersCompanion.insert(groupId: groupId, personId: personId, addedAt: now),
          mode: InsertMode.insertOrIgnore,
        );
  }

  Future<List<GroupMemberRow>> _membersOf(Set<int> groupIds) =>
      (_db.select(_db.groupMembers)
            ..where((m) => m.groupId.isIn(groupIds))
            ..orderBy([(m) => OrderingTerm.asc(m.addedAt), (m) => OrderingTerm.asc(m.personId)]))
          .get();

  Future<List<StoredGroup>> _groupsOf(List<GroupRow> rows) async {
    if (rows.isEmpty) return const [];
    final members = await _membersOf({for (final r in rows) r.id});
    final ids = {for (final m in members) m.personId};
    final vpas = await _vpasOf(ids);
    final people = {
      for (final p in await (_db.select(_db.people)..where((p) => p.id.isIn(ids))).get()) p.id: _person(p, vpas[p.id]),
    };
    return [
      for (final r in rows)
        StoredGroup(
          id: r.id,
          name: r.name,
          startsOn: r.startsOn == null ? null : DateTime.fromMillisecondsSinceEpoch(r.startsOn!),
          endsOn: r.endsOn == null ? null : DateTime.fromMillisecondsSinceEpoch(r.endsOn!),
          archivedAt: _time(r.archivedAt),
          members: [
            for (final m in members)
              if (m.groupId == r.id && people[m.personId] != null) people[m.personId]!,
          ],
          createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt, isUtc: true),
        ),
    ];
  }

  static String _groupName(String name) {
    final n = cleanPersonName(name);
    if (n.isEmpty || n.length > 60) throw ArgumentError.value(name, 'name', 'must be 1 to 60 characters');
    return n;
  }

  /// [d]'s local day (midnight) in epoch millis; [after]: the day it may
  /// not be before.
  static int? _day(DateTime? d, {DateTime? after}) {
    if (d == null) return null;
    final day = DateTime(d.year, d.month, d.day);
    if (after != null && day.isBefore(DateTime(after.year, after.month, after.day))) {
      throw ArgumentError.value(d, 'endsOn', 'must not be before the start');
    }
    return day.millisecondsSinceEpoch;
  }

  // --- Blobs and attachments (F8, T19) -------------------------------------

  /// Blob [hash]'s row, or null.
  Future<BlobRecord?> blob(String hash) async {
    final r = await (_db.select(_db.blobFiles)..where((b) => b.hash.equals(hash))).getSingleOrNull();
    return r == null ? null : _blob(r);
  }

  /// Every blob row (the clean-up's file sweep, the backup).
  Future<List<BlobRecord>> blobs() async => [
    for (final r in await (_db.select(_db.blobFiles)..orderBy([(b) => OrderingTerm(expression: b.hash)])).get())
      _blob(r),
  ];

  /// Stores [b]'s row unless one for its hash is there (another engine
  /// stored the same content first: its row, with its key, wins). The row
  /// stored now.
  Future<BlobRecord> addBlob(BlobRecord b) => _db.transaction(() async {
    await _db
        .into(_db.blobFiles)
        .insert(
          BlobFilesCompanion.insert(
            hash: b.hash,
            key: b.key,
            size: b.size,
            mime: b.mime,
            createdAt: b.createdAt.millisecondsSinceEpoch,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    return (await blob(b.hash))!;
  });

  /// Attaches blob [hash] to transaction [txnId] (last in its order), or
  /// puts it back when it was taken off; attached already: nothing changes.
  /// False when there is no such blob (the clean-up dropped it: store it
  /// again). Throws [PaymentGone] when [txnId] is missing or void. One
  /// database transaction.
  Future<bool> attach(String txnId, String hash) => _db.transaction(() async {
    await _writeLock();
    final payment = await txn(txnId);
    if (payment == null || payment.state == TxnState.void_) throw PaymentGone(txnId);
    if (await blob(hash) == null) return false;
    final now = _clock().millisecondsSinceEpoch;
    final found = await _attachment(txnId, hash);
    if (found != null) {
      if (found.removedAt != null) {
        await (_db.update(_db.attachments)..where((a) => a.txnId.equals(txnId) & a.blobHash.equals(hash))).write(
          AttachmentsCompanion(removedAt: const Value(null), position: Value(await _nextPosition(txnId))),
        );
      }
      return true;
    }
    await _db
        .into(_db.attachments)
        .insert(
          AttachmentsCompanion.insert(
            txnId: txnId,
            blobHash: hash,
            position: await _nextPosition(txnId),
            addedAt: now,
          ),
        );
    return true;
  });

  /// Takes blob [hash] off transaction [txnId] (kept for [blobGrace], so
  /// [undoDetach] puts it back). Null when it was not attached.
  Future<RemovedAttachment?> detach(String txnId, String hash) => _db.transaction(() async {
    await _writeLock();
    final found = await _attachment(txnId, hash);
    if (found == null || found.removedAt != null) return null;
    final now = _clock();
    await (_db.update(_db.attachments)..where((a) => a.txnId.equals(txnId) & a.blobHash.equals(hash))).write(
      AttachmentsCompanion(removedAt: Value(now.millisecondsSinceEpoch)),
    );
    return RemovedAttachment(txnId: txnId, hash: hash, removedAt: now);
  });

  /// Undoes [detach]: puts it back where it was, while it is still taken
  /// off by that removal and its blob is kept. False when that changed.
  Future<bool> undoDetach(RemovedAttachment removed) => _db.transaction(() async {
    await _writeLock();
    final found = await _attachment(removed.txnId, removed.hash);
    if (found?.removedAt != removed.removedAt.millisecondsSinceEpoch) return false;
    if (await blob(removed.hash) == null) return false;
    await (_db.update(
      _db.attachments,
    )..where((a) => a.txnId.equals(removed.txnId) & a.blobHash.equals(removed.hash))).write(
      const AttachmentsCompanion(removedAt: Value(null)),
    );
    return true;
  });

  /// What is attached to transaction [txnId], in order.
  Future<List<StoredAttachment>> attachmentsOf(String txnId) async => [
    for (final r in await _db.customSelect(
      'SELECT a.txn_id, a.blob_hash, a.position, a.added_at, b.mime, b.size FROM attachments a '
      'JOIN blob_files b ON b.hash = a.blob_hash WHERE a.txn_id = ? AND a.removed_at IS NULL '
      'ORDER BY a.position, a.added_at, a.blob_hash',
      variables: [Variable.withString(txnId)],
      readsFrom: {_db.attachments, _db.blobFiles},
    ).get())
      _attached(r),
  ];

  /// How many attachments each transaction has (only those with any).
  Future<Map<String, int>> attachmentCounts() async => {
    for (final r in await _db.customSelect(
      'SELECT txn_id, count(*) AS n FROM attachments WHERE removed_at IS NULL GROUP BY txn_id',
      readsFrom: {_db.attachments},
    ).get())
      r.read<String>('txn_id'): r.read<int>('n'),
  };

  /// The blobs payments use (a live attachment names them): how many and
  /// their bytes (a backup with receipts carries them).
  Future<({int count, int bytes})> usedBlobs() async {
    final r = await _db.customSelect(
      'SELECT count(*) AS n, coalesce(sum(size), 0) AS bytes FROM blob_files b WHERE EXISTS '
      '(SELECT 1 FROM attachments a WHERE a.blob_hash = b.hash AND a.removed_at IS NULL)',
      readsFrom: {_db.attachments, _db.blobFiles},
    ).getSingle();
    return (count: r.read<int>('n'), bytes: r.read<int>('bytes'));
  }

  /// Blobs no live attachment names, each with since when (its last
  /// removal, else when it was stored).
  Future<List<UnusedBlob>> unusedBlobs() async => [
    for (final r in await _db.customSelect(
      '$_unusedSql ORDER BY b.hash',
      readsFrom: {_db.attachments, _db.blobFiles},
    ).get())
      UnusedBlob(hash: r.read<String>('hash'), since: DateTime.fromMillisecondsSinceEpoch(r.read<int>('since'))),
  ];

  /// Drops the rows of blobs unused since before [before] (with the
  /// attachments taken off that name them), checking again in one
  /// database transaction; the caller then deletes their files. The rows
  /// dropped.
  Future<List<BlobRecord>> dropUnusedBlobs({required DateTime before}) => _db.transaction(() async {
    await _writeLock();
    final rows = await _db.customSelect(
      '$_unusedSql AND since < ? ORDER BY b.hash',
      variables: [Variable.withInt(before.millisecondsSinceEpoch)],
      readsFrom: {_db.attachments, _db.blobFiles},
    ).get();
    final dropped = <BlobRecord>[];
    for (final r in rows) {
      final hash = r.read<String>('hash');
      final b = await blob(hash);
      if (b == null) continue;
      await (_db.delete(_db.attachments)..where((a) => a.blobHash.equals(hash))).go();
      await (_db.delete(_db.blobFiles)..where((x) => x.hash.equals(hash))).go();
      dropped.add(b);
    }
    return dropped;
  });

  static const _unusedSql =
      'SELECT b.hash AS hash, max(b.created_at, coalesce((SELECT max(a.removed_at) FROM attachments a '
      'WHERE a.blob_hash = b.hash), 0)) AS since FROM blob_files b WHERE NOT EXISTS '
      '(SELECT 1 FROM attachments a WHERE a.blob_hash = b.hash AND a.removed_at IS NULL)';

  Future<AttachmentRow?> _attachment(String txnId, String hash) => (_db.select(
    _db.attachments,
  )..where((a) => a.txnId.equals(txnId) & a.blobHash.equals(hash))).getSingleOrNull();

  Future<int> _nextPosition(String txnId) async {
    final r = await _db.customSelect(
      'SELECT coalesce(max(position) + 1, 0) AS p FROM attachments WHERE txn_id = ? AND removed_at IS NULL',
      variables: [Variable.withString(txnId)],
      readsFrom: {_db.attachments},
    ).getSingle();
    return r.read<int>('p');
  }

  /// Takes every attachment off [txnId] at [ms] (its payment was deleted:
  /// [restoreManual] puts them back while the blobs are kept).
  Future<void> _releaseAttachments(String txnId, int ms) =>
      (_db.update(_db.attachments)..where((a) => a.txnId.equals(txnId) & a.removedAt.isNull())).write(
        AttachmentsCompanion(removedAt: Value(ms)),
      );

  /// Puts back the attachments [_releaseAttachments] took off [txnId] at [ms].
  Future<void> _reviveAttachments(String txnId, int ms) =>
      (_db.update(_db.attachments)..where((a) => a.txnId.equals(txnId) & a.removedAt.equals(ms))).write(
        const AttachmentsCompanion(removedAt: Value(null)),
      );

  static BlobRecord _blob(BlobFileRow r) => BlobRecord(
    hash: r.hash,
    key: r.key,
    size: r.size,
    mime: r.mime,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt),
  );

  static StoredAttachment _attached(QueryRow r) => StoredAttachment(
    txnId: r.read<String>('txn_id'),
    hash: r.read<String>('blob_hash'),
    mime: r.read<String>('mime'),
    size: r.read<int>('size'),
    position: r.read<int>('position'),
    addedAt: DateTime.fromMillisecondsSinceEpoch(r.read<int>('added_at')),
  );

  /// Takes the write lock before anything is read in this transaction (as
  /// [record] does with its first write): another engine's write is waited
  /// out with busy_timeout instead of failing a read-then-write upgrade.
  Future<void> _writeLock() => _db.customUpdate('UPDATE people SET id = id WHERE id < 0', updates: {_db.people});
}

ObservationRecord _record(ObservationRow r) => ObservationRecord(
  messageId: r.messageId,
  reader: r.reader,
  observation: Observation.fromJson(jsonDecode(r.json) as Map<String, Object?>),
  decision: r.decision,
  txnId: r.txnId,
  reason: r.reason,
  candidateTxnIds: _candidates(r.candidates),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt, isUtc: true),
);

List<String> _candidates(String? json) => json == null ? const [] : (jsonDecode(json) as List).cast<String>();

DateTime? _time(int? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

LedgerTxn _txn(TxnRow r) => LedgerTxn(
  id: r.id,
  amountMinor: r.amountMinor,
  currency: r.currency,
  direction: Direction.values.byName(r.direction),
  occurredAt: DateTime.fromMillisecondsSinceEpoch(r.occurredAt, isUtc: true),
  accountId: r.accountId,
  counterparty: r.counterparty,
  reference: r.reference,
  state: TxnState.values.byName(r.state),
  verified: r.verified,
);

Evidence _evidence(EvidenceRow r) => Evidence(
  messageId: r.messageId,
  source: MessageSource.values.byName(r.source),
  txnId: r.txnId,
  reader: r.reader,
  createdBy: EvidenceBy.values.byName(r.createdBy),
  removedAt: _time(r.removedAt),
  observation: Observation.fromJson(jsonDecode(r.observation) as Map<String, Object?>),
);

/// The category key of one transaction (`txn:<id>`); payee keys are the
/// app's.
String txnCategoryKey(String txnId) => 'txn:$txnId';

PayeeRecord _payee(PayeeProfileRow r, Set<String> rawKeys) => PayeeRecord(
  direction: Direction.values.byName(r.direction),
  key: r.payeeKey,
  rawKeys: rawKeys,
  category: r.category,
  categoryAt: _time(r.categoryAt),
  usualMinor: r.usualMinor,
  displayName: r.displayName,
  askedCategoryAt: _time(r.askedCategoryAt),
  fine: {for (final MapEntry(:key, :value) in _fineOf(r.fine).entries) key: value.$1},
  fineAmounts: {
    for (final MapEntry(:key, :value) in _fineOf(r.fine).entries)
      if (value.$2 case final int amount) key: amount,
  },
  createdAt: _time(r.createdAt)!,
  updatedAt: _time(r.updatedAt)!,
);

/// A change to a profile's flags: each flag's time and the amount kept
/// with it, if any.
typedef _FineChange = Map<String, (DateTime, int?)> Function(Map<String, (DateTime, int?)> old);

/// One flag as stored: its time in ms, or `{"at": ms, "amount": paise}`
/// when an amount is kept with it (T17; older rows hold only times).
Object _fineJson((DateTime, int?) v) => switch (v) {
  (final at, null) => at.millisecondsSinceEpoch,
  (final at, final int amount) => {'at': at.millisecondsSinceEpoch, 'amount': amount},
};

Map<String, (DateTime, int?)> _fineOf(String? json) {
  if (json == null) return const {};
  final m = jsonDecode(json);
  if (m is! Map<String, Object?>) return const {};
  DateTime at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  final out = <String, (DateTime, int?)>{};
  for (final MapEntry(:key, :value) in m.entries) {
    switch (value) {
      case final int ms:
        out[key] = (at(ms), null);
      case {'at': final int ms, 'amount': final int amount}:
        out[key] = (at(ms), amount);
      case {'at': final int ms}:
        out[key] = (at(ms), null);
    }
  }
  return out;
}

String? _blankNull(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

ManualEntry _manual(ManualEntryRow r) => ManualEntry(
  id: r.id,
  amountMinor: r.amountMinor,
  direction: Direction.values.byName(r.direction),
  occurredAt: DateTime.fromMillisecondsSinceEpoch(r.occurredAt, isUtc: true),
  payee: r.payee,
  accountId: r.accountId,
  note: r.note,
  txnId: r.txnId,
  createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt, isUtc: true),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt, isUtc: true),
  deletedAt: _time(r.deletedAt),
);

Account _account(AccountRow r) =>
    Account(id: r.id, institutionId: r.institutionId, mask: r.mask, type: AccountType.values.byName(r.type));

/// The part of the ledger `decide` can read for one message: the user's
/// decision about it and the txn that decision names; its live evidence and
/// txn; posted txns sharing its normalised reference; posted txns
/// with its amount and direction that have live evidence near its time. Each
/// loaded txn comes with all its live evidence and its account, so every
/// [LedgerView] answer over this set equals the answer over the whole ledger.
final class _WorkingSet {
  final txns = <String, LedgerTxn>{};
  final txnN = <String, int>{};

  /// Live evidence of the loaded txns, in creation order, with row ids.
  final evidence = <Evidence>[];
  final evidenceIds = <int>[];
  final accounts = <String, Account>{};
  int nextN = 1;

  /// The user's stored decision about the message.
  UserDecision? userDecision;

  /// The owner's live account links (F4c D6e).
  final links = <AccountLink>[];

  /// [extraTxnIds] are loaded too (a transaction the user is choosing).
  static Future<_WorkingSet> load(
    LedgerDatabase db,
    String messageId,
    Observation o, {
    Iterable<String> extraTxnIds = const [],
  }) async {
    final ws = _WorkingSet();
    final ids = <String>{...extraTxnIds};

    final decision = await (db.select(db.userDecisions)..where((d) => d.messageId.equals(messageId))).getSingleOrNull();
    if (decision != null) {
      ws.userDecision = UserDecision.of(decision.decision, decision.txnId);
      if (ws.userDecision case SameAs(:final txnId)) ids.add(txnId);
    }

    final linked = await (db.select(
      db.evidenceRows,
    )..where((e) => e.messageId.equals(messageId) & e.removedAt.isNull())).get();
    ids.addAll(linked.map((e) => e.txnId));

    final ref = normalizeReference(o.reference);
    if (ref != null) {
      final rows = await db
          .customSelect(
            'SELECT DISTINCT e.txn_id FROM evidence e JOIN txns t ON t.id = e.txn_id '
            "WHERE e.removed_at IS NULL AND t.state = 'posted' AND e.reference_key = ?",
            variables: [Variable.withString(ref)],
            readsFrom: {db.evidenceRows, db.txns},
          )
          .get();
      ids.addAll(rows.map((r) => r.read<String>('txn_id')));
    }

    final at = o.occurredAt;
    if (o.amountMinor != null && o.direction != null && at != null) {
      final rows = await db
          .customSelect(
            'SELECT DISTINCT e.txn_id FROM evidence e JOIN txns t ON t.id = e.txn_id '
            "WHERE e.removed_at IS NULL AND t.state = 'posted' AND t.amount_minor = ? AND t.direction = ? "
            'AND e.occurred_at BETWEEN ? AND ?',
            variables: [
              Variable.withInt(o.amountMinor!),
              Variable.withString(o.direction!.name),
              Variable.withInt(at.subtract(_reach).millisecondsSinceEpoch),
              Variable.withInt(at.add(_reach).millisecondsSinceEpoch),
            ],
            readsFrom: {db.evidenceRows, db.txns},
          )
          .get();
      ids.addAll(rows.map((r) => r.read<String>('txn_id')));
    }

    if (ids.isNotEmpty) {
      for (final r in await (db.select(db.txns)..where((t) => t.id.isIn(ids))).get()) {
        ws.txns[r.id] = _txn(r);
        ws.txnN[r.id] = r.n;
      }
      final live =
          await (db.select(db.evidenceRows)
                ..where((e) => e.txnId.isIn(ids) & e.removedAt.isNull())
                ..orderBy([(e) => OrderingTerm(expression: e.id)]))
              .get();
      for (final r in live) {
        ws.evidence.add(_evidence(r));
        ws.evidenceIds.add(r.id);
      }
    }
    // The txns' accounts, and the reading's own (its type: F4c I5).
    final accountIds = {for (final t in ws.txns.values) ?t.accountId, ?accountOf(o)?.id};
    if (accountIds.isNotEmpty) {
      for (final r in await (db.select(db.accounts)..where((a) => a.id.isIn(accountIds))).get()) {
        ws.accounts[r.id] = _account(r);
      }
    }
    for (final r in await (db.select(db.accountLinks)..where((l) => l.removedAt.isNull())).get()) {
      ws.links.add((alias: r.aliasAccountId, account: r.accountId));
    }

    final max = await db.customSelect('SELECT max(n) AS m FROM txns', readsFrom: {db.txns}).getSingle();
    ws.nextN = (max.read<int?>('m') ?? 0) + 1;
    return ws;
  }
}

CardBill? _billOf(String json) {
  try {
    return CardBill.fromJson((jsonDecode(json) as Map<String, Object?>)['bill']);
  } on FormatException {
    return null;
  }
}

String? _institutionOf(String json) {
  try {
    final v = (jsonDecode(json) as Map<String, Object?>)['institutionId'];
    return v is String ? v : null;
  } on FormatException {
    return null;
  }
}

/// What `postedBetween` takes from one stored reading, from a single
/// `jsonDecode` (it used to decode the same JSON up to four times per
/// evidence row, on the screens' isolate): [_displayOf]'s names, and the
/// `mandate` flag (`Observation.viaMandate`), `rail` (`Observation.rail`)
/// and card payment mark (`Observation.cardPayment`, T11) as stored.
final class _EvidenceFacts {
  const _EvidenceFacts({
    this.merchant,
    this.category,
    this.mandate = false,
    this.rail,
    this.cardPayment,
    this.cash = false,
    this.loan = false,
    this.transferWording = false,
  });
  final bool cash;
  final bool loan;
  final bool transferWording;
  final String? merchant;
  final String? category;
  final bool mandate;
  final PayRail? rail;
  final CardPayment? cardPayment;

  static _EvidenceFacts of(String json) {
    final Map<String, Object?> j;
    try {
      j = jsonDecode(json) as Map<String, Object?>;
    } on FormatException {
      return const _EvidenceFacts();
    }
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    CardPayment? card;
    if (j.containsKey('cardPayment')) {
      try {
        card = CardPayment.fromJson(j['cardPayment']);
      } on FormatException {
        card = null;
      }
    }
    final rail = j['rail'];
    return _EvidenceFacts(
      merchant: text(j['merchantSuggestion']),
      category: text(j['categorySuggestion']),
      mandate: j['mandate'] == true,
      rail: PayRail.values.where((r) => r.name == rail).firstOrNull,
      cardPayment: card,
      cash: j['cash'] == true,
      loan: j['loan'] == true,
      transferWording: j['xfer'] == true,
    );
  }
}

/// A reading's merchant and category suggestions (non-blank), from its
/// stored JSON.
(String?, String?) _displayOf(String json) {
  try {
    final j = jsonDecode(json) as Map<String, Object?>;
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    return (text(j['merchantSuggestion']), text(j['categorySuggestion']));
  } on FormatException {
    return (null, null);
  }
}

/// How much a reader is trusted for display: what the user typed, a
/// confirmed format, the model, the parser, then a statement row (below
/// every message reader: its name and category, from the names pass, show
/// only where no message gave one; F4c open item 3, F4g).
int _readerRank(String reader) => reader == manualReader
    ? 3
    : reader.startsWith('rule:')
    ? 2
    : reader.startsWith('ai:')
    ? 1
    : isStatementReader(reader)
    ? -1
    : 0;
