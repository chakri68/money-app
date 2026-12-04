/// The backup and restore jobs (T16, light jobs `backup` and `restore` in
/// `AiJobWorker`, ADR-002): they save how far they got as they go
/// (`BackupLog`) and resume when run again. Device only. Nothing here logs
/// a passphrase, a key, a record or a message: error types only.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart' show TemplateRule;
import 'package:money_storage/money_storage.dart';

import '../app/backup/backup_state.dart';
import '../app/jobs/job_kind.dart';
import '../app/kv.dart';
import '../app/prefs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'ledger.dart' show ledgerConnection, ledgerGateTtl;

/// Keystore-wrapped passphrase slots (Kotlin `SecretSlots`).
const autoSlot = 'backup.auto';
const onceSlot = 'backup.once';
const restoreSlot = 'restore.once';

/// Where the backup job writes before copying out (the app's own storage).
String backupTempPath(String dir) => '$dir/backup/out.moneybackup';

/// Where a confirmed restore keeps the picked file until it is done.
String restoreFilePath(String dir) => '$dir/restore/pending.moneybackup';

/// A stop the owner can act on (saved as the run's error).
class _Stop implements Exception {
  const _Stop(this.error);
  final BackupError error;
}

/// Where the backup at the place is kept while a new one is written over
/// it (put back if the new one does not check out).
String backupPreviousPath(String dir) => '$dir/backup/previous.moneybackup';

/// A backup this much smaller (in payments) than the last one is not
/// written over it by an automatic run (an emptied or damaged ledger).
bool _farFewer(int payments, BackupRecord? last) =>
    last != null && last.summary.payments >= 20 && payments * 2 < last.summary.payments;

/// The backup job: on "Back up now" (a run saved as waiting, the passphrase
/// in [onceSlot]) or, with automatic backups on, when one is due (the
/// passphrase in [autoSlot]). Writes the backup to a temporary file in the
/// app's storage, opens and checks it with the passphrase, keeps a copy of
/// the backup now at the place, copies the new one over it (Kotlin
/// `Documents`), reads it back (size and SHA-256), and only then saves the
/// result (`backup:last`); a copy that does not check out is replaced by the
/// kept one. Saves each phase as it goes; a run cut off (the process died)
/// runs again from the start (writing the file is seconds), keeping the
/// copy it made. Not while a restore runs; an automatic run never writes a
/// backup with far fewer payments over the last one. The temporary file
/// and a one-time passphrase never outlive the run.
Future<void> runBackupJob(CaptureApi api, {DateTime Function() clock = DateTime.now, JobScheduler? scheduler}) async {
  final store = CaptureKeyValueStore(api);
  final log = BackupLog(store);
  final prefs = prefsOf(api);
  final jobs = scheduler ?? CaptureJobScheduler(api);
  final auto = await prefs.read(Prefs.backupAuto);
  final requested = (await log.run())?.phase.running ?? false;
  final last = await log.last();
  if (!requested) {
    if (!auto) return;
    // Scheduled again (an app start) before the week is up: not due yet.
    if (last != null && last.at.add(autoBackupEvery - const Duration(hours: 1)).isAfter(clock())) {
      await planAutoBackup(jobs, on: true, last: last, now: clock());
      return;
    }
  }
  Future<void> save(BackupPhase phase, {BackupError? error}) =>
      log.saveRun(BackupRun(phase: phase, updatedAt: clock(), error: error));

  String? temp;
  var usedOnce = false;
  try {
    if ((await log.restore())?.phase.running ?? false) throw const _Stop(BackupError.restoring);
    var passphrase = await api.secretGet(onceSlot);
    usedOnce = passphrase != null;
    if (passphrase == null && auto) passphrase = await api.secretGet(autoSlot);
    if (passphrase == null) throw const _Stop(BackupError.noPassphrase);
    final place = await log.place() ?? (throw const _Stop(BackupError.noPlace));
    await save(BackupPhase.writing);
    final target = await api.ledgerTarget();
    final dir = await api.ledgerDirectory();
    final ledger = '$dir/${target.name}';
    if (!File(ledger).existsSync()) throw const _Stop(BackupError.nothingYet);
    temp = backupTempPath(dir);
    Directory('$dir/backup').createSync(recursive: true);
    final meta = writeBackup(
      ledgerPath: ledger,
      ledgerHexKey: target.key,
      outPath: temp,
      passphrase: passphrase,
      kv: BackupScope.filter(await store.read('')),
      rules: await _rules(api),
      messages: await prefs.read(Prefs.backupMessages) ? await _messages(api) : null,
      appVersion: await _appVersion(api),
      now: clock(),
      installId: await installId(store),
      settingsVersion: Prefs.version,
    );
    if (!requested && _farFewer(meta.count('txns'), last)) throw const _Stop(BackupError.fewerPayments);
    // What was written opens with the passphrase and is whole.
    final reader = BackupReader.open(temp, passphrase, currentSchema: ledgerSchemaVersion);
    try {
      reader.verify();
    } finally {
      reader.close();
    }
    await save(BackupPhase.copying);
    final bytes = await _copyOut(api, temp, place.uri, backupPreviousPath(dir));
    final now = clock();
    final record = BackupRecord(at: now, bytes: bytes, summary: backupSummaryOf(meta), place: place.name);
    await log.saveLast(record);
    await save(BackupPhase.done);
    if (auto) await planAutoBackup(jobs, on: true, last: record, now: now);
  } on _Stop catch (s) {
    await _failed(save, s.error, auto: auto, jobs: jobs, now: clock());
  } on Object catch (e) {
    debugPrint('Backup failed: ${e.runtimeType}');
    await _failed(save, BackupError.failed, auto: auto, jobs: jobs, now: clock());
  } finally {
    if (temp != null) _delete(temp);
    if (usedOnce) await _quietly(() => api.secretDelete(onceSlot));
  }
}

