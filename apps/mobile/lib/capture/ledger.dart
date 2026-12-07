import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import '../app/backup/backup_state.dart';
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
/// one it replaced is deleted (T16). Only a file already on disk counts as a
/// good open: a missing restored file is never created (an empty ledger)
/// and the one it replaced is never deleted for it; the pointer goes back
/// to that one ([CaptureApi.ledgerRevert]), else the open fails. Only a
/// fresh install creates `ledger.db`. [directory] overrides the documents
/// directory (tests). Every write goes through a [LedgerWriteGate]: none
/// while a restore runs, none to a file a restore replaced. [sameIsolate]:
/// SQLite runs on this isolate (a worker isolate already off the UI,
/// `runOffUi`), else on a background isolate of its own.
Future<LedgerStore> openLedger(CaptureApi api, {Directory? directory, bool sameIsolate = false}) async {
  var target = await api.ledgerTarget();
  if (!_ledgerName.hasMatch(target.name)) throw StateError('bad ledger name');
  final dir = directory?.path ?? await api.ledgerDirectory();
  if (!File('$dir/${target.name}').existsSync() && (target.name != ledgerFileName || target.previous != null)) {
    debugPrint('MoneyLedger file missing: going back to the one it replaced');
    target = await api.ledgerRevert(target.name);
    if (!_ledgerName.hasMatch(target.name) || !File('$dir/${target.name}').existsSync()) {
      throw StateError('the ledger file is missing');
    }
  }
  final file = File('$dir/${target.name}');
  final gate = LedgerWriteGate(api, target.name);
  final store = await LedgerStore.openReady(
    () => ledgerConnection(file.path, target.key, sameIsolate: sameIsolate).interceptWith(gate),
  );
  // Opening (creating, migrating) is not gated: a screen still reads while
  // a restore runs.
  gate.armed = true;
  if (target.previous case final previous? when previous != target.name) await _dropReplaced(api, previous);
  await _sweepOrphans(api, dir, target);
  return store;
}

/// An encrypted ledger connection on a background isolate. Top-level, so
/// the isolate is sent only the path and key (a closure would carry its
/// whole scope). [sameIsolate]: on the calling isolate instead (a worker
/// isolate, where a second hop would only add latency).
QueryExecutor ledgerConnection(String path, String hexKey, {bool sameIsolate = false}) => sameIsolate
    ? NativeDatabase(File(path), setup: (db) => prepareLedgerConnection(db, hexKey: hexKey))
    : NativeDatabase.createInBackground(File(path), setup: (db) => prepareLedgerConnection(db, hexKey: hexKey));

/// How long a [LedgerWriteGate] trusts its last look: the restore waits
/// this long between closing the gate and switching, so no write checked
/// before the gate closed reaches the old file after the switch.
const ledgerGateTtl = Duration(seconds: 1);

/// A ledger write refused: a restore is running, or this ledger was
/// replaced by one. Nothing was written; try again in a moment.
class LedgerBusy implements Exception {
  const LedgerBusy();
  @override
  String toString() => 'LedgerBusy';
}

/// The one gate every ledger write passes ([openLedger]): while a restore
/// runs (`restore:run` saved as running, from the owner's confirm on) and
/// on a ledger file that is no longer the pointer's, each write throws
/// [LedgerBusy] (inside a transaction: the transaction rolls back). So the
/// screens and jobs never write to the old file around a restore's switch,
/// where it would be lost. Looks again at most every [ledgerGateTtl].
/// Reads are never gated. No platform (tests): open.
class LedgerWriteGate extends QueryInterceptor {
  LedgerWriteGate(this._api, this._name);
  final CaptureApi _api;
  final String _name;

  /// Off while the store opens (migrations), on after.
  bool armed = false;
  DateTime? _okUntil;

  Future<void> _check() async {
    if (!armed) return;
    final now = DateTime.now();
    if (_okUntil case final until? when now.isBefore(until)) return;
    try {
      final stored = (await _api.aiGet(BackupLog.restoreKey))[BackupLog.restoreKey];
      if (stored != null && _running(stored)) throw const LedgerBusy();
      if ((await _api.ledgerTarget()).name != _name) throw const LedgerBusy();
    } on MissingPluginException {
      // No platform side (tests, previews): nothing to restore.
    }
    _okUntil = now.add(ledgerGateTtl);
  }

