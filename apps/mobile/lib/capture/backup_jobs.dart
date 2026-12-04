/// The backup and restore jobs (T16, light jobs `backup` and `restore` in
/// `AiJobWorker`, ADR-002): they save how far they got as they go
/// (`BackupLog`) and resume when run again. Device only. Nothing here logs
/// a passphrase, a key, a record or a message: error types only.
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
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

/// The backup job: on "Back up now" (a run saved as waiting, the passphrase
/// in [onceSlot]) or, with automatic backups on, when one is due (the
/// passphrase in [autoSlot]). Writes the backup to a temporary file in the
/// app's storage, opens and checks it with the passphrase, copies it over
/// the chosen place (Kotlin `Documents`), and saves the result
/// (`backup:last`). Saves each phase as it goes; a run cut off (the process
/// died) is still saved as running and runs again from the start (writing
/// the file is seconds). The temporary file and a one-time passphrase never
/// outlive the run.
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
    );
    // What was written opens with the passphrase and is whole.
    final reader = BackupReader.open(temp, passphrase, currentSchema: ledgerSchemaVersion);
    try {
      reader.verify();
    } finally {
      reader.close();
    }
    await save(BackupPhase.copying);
    final int bytes;
    try {
      bytes = await api.docWrite(temp, place.uri);
    } on PlatformException catch (e) {
      debugPrint('Backup not copied: ${e.code}');
      throw const _Stop(BackupError.placeGone);
    }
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

/// The restore job: reads the backup the owner confirmed (copied into the
/// app's storage, passphrase in [restoreSlot]), checks it, writes its
/// ledger to a new file under a new Keystore-wrapped key, brings it to the
/// current schema, keeps the capture queue's next ids above the ones it
/// names, and only then switches to it (Kotlin's one commit of key and file
/// name). Until that switch the phone's ledger is the old one, untouched: a
/// failure before it drops the new file and key; a cut (the process died)
/// resumes from the saved phase. After it, the settings and feature records,
/// confirmed formats and (if the backup has them) message texts replace
/// this phone's, and the insights job runs. The old ledger file is deleted
/// after the next good open of the new one (`openLedger`).
Future<void> runRestoreJob(CaptureApi api, {DateTime Function() clock = DateTime.now, JobScheduler? scheduler}) async {
  final store = CaptureKeyValueStore(api);
  final log = BackupLog(store);
  final jobs = scheduler ?? CaptureJobScheduler(api);
  var run = await log.restore();
  if (run == null || !run.phase.running) return;
  Future<void> step(RestorePhase phase, {String? ledgerName, BackupError? error}) async {
    run = run!.copyWith(phase: phase, at: clock(), ledgerName: ledgerName, error: error);
    await log.saveRestore(run!);
  }

  final dir = await api.ledgerDirectory();
  var switched = false;
  String? name;
  try {
    final passphrase = await api.secretGet(restoreSlot) ?? (throw const _Stop(BackupError.noPassphrase));
    final BackupReader reader;
    try {
      await step(RestorePhase.verifying);
      reader = BackupReader.open(run!.file, passphrase, currentSchema: ledgerSchemaVersion);
    } on BackupException catch (e) {
      throw _Stop(_errorOf(e));
    }
    try {
      try {
        reader.verify();
      } on BackupException catch (e) {
        throw _Stop(_errorOf(e));
      }
      name = run!.ledgerName ?? 'ledger-${clock().millisecondsSinceEpoch}.db';
      switched = (await api.ledgerTarget()).name == name;
      if (!switched) {
        await step(RestorePhase.writing, ledgerName: name);
        final key = await api.ledgerKeyNext();
        final path = '$dir/$name';
        reader.restoreLedger(path, hexKey: key);
        // To the current schema now (drift's migrations), so every engine
        // opens the switched-in ledger as it is.
        final restored = await LedgerStore.openReady(
          () => NativeDatabase.createInBackground(File(path), setup: (db) => prepareLedgerConnection(db, hexKey: key)),
        );
        await restored.close();
        await api.queueReserve(reader.maxSmsEventId());
        await step(RestorePhase.switching);
        await api.ledgerCommit(name);
        switched = true;
      }
      await step(RestorePhase.settings);
      await _restoreRecords(api, store, reader);
    } finally {
      reader.close();
    }
    await step(RestorePhase.done);
    await _quietly(() => api.secretDelete(restoreSlot));
    _delete(run!.file);
    await _quietly(() => jobs.chain(JobKind.insights));
  } on Object catch (e) {
    if (switched) {
      // The phone already has the restored ledger: the rest (settings,
      // formats, messages) is finished by the next run (app start).
      debugPrint('Restore not finished: ${e.runtimeType}');
      rethrow;
    }
    debugPrint('Restore failed: ${e.runtimeType}');
    if (name != null) {
      for (final suffix in ['', '-wal', '-shm', '-journal']) {
        _delete('$dir/$name$suffix');
      }
    }
    await _quietly(api.ledgerDiscardNext);
    await step(RestorePhase.failed, error: e is _Stop ? e.error : BackupError.failed);
    await _quietly(() => api.secretDelete(restoreSlot));
    _delete(run!.file);
  }
}

