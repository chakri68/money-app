import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'capture_api.dart';
import 'track_from.dart';

/// File name of the ledger in the app documents directory, until a restore
/// writes another (`ledger-<millis>.db`, [CaptureApi.ledgerTarget]).
const ledgerFileName = 'ledger.db';

final _ledgerName = RegExp(r'^ledger(-[0-9]{1,20})?\.db$');

/// Opens the ledger: an encrypted file (SQLCipher format, key from the
/// Keystore; see ADR-004) in the app documents directory (from Kotlin,
/// [CaptureApi.ledgerDirectory], so it works in the headless engines too),
/// with WAL and a 5 s busy timeout so the UI and the worker engines can both
/// open it. Refuses to open it unencrypted. Which file and key come together
/// from [CaptureApi.ledgerTarget]; once the file a restore wrote opened, the
/// one it replaced is deleted (T16). [directory] overrides the documents
/// directory (tests).
Future<LedgerStore> openLedger(CaptureApi api, {Directory? directory}) async {
  final target = await api.ledgerTarget();
  if (!_ledgerName.hasMatch(target.name)) throw StateError('bad ledger name');
  final dir = directory?.path ?? await api.ledgerDirectory();
  final file = File('$dir/${target.name}');
  final store = await LedgerStore.openReady(
    () => NativeDatabase.createInBackground(file, setup: (db) => prepareLedgerConnection(db, hexKey: target.key)),
  );
  if (target.previous case final previous? when previous != target.name) await _dropReplaced(api, dir, previous);
  return store;
}

/// Deletes the ledger file a restore replaced (and its journal files), now
/// that the restored one opened, and forgets it. Never throws: it is tried
/// again at the next open.
Future<void> _dropReplaced(CaptureApi api, String dir, String name) async {
  if (!_ledgerName.hasMatch(name)) return;
  try {
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File('$dir/$name$suffix');
      if (f.existsSync()) await f.delete();
    }
    await api.ledgerForgetPrevious(name);
  } on Object catch (e) {
    debugPrint('Replaced ledger not removed: ${e.runtimeType}');
  }
}

/// The ledger for a job or a screen, or null when there is none to use: the
/// core build has no ledger (UNSUPPORTED), or it cannot be opened now. Never
/// throws; logs no content. Jobs then skip recording, and the apply job's
/// reconcile-all pass catches up later.
Future<LedgerStore?> tryOpenLedger(CaptureApi api) async {
  try {
    return await openLedger(api);
  } on PlatformException catch (e) {
    if (e.code != 'UNSUPPORTED') debugPrint('MoneyLedger open failed: ${e.code}');
  } on MissingPluginException {
    // No platform side (tests, previews).
  } on Object catch (e) {
    debugPrint('MoneyLedger open failed: ${e.runtimeType}');
  }
  return null;
}

/// Runs [body] with [ledger] if given (the caller keeps it open), else with a
/// ledger opened for this run and closed after it (null if there is none).
Future<T> withLedger<T>(CaptureApi api, LedgerStore? ledger, Future<T> Function(LedgerStore?) body) async {
  if (ledger != null) return body(ledger);
  final opened = await tryOpenLedger(api);
  try {
    return await body(opened);
  } finally {
    try {
      await opened?.close();
    } on Object catch (e) {
      debugPrint('MoneyLedger close failed: ${e.runtimeType}');
    }
  }
}

/// Records [o], the current reading of [m], in [ledger]. Called after the
/// reading is saved to the capture queue, so a ledger failure never loses
/// capture: it is logged (no content) and the reconcile-all pass of the apply
/// job records the message later (recording is idempotent).
Future<void> recordInLedger(LedgerStore? ledger, SourceMessage m, Observation o) async {
  if (ledger == null) return;
  try {
    await ledger.record(m, o);
  } on Object catch (e) {
    debugPrint('MoneyLedger record failed: ${e.runtimeType}');
  }
}

