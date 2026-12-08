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

/// A backup this much smaller (in payments) than the last one is not
/// written over it by an automatic run (an emptied or damaged ledger).
bool _farFewer(int payments, BackupRecord? last) =>
    last != null && last.summary.payments >= 20 && payments * 2 < last.summary.payments;

/// The backup job: on "Back up now" (a run saved as waiting, the passphrase
/// in [onceSlot]) or, with automatic backups on, when one is due (the
/// passphrase in [autoSlot]). Writes the backup to a temporary file in the
/// app's storage and opens and checks it with the passphrase. Then it
/// copies it over the older document of the pair ([BackupPlace],
/// [nextBackupSlot]; that document's record is dropped first, so a run cut
/// off mid-copy leaves it the one to write next), reads it back (size and
/// SHA-256), and only then saves it as that document's backup. The newer
/// document is never opened for writing: whatever happens to this run, the
/// last good backup stays whole at the place, and no copy of it is kept on
/// the phone. Saves each phase as it goes; a run cut off (the process died)
/// runs again from the start (writing the file is seconds). Not while a
/// restore runs; an automatic run never writes a backup with far fewer
/// payments than the last one. The temporary file and a one-time
/// passphrase never outlive the run.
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
    final records = await store.read('');
    final messages = await prefs.read(Prefs.backupMessages) ? await _messages(api) : null;
    final meta = writeBackup(
      ledgerPath: ledger,
      ledgerHexKey: target.key,
      outPath: temp,
      passphrase: passphrase,
      kv: {
        ...BackupScope.filter(records),
        // The model's readings of those messages, with them.
        if (messages != null)
          for (final e in BackupScope.readings(records, {for (final m in messages) m.id}).entries)
            '${BackupScope.readingPrefix}${e.key}': e.value,
      },
      rules: await _rules(api),
      messages: messages,
      appVersion: await _appVersion(api),
      now: clock(),
      installId: await installId(store),
      settingsVersion: Prefs.version,
      hints: {if ((await prefs.read(Prefs.lock)).on) 'lock'},
      sequence: await log.nextSequence(),
      // Receipts (T19): the encrypted files payments use, unless left out.
      blobDirectory: await prefs.read(Prefs.backupReceipts) ? blobDirectory(dir) : null,
    );
    if (!requested && _farFewer(meta.count('txns'), last)) throw const _Stop(BackupError.fewerPayments);
    // What was written opens with the passphrase and is whole.
    final reader = BackupReader.open(temp, passphrase, currentSchema: ledgerSchemaVersion);
    try {
      reader.verify();
    } finally {
      reader.close();
    }
    final slot = nextBackupSlot(await log.slot(BackupSlot.a), await log.slot(BackupSlot.b));
    final doc = place.of(slot);
    // From here that document no longer holds a good backup.
    await log.clearSlot(slot);
    await save(BackupPhase.copying);
    final bytes = await _copyOut(api, temp, doc.uri);
    final now = clock();
    final record = BackupRecord(at: now, bytes: bytes, summary: backupSummaryOf(meta), place: doc.name, slot: slot);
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
/// holds (size and SHA-256 read back). Its size.
Future<int> _copyOut(CaptureApi api, String temp, String uri) async {
  final size = File(temp).lengthSync();
  final hash = fileSha256(temp);
  final ({int bytes, String sha256}) got;
  try {
    got = await api.docWrite(temp, uri);
  } on PlatformException catch (e) {
    debugPrint('Backup not copied: ${e.code}');
    throw const _Stop(BackupError.placeGone);
  }
  if (got.bytes != size || got.sha256 != hash) throw const _Stop(BackupError.notSaved);
  return size;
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
  receipts: meta.count('blobs'),
  appVersion: meta.appVersion,
  sequence: meta.sequence,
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

  Future<void> save(
    RestorePhase phase, {
    String? ledgerName,
    BackupError? error,
    int? skipped,
    int? offset,
    bool? lockWasOn,
  }) async {
    final next = run.copyWith(
      phase: phase,
      at: _clock(),
      ledgerName: ledgerName,
      error: error,
      skipped: skipped,
      offset: offset,
      lockWasOn: lockWasOn,
    );
    final json = jsonEncode(next.toJson());
    if (!await _store.update(BackupLog.restoreKey, _json, json)) throw const _LostLease();
    run = next;
    _json = json;
  }
}