BackupError _errorOf(BackupException e) => switch (e) {
  WrongPassphrase() => BackupError.wrongPassphrase,
  BackupTooNew() => BackupError.tooNew,
  BackupDamaged() => BackupError.damaged,
};

/// [BackupException] as the owner reads it (the inspect step's errors).
BackupError backupErrorOf(BackupException e) => _errorOf(e);

/// The backed-up records replace this phone's: the key-value records in
/// [BackupScope] (one missing from the backup is deleted, device-only keys
/// are never touched, whatever the backup holds), the confirmed formats
/// (each checked to read as a rule), and message texts added to the queue
/// under their ids (one already there is kept). Each write is idempotent,
/// so a run cut off repeats it.
Future<void> _restoreRecords(CaptureApi api, KeyValueStore store, BackupReader reader) async {
  final backed = {
    for (final e in BackupScope.filter(reader.kv()).entries)
      if (e.key.length <= 128 && e.value.length < 20000) e.key: e.value,
  };
  final current = BackupScope.filter(await store.read(''));
  for (final key in current.keys) {
    if (!backed.containsKey(key)) await store.delete(key);
  }
  for (final e in backed.entries) {
    if (current[e.key] != e.value) await store.write(e.key, e.value);
  }
  final rules = <String, String>{};
  for (final r in reader.rules()) {
    try {
      final rule = TemplateRule.fromJson(jsonDecode(r.json) as Map<String, Object?>);
      if (rule.id == r.id && r.id.length <= 64 && r.json.length < 20000) rules[r.id] = r.json;
    } on Object {
      // Not a rule this build reads: left out.
    }
  }
  for (final json in await api.rules()) {
    final id = _ruleId(json);
    if (id != null && !rules.containsKey(id)) await api.deleteRule(id);
  }
  for (final e in rules.entries) {
    await api.saveRule(e.key, e.value);
  }
  if (reader.messages() case final messages?) {
    for (var i = 0; i < messages.length; i += 500) {
      await api.queueRestore([
        for (final m in messages.skip(i).take(500))
          {
            'id': m.id,
            'source': m.source,
            'sender': m.sender,
            'body': m.body,
            'sentAt': m.sentAt,
            'receivedAt': m.receivedAt,
            'status': m.status,
            'result': m.resultJson,
          },
      ]);
    }
  }
}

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

/// The queue's messages (pending and read), with their readings.
Future<List<BackupMessage>> _messages(CaptureApi api) async => [
  for (final e in await api.pending(limit: 5000))
    BackupMessage(
      id: e.id,
      source: e.source,
      sender: e.sender,
      body: e.body,
      sentAt: e.sentAt.millisecondsSinceEpoch,
      receivedAt: e.receivedAt.millisecondsSinceEpoch,
      status: 'pending',
    ),
  for (final e in await api.events())
    BackupMessage(
      id: e.id,
      source: e.source,
      sender: e.sender,
      body: e.body,
      sentAt: e.sentAt.millisecondsSinceEpoch,
      receivedAt: e.receivedAt.millisecondsSinceEpoch,
      status: 'processed',
      resultJson: e.resultJson,
    ),
];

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