/// Copies [temp] over the document [uri] and checks what the provider then
/// holds (size and SHA-256 read back). The backup there before is first
/// copied to [previous] (unless a run cut off mid-copy already kept it) and
/// written back when the new one does not check out. Its size.
Future<int> _copyOut(CaptureApi api, String temp, String uri, String previous) async {
  if (!File(previous).existsSync()) {
    try {
      await api.docFetch(uri, previous);
    } on PlatformException catch (e) {
      debugPrint('Backup place not read: ${e.code}');
      throw const _Stop(BackupError.placeGone);
    }
  }
  final size = File(temp).lengthSync();
  final hash = fileSha256(temp);
  BackupError? error;
  try {
    final got = await api.docWrite(temp, uri);
    if (got.bytes != size || got.sha256 != hash) error = BackupError.notSaved;
  } on PlatformException catch (e) {
    debugPrint('Backup not copied: ${e.code}');
    error = BackupError.placeGone;
  }
  if (error == null) {
    _delete(previous);
    return size;
  }
  await _putBack(api, previous, uri);
  throw _Stop(error);
}

/// Writes the kept backup [previous] back over [uri] (nothing when the
/// place was new and empty); keeps the copy when that does not check out
/// either, for the next run.
Future<void> _putBack(CaptureApi api, String previous, String uri) async {
  final file = File(previous);
  if (!file.existsSync()) return;
  if (file.lengthSync() == 0) {
    _delete(previous);
    return;
  }
  try {
    final got = await api.docWrite(previous, uri);
    if (got.bytes == file.lengthSync() && got.sha256 == fileSha256(previous)) _delete(previous);
  } on Object catch (e) {
    debugPrint('Previous backup not put back: ${e.runtimeType}');
  }
}