/// The restore job: reads the backup the owner confirmed (copied into the
/// app's storage, passphrase in [restoreSlot]) and checks it. When it came
/// from another install, reserves a block of queue ids first and moves its
/// message ids into it, so no SMS captured meanwhile can take one. Then it
/// writes its ledger to a new file (a new name for each attempt) under a
/// new Keystore-wrapped key held for that file only, brings it to the
/// current schema, and only then switches to it (Kotlin's one commit of key
/// and file name, refused for a file that is gone or whose key is another
/// attempt's). Until that switch the phone's ledger is the old one,
/// untouched. Every deletion of a ledger file and every change to the
/// pointer is Kotlin's, under one lock, so a run that took over never
/// deletes a file another run just switched to, and a stale run never
/// switches to a file that was deleted. A failure before the switch saves
/// the run as failed first (a run that lost its lease touches nothing),
/// then deletes the new file and its key; a run cut off is taken over
/// after its lease and starts again with a new file. Ledger writes are
/// refused while it runs ([LedgerWriteGate]), so nothing is written to the
/// old file around the switch. After the switch, the settings and feature
/// records, formats and (if the backup has them) message texts replace
/// this phone's, each one best-effort (what cannot be put back is
/// counted); the run always ends, done or failed (at most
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
    // An earlier attempt's file goes, unless the pointer names it: a run
    // that stalled may have switched to it just now (Kotlin decides under
    // the lock its commit takes).
    final old = first.ledgerName;
    if (!switched && old != null && !await api.ledgerDrop(old)) {
      switched = (await api.ledgerTarget()).name == old;
    }
    // A key left held for another file (an ended restore whose clean-up
    // failed, or a run older than the one taken over) goes with its file.
    if (!switched) {
      if ((await api.ledgerTarget()).next case final stray? when stray != old) await api.ledgerDrop(stray);
    }
    if (first.attempts > restoreMaxAttempts) {
      if (!switched) throw const _Stop(BackupError.interrupted);
    } else {
      final passphrase = await api.secretGet(restoreSlot) ?? (throw const _Stop(BackupError.noPassphrase));
      if (!switched) {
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
        // The queue's ids, reserved before anything is written: the
        // backup's own (same install), or a fresh block above every id this
        // phone gave, which its message ids move into.
        final ownBackup = reader.meta.installId != null && reader.meta.installId == await installId(store);
        final maxSms = reader.maxSmsEventId();
        final int offset;
        if (ownBackup) {
          await api.queueReserve(maxSms);
          offset = 0;
        } else {
          offset = await api.queueReserveBlock(maxSms);
        }
        final fresh = await _freshLedgerName(api, dir, clock());
        name = fresh;
        await lease.save(RestorePhase.writing, ledgerName: fresh, offset: offset);
        final key = await api.ledgerKeyNext(fresh, replacing: old);
        final path = '$dir/$fresh';
        reader.restoreLedger(path, hexKey: key, smsOffset: offset);
        // To the current schema now (drift's migrations), so every engine
        // opens the switched-in ledger as it is.
        final restored = await LedgerStore.openReady(() => ledgerConnection(path, key));
        await restored.close();
        // Its receipts (T19) before the switch: written beside this phone's
        // (a file name stands for one content and key, so none is
        // replaced); what the switched-in ledger does not name is swept by
        // the clean-up later.
        reader.restoreBlobs(blobDirectory(dir), now: clock());
        await lease.save(RestorePhase.switching);
        // Writers that looked before the gate closed have looked again.
        if (gateWait > Duration.zero) await Future<void>.delayed(gateWait);
        await lease.save(RestorePhase.switching);
        // Refused (nothing changes) if the file is gone or its key is not
        // the one held: another run took over.
        await api.ledgerCommit(fresh);
        switched = true;
      }
      await lease.save(RestorePhase.settings);
      var skipped = 0;
      var lockWasOn = false;
      try {
        reader ??= BackupReader.open(
          first.file,
          passphrase,
          currentSchema: ledgerSchemaVersion,
          currentSettingsVersion: Prefs.version,
        );
        skipped = await _restoreRecords(api, store, reader, messageOffset: lease.run.offset);
        lockWasOn = reader.meta.hints.contains('lock') && !(await prefsOf(api).read(Prefs.lock)).on;
      } on _LostLease {
        rethrow;
      } on Object catch (e) {
        debugPrint('Restore records not read: ${e.runtimeType}');
        skipped = -1;
      }
      await lease.save(RestorePhase.done, skipped: skipped < 0 ? 1 : skipped, lockWasOn: lockWasOn);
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
    if (name != null && !switched) {
      try {
        if ((await api.ledgerTarget()).name == name) switched = true;
      } on Object {
        // Unknown: the drop below leaves a file the pointer names.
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
    // Saved first: a run that lost its lease stops here, touching nothing
    // (the run that took over owns the files and the next key now).
    try {
      await lease.save(RestorePhase.failed, error: e is _Stop ? e.error : BackupError.restoreFailed);
    } on _LostLease {
      return;
    }
    if (name case final n?) {
      await _quietly(() async => api.ledgerDrop(n));
      await _quietly(() => api.ledgerDiscardNext(n));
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
  // The receipts the replaced ledger used and the restored one does not.
  // Run now: it books itself again for when the leftovers' grace ends.
  await _quietly(() => jobs.schedule(JobKind.receiptsCleanup, DateTime.now()));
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
/// one that fails a check is skipped), with the model's readings of them
/// moved the same way. Each write is idempotent, so a run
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
    // The model's readings of those messages, under their new ids; one this
    // phone already has (a restore onto the same install) is kept.
    final have = await store.read(BackupScope.readingPrefix);
    for (final e in BackupScope.readings(reader.kv(), {for (final m in ok) m.id}).entries) {
      final key = '${BackupScope.readingPrefix}${e.key + messageOffset}';
      if (have.containsKey(key)) continue;
      if (e.value.length >= 20000) {
        skipped++;
        continue;
      }
      await attempt(() => store.write(key, e.value));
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