  static bool _running(String json) {
    try {
      return RestoreRun.fromJson(jsonDecode(json))?.phase.running ?? false;
    } on FormatException {
      return false;
    }
  }

  static bool _reads(String statement) {
    final s = statement.trimLeft().toUpperCase();
    return s.startsWith('SELECT') || s.startsWith('PRAGMA');
  }

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) async {
    await _check();
    return executor.runInsert(statement, args);
  }

  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) async {
    await _check();
    return executor.runUpdate(statement, args);
  }

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) async {
    await _check();
    return executor.runDelete(statement, args);
  }

  @override
  Future<void> runBatched(QueryExecutor executor, BatchedStatements statements) async {
    await _check();
    return executor.runBatched(statements);
  }

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) async {
    if (!_reads(statement)) await _check();
    return executor.runCustom(statement, args);
  }
}

/// Ledger files that are neither the pointer's nor the one it replaced, a
/// day old (a restore cut off long ago left them): deleted after a good
/// open, unless a restore is running (it may be writing one), through
/// Kotlin's [CaptureApi.ledgerDrop] (which looks at the pointer under its
/// lock). Never throws.
Future<void> _sweepOrphans(CaptureApi api, String dir, LedgerTarget target) async {
  try {
    final stored = (await api.aiGet(BackupLog.restoreKey))[BackupLog.restoreKey];
    if (stored != null && LedgerWriteGate._running(stored)) return;
    final now = DateTime.now();
    final old = <String, bool>{};
    for (final f in Directory(dir).listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      final base = name.replaceFirst(RegExp(r'-(wal|shm|journal)$'), '');
      if (!_ledgerName.hasMatch(base) || base == target.name || base == target.previous) continue;
      final aged = now.difference(f.lastModifiedSync()) >= const Duration(days: 1);
      old[base] = (old[base] ?? true) && aged;
    }
    for (final e in old.entries) {
      if (e.value) await api.ledgerDrop(e.key);
    }
  } on MissingPluginException {
    // No platform side (tests).
  } on Object catch (e) {
    debugPrint('Old ledger files not swept: ${e.runtimeType}');
  }
}

/// Deletes the ledger file a restore replaced (and its journal files), now
/// that the restored one opened, and forgets it (Kotlin, under the
/// pointer's lock). Never throws: it is tried again at the next open.
Future<void> _dropReplaced(CaptureApi api, String name) async {
  if (!_ledgerName.hasMatch(name)) return;
  try {
    await api.ledgerDropPrevious(name);
  } on Object catch (e) {
    debugPrint('Replaced ledger not removed: ${e.runtimeType}');
  }
}

/// The ledger for a job or a screen, or null when there is none to use: the
/// core build has no ledger (UNSUPPORTED), or it cannot be opened now. Never
/// throws; logs no content. Jobs then skip recording, and the apply job's
/// reconcile-all pass catches up later.
Future<LedgerStore?> tryOpenLedger(CaptureApi api, {bool sameIsolate = false}) async {
  try {
    return await openLedger(api, sameIsolate: sameIsolate);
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
/// ledger opened for this run and closed after it (null if there is none);
/// [sameIsolate]: with SQLite on this isolate (a worker, `runOffUi`).
Future<T> withLedger<T>(
  CaptureApi api,
  LedgerStore? ledger,
  Future<T> Function(LedgerStore?) body, {
  bool sameIsolate = false,
}) async {
  if (ledger != null) return body(ledger);
  final opened = await tryOpenLedger(api, sameIsolate: sameIsolate);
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
/// Then statement rows waiting in review are decided again from their
/// stored readings (`LedgerStore.redecideStatementReviews`; counted when
/// their decision changes).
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
  // Statement rows have no capture queue: those waiting in review are
  // decided again from their stored readings (F4c R2).
  try {
    recorded += await ledger.redecideStatementReviews();
  } on Object catch (err) {
    debugPrint('MoneyLedger statement reviews failed: ${err.runtimeType}');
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
Future<LedgerSummary?> loadLedgerSummary(CaptureApi api, {LedgerStore? ledger, bool sameIsolate = false}) =>
    withLedger(api, ledger, sameIsolate: sameIsolate, (l) async {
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