Future<void> _failed(
  Future<void> Function(BackupPhase, {BackupError? error}) save,
  BackupError error, {
  required bool auto,
  required JobScheduler jobs,
  required DateTime now,
}) async {
  await save(BackupPhase.failed, error: error);
  if (auto) await _quietly(() => jobs.schedule(JobKind.backup, now.add(autoBackupRetry)));
}

/// What a backup's meta says, as the owner reads it.
BackupSummary backupSummaryOf(BackupMeta meta) => BackupSummary(
  createdAt: meta.createdAt,
  payments: meta.count('txns'),
  people: meta.count('people'),
  splits: meta.count('splits'),
  groups: meta.count('split_groups'),
  entries: meta.count('manual_entries'),
  settings: meta.count('kv'),
  messages: meta.includesMessages ? meta.count('messages') : null,
  appVersion: meta.appVersion,
);

/// Another run holds the restore (it took it over, or this one's lease
/// ran out): this run stops at once and touches nothing.
class _LostLease implements Exception {
  const _LostLease();
}

/// The restore's saved run, held by one job run at a time: claimed and
/// saved by compare-and-set on `restore:run`, each save renewing the lease
/// ([restoreLease]). A save that finds another run's state throws
/// [_LostLease].
class _RestoreLease {
  _RestoreLease(this._store, this._clock, this.run, this._json);
  final KeyValueStore _store;
  final DateTime Function() _clock;
  RestoreRun run;
  String _json;