/// Reconcile all, a backfill and repair pass that never rolls a reading
/// back. For each stored message in [events] (a snapshot; oldest first):
/// - if its reading differs from the ledger's (or the ledger lacks the
///   message), the stored readings are fetched again ([fresh], at most once
///   per chunk of [_chunk] messages) and the fresh reading is recorded only if
///   it still differs. A job that ran meanwhile (the read job runs at the same
///   time, in another lane) has already recorded its newer reading, so an
///   older snapshot changes nothing; a rewrite whose ledger write failed is
///   repaired, whatever its reader;
/// - else, if the ledger holds the message in review, its stored reading is
///   recorded again, so the review is re-decided against the current
///   transactions (a review links no evidence, so nothing else re-decides it);
/// - else nothing is written (a read only), so the pass is cheap to repeat.
/// Messages from before the track-from date [from] are skipped (their ledger
/// rows, if any, stay but are not counted).
/// [onItem] is called before each message with (done, total); returning true
/// stops the pass. Returns how many messages were recorded.
Future<int> reconcileAll(
  LedgerStore ledger,
  List<StoredEvent> events, {
  required DateTime from,
  required Future<List<StoredEvent>> Function() fresh,
  Future<bool> Function(int done, int total)? onItem,
}) async {
  final ordered = [
    for (final e in events)
      if (isTracked(e.message, from)) e,
  ]..sort((a, b) {
      final t = a.sentAt.compareTo(b.sentAt);
      return t != 0 ? t : a.id.compareTo(b.id);
    });
  Map<int, StoredEvent>? freshById;
  int? freshChunk;
  Future<StoredEvent?> freshOf(int i, int id) async {
    if (freshById == null || freshChunk != i ~/ _chunk) {
      freshById = {for (final e in await fresh()) e.id: e};
      freshChunk = i ~/ _chunk;
    }
    return freshById![id];
  }

  var recorded = 0;
  for (var i = 0; i < ordered.length; i++) {
    if (onItem != null && await onItem(i, ordered.length)) return recorded;
    final e = ordered[i];
    final m = e.message;
    try {
      final stored = await ledger.observation(m.id);
      final Observation? toRecord;
      if (stored == null || !_same(_reading(e), stored.observation)) {
        final now = await freshOf(i, e.id);
        final reading = now == null ? null : _reading(now);
        toRecord = reading != null && (stored == null || !_same(reading, stored.observation)) ? reading : null;
      } else {
        toRecord = stored.decision == 'review' ? stored.observation : null;
      }
      if (toRecord == null) continue;
      await recordInLedger(ledger, m, toRecord);
      recorded++;
    } on Object catch (err) {
      debugPrint('MoneyLedger reconcile failed: ${err.runtimeType}');
    }
  }
  return recorded;
}

const _chunk = 25;

/// The stored reading of [e] with its message context, or null if unreadable
/// (left for the apply job to rewrite).
Observation? _reading(StoredEvent e) {
  try {
    return Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>).withMessage(e.message);
  } on Object {
    return null;
  }
}

bool _same(Observation? a, Observation b) => a != null && jsonEncode(a.toJson()) == jsonEncode(b.toJson());

/// The ledger's counts for the Activity screen (saved state only), from the
/// track-from date on, or null when there is no ledger. [ledger] if given
/// (tests), else one opened for this call.
Future<LedgerSummary?> loadLedgerSummary(CaptureApi api, {LedgerStore? ledger}) =>
    withLedger(api, ledger, (l) async {
      try {
        return await l?.summary(since: await loadTrackFrom(api));
      } on Object catch (e) {
        debugPrint('MoneyLedger summary failed: ${e.runtimeType}');
        return null;
      }
    });

String ledgerSummaryLine(LedgerSummary s) =>
    '${s.posted} transactions · ${s.linkedMessages} messages linked · ${s.review} to review · '
    '${s.upcoming} upcoming · ${s.posted - s.verified} unverified';