  static String _token() {
    final r = Random.secure();
    return [for (var i = 0; i < 8; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  /// The run to carry on, now held by this job run; null when there is
  /// none to run or another live run holds it ([held]: when that lease
  /// ends).
  static Future<(_RestoreLease?, DateTime?)> claim(KeyValueStore store, DateTime Function() clock) async {
    final json = (await store.read(BackupLog.restoreKey))[BackupLog.restoreKey];
    if (json == null) return (null, null);
    final RestoreRun? run;
    try {
      run = RestoreRun.fromJson(jsonDecode(json));
    } on FormatException {
      return (null, null);
    }
    if (run == null || !run.phase.running) return (null, null);
    final now = clock();
    if (!run.leaseOver(now)) return (null, run.updatedAt.add(restoreLease));
    final mine = run.copyWith(phase: run.phase, at: now, owner: _token(), attempts: run.attempts + 1);
    final next = jsonEncode(mine.toJson());
    if (!await store.update(BackupLog.restoreKey, json, next)) return (null, null);
    return (_RestoreLease(store, clock, mine, next), null);
  }

  Future<void> save(RestorePhase phase, {String? ledgerName, BackupError? error, int? skipped, int? offset}) async {
    final next = run.copyWith(
      phase: phase,
      at: _clock(),
      ledgerName: ledgerName,
      error: error,
      skipped: skipped,
      offset: offset,
    );
    final json = jsonEncode(next.toJson());
    if (!await _store.update(BackupLog.restoreKey, _json, json)) throw const _LostLease();
    run = next;
    _json = json;
  }
}

/// The restore job: reads the backup the owner confirmed (copied into the
/// app's storage, passphrase in [restoreSlot]), checks it, writes its
/// ledger to a new file (a new name for each attempt) under a new
/// Keystore-wrapped key, moving its message ids past this phone's queue
/// when it came from another install, brings it to the current schema,
/// keeps the queue's next ids above it, and only then switches to it
/// (Kotlin's one commit of key and file name). Until that switch the
/// phone's ledger is the old one, untouched: a failure before it deletes
/// the new file (never one the pointer names) and its key; a run cut off
/// is taken over after its lease and starts again with a new file. Ledger
/// writes are refused while it runs ([LedgerWriteGate]), so nothing is
/// written to the old file around the switch. After the switch, the
/// settings and feature records, formats and (if the backup has them)
/// message texts replace this phone's, each one best-effort (what cannot
/// be put back is counted); the run always ends, done or failed (at most
/// [restoreMaxAttempts] job runs). Then insights and the apply job run.
/// The old ledger file is deleted after the next good open (`openLedger`).
Future<void> runRestoreJob(
  CaptureApi api, {
  DateTime Function() clock = DateTime.now,
  JobScheduler? scheduler,
  Duration gateWait = ledgerGateTtl,
}) async {
  final store = CaptureKeyValueStore(api);
  final jobs = scheduler ?? CaptureJobScheduler(api);
  final (lease, heldUntil) = await _RestoreLease.claim(store, clock);
  if (lease == null) {
    // Another run holds it: look again when its lease ends.
    if (heldUntil != null) await _quietly(() => jobs.schedule(JobKind.restore, heldUntil));
    return;
  }
  final dir = await api.ledgerDirectory();
  final first = lease.run;
  var switched = first.ledgerName != null && (await api.ledgerTarget()).name == first.ledgerName;
  String? name;
  BackupReader? reader;
  try {
    if (first.attempts > restoreMaxAttempts) {
      if (!switched) {
        if (first.ledgerName case final old?) await _dropUnlessLive(api, dir, old);
        throw const _Stop(BackupError.interrupted);
      }
    } else {
      final passphrase = await api.secretGet(restoreSlot) ?? (throw const _Stop(BackupError.noPassphrase));
      if (!switched) {
        // An earlier attempt's file (never one the pointer names).
        if (first.ledgerName case final old?) await _dropUnlessLive(api, dir, old);
        await lease.save(RestorePhase.verifying);
        try {
          reader = BackupReader.open(
            first.file,
            passphrase,
            currentSchema: ledgerSchemaVersion,
            currentSettingsVersion: Prefs.version,
          );
          reader.verify();
        } on BackupException catch (e) {
          throw _Stop(_errorOf(e));
        }
        final ownBackup = reader.meta.installId != null && reader.meta.installId == await installId(store);
        final offset = ownBackup ? 0 : await api.queueMaxId();
        name = await _freshLedgerName(api, dir, clock());
        await lease.save(RestorePhase.writing, ledgerName: name, offset: offset);
        final key = await api.ledgerKeyNext();
        final path = '$dir/$name';
        reader.restoreLedger(path, hexKey: key, smsOffset: offset);
        // To the current schema now (drift's migrations), so every engine
        // opens the switched-in ledger as it is.
        final restored = await LedgerStore.openReady(() => ledgerConnection(path, key));
        await restored.close();
        await api.queueReserve(reader.maxSmsEventId() + offset);
        await lease.save(RestorePhase.switching);
        // Writers that looked before the gate closed have looked again.
        if (gateWait > Duration.zero) await Future<void>.delayed(gateWait);
        await lease.save(RestorePhase.switching);
        if (!File(path).existsSync()) throw StateError('the restored file is gone');
        await api.ledgerCommit(name);
        switched = true;
      }
      await lease.save(RestorePhase.settings);
      var skipped = 0;
      try {
        reader ??= BackupReader.open(
          first.file,
          passphrase,
          currentSchema: ledgerSchemaVersion,
          currentSettingsVersion: Prefs.version,
        );
        skipped = await _restoreRecords(api, store, reader, messageOffset: lease.run.offset);
      } on _LostLease {
        rethrow;
      } on Object catch (e) {
        debugPrint('Restore records not read: ${e.runtimeType}');
        skipped = -1;
      }
      await lease.save(RestorePhase.done, skipped: skipped < 0 ? 1 : skipped);
      await _finishRestore(api, jobs, lease.run);
      return;
    }
    // Past the attempts with the restored ledger in place: it ends done.
    await lease.save(RestorePhase.done, skipped: 1);
    await _finishRestore(api, jobs, lease.run);
  } on _LostLease {
    // Another run holds it now: nothing here is touched.
    debugPrint('Restore taken over by another run');
  } on Object catch (e) {
    reader?.close();
    reader = null;
    // The pointer, as it is now (a commit may have gone through).
    var live = false;
    if (name != null) {
      try {
        final t = await api.ledgerTarget();
        live = t.name == name || t.previous == name;
        if (t.name == name) switched = true;
      } on Object {
        live = true; // Unknown: leave the file.
      }
    }
    if (switched) {
      debugPrint('Restore not finished: ${e.runtimeType}');
      // Switched: it ends done; the records are tried by the next run.
      await _quietly(() => lease.save(RestorePhase.settings));
      await _quietly(() => jobs.schedule(JobKind.restore, clock()));
      return;
    }
    debugPrint('Restore failed: ${e.runtimeType}');
    if (name != null && !live) await _dropUnlessLive(api, dir, name);
    await _quietly(api.ledgerDiscardNext);
    try {
      await lease.save(RestorePhase.failed, error: e is _Stop ? e.error : BackupError.restoreFailed);
    } on _LostLease {
      return;
    }
    await _cleanUpRestore(api, lease.run.file);
  } finally {
    reader?.close();
  }
}

/// Done (or ended): insights and the apply job (messages captured since the
/// backup come back into the restored ledger now), the passphrase and the
/// kept backup file go.
Future<void> _finishRestore(CaptureApi api, JobScheduler jobs, RestoreRun run) async {
  await _cleanUpRestore(api, run.file);
  await _quietly(() => jobs.chain(JobKind.insights));
  await _quietly(() async {
    await api.aiJobStart('apply');
  });
}

Future<void> _cleanUpRestore(CaptureApi api, String file) async {
  await _quietly(() => api.secretDelete(restoreSlot));
  _delete(file);
}

/// A name for this attempt's ledger file: `ledger-<millis>.db`, never one
/// on disk or one the pointer names.
Future<String> _freshLedgerName(CaptureApi api, String dir, DateTime now) async {
  final t = await api.ledgerTarget();
  for (var ms = now.millisecondsSinceEpoch; ; ms++) {
    final name = 'ledger-$ms.db';
    if (name == t.name || name == t.previous) continue;
    if (['', '-wal', '-shm', '-journal'].any((s) => File('$dir/$name$s').existsSync())) continue;
    return name;
  }
}

/// Deletes the ledger file [name] (and its journal files) unless the
/// pointer, read now, names it (current or previous). Whether it deleted.
Future<bool> _dropUnlessLive(CaptureApi api, String dir, String name) async {
  final t = await api.ledgerTarget();
  if (name == t.name || name == t.previous) return false;
  for (final suffix in ['', '-wal', '-shm', '-journal']) {
    _delete('$dir/$name$suffix');
  }
  return true;
}

BackupError _errorOf(BackupException e) => switch (e) {
  WrongPassphrase() => BackupError.wrongPassphrase,
  BackupTooNew() => BackupError.tooNew,
  BackupDamaged() => BackupError.damaged,
};

/// [BackupException] as the owner reads it (the inspect step's errors).
BackupError backupErrorOf(BackupException e) => _errorOf(e);

/// The backed-up records replace this phone's, each one best-effort (a
/// write that fails, or a record this build cannot take, is skipped and
/// counted; the restore still finishes): the key-value records in
/// [BackupScope] (one missing from the backup is deleted, device-only keys
/// are never touched, whatever the backup holds), the confirmed formats
/// (each checked to read as a rule), and message texts added to the queue
/// under their ids moved by [messageOffset] (one already there is kept;
/// one that fails a check is skipped). Each write is idempotent, so a run
/// cut off repeats it. How many were skipped.
Future<int> _restoreRecords(CaptureApi api, KeyValueStore store, BackupReader reader, {int messageOffset = 0}) async {
  var skipped = 0;
  Future<void> attempt(Future<void> Function() write) async {
    try {
      await write();
    } on Object catch (e) {
      debugPrint('Restore record skipped: ${e.runtimeType}');
      skipped++;
    }
  }

  final backed = <String, String>{};
  for (final e in BackupScope.filter(reader.kv()).entries) {
    if (e.key.length <= 128 && e.value.length < 20000) {
      backed[e.key] = e.value;
    } else {
      skipped++;
    }
  }
  final current = BackupScope.filter(await store.read(''));
  for (final key in current.keys) {
    if (!backed.containsKey(key)) await attempt(() => store.delete(key));
  }
  for (final e in backed.entries) {
    if (current[e.key] != e.value) await attempt(() => store.write(e.key, e.value));
  }
  final rules = <String, String>{};
  for (final r in reader.rules()) {
    try {
      final rule = TemplateRule.fromJson(jsonDecode(r.json) as Map<String, Object?>);
      if (rule.id == r.id && r.id.length <= 64 && r.json.length < 20000) {
        rules[r.id] = r.json;
        continue;
      }
    } on Object {
      // Not a rule this build reads.
    }
    skipped++;
  }
  for (final json in await api.rules()) {
    final id = _ruleId(json);
    if (id != null && !rules.containsKey(id)) await attempt(() => api.deleteRule(id));
  }
  for (final e in rules.entries) {
    await attempt(() => api.saveRule(e.key, e.value));
  }
  if (reader.messages() case final messages?) {
    final ok = [
      for (final m in messages)
        if (_restorable(m)) m,
    ];
    skipped += messages.length - ok.length;
    for (var i = 0; i < ok.length; i += 500) {
      final batch = ok.skip(i).take(500).toList();
      await attempt(
        () => api.queueRestore([
          for (final m in batch)
            {
              'id': m.id + messageOffset,
              'source': m.source,
              'sender': m.sender,
              'body': m.body,
              'sentAt': m.sentAt,
              'receivedAt': m.receivedAt,
              'status': m.status,
              'result': m.resultJson,
            },
        ]),
      );
    }
  }
  return skipped;
}

/// Whether the queue takes [m] (Kotlin `RestoredEvent.from` checks the
/// same; a row it refuses is skipped there too).
bool _restorable(BackupMessage m) =>
    m.id > 0 &&
    const {'sms-live', 'sms-history'}.contains(m.source) &&
    m.sender.isNotEmpty &&
    m.sender.length <= 64 &&
    m.body.isNotEmpty &&
    m.body.length <= 4000 &&
    const {'pending', 'processed', 'rejected'}.contains(m.status) &&
    (m.resultJson == null || m.resultJson!.length < 10000);

String? _ruleId(String json) {
  try {
    return switch (jsonDecode(json)) {
      {'id': final String id} => id,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

Future<List<BackupRule>> _rules(CaptureApi api) async => [
  for (final json in await api.rules())
    if (_ruleId(json) case final id?) BackupRule(id, json),
];

/// Every queued message (pending and read, with their readings), paged
/// through the queue by id: none is left out.
Future<List<BackupMessage>> _messages(CaptureApi api) async {
  final out = <BackupMessage>[];
  var after = 0;
  while (true) {
    final page = await api.queueExport(after: after, limit: 1000);
    for (final m in page) {
      final id = (m['id'] as num).toInt();
      if (id > after) after = id;
      out.add(
        BackupMessage(
          id: id,
          source: m['source'] as String,
          sender: m['sender'] as String,
          body: m['body'] as String,
          sentAt: (m['sentAt'] as num).toInt(),
          receivedAt: (m['receivedAt'] as num).toInt(),
          status: m['status'] as String,
          resultJson: m['result'] as String?,
        ),
      );
    }
    if (page.length < 1000) return out;
  }
}

Future<String> _appVersion(CaptureApi api) async {
  try {
    return await api.appVersion();
  } on Object {
    return '';
  }
}

void _delete(String path) {
  try {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
  } on Object catch (e) {
    debugPrint('Backup file not deleted: ${e.runtimeType}');
  }
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object catch (e) {
    debugPrint('Backup clean-up step failed: ${e.runtimeType}');
  }
}
