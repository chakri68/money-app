import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_storage/money_storage.dart';

import '../app/backup/backup_service.dart';
import '../app/backup/backup_state.dart';
import '../app/jobs/job_kind.dart';
import '../app/jobs/job_plan.dart' show dayKey;
import '../app/prefs.dart';
import 'backup_jobs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';

/// The phone's backup screens (T16) over the capture channel: pickers,
/// small saved writes, Keystore-wrapped passphrases, and starting the
/// `backup` and `restore` jobs. Device only. Passphrases pass through here
/// on their way to Kotlin's wrapped slots; none is kept in Dart or logged.
class DeviceBackup implements BackupService {
  DeviceBackup(this.api, {Prefs? prefs, JobScheduler? jobs, DateTime Function()? now})
    : prefs = prefs ?? prefsOf(api),
      jobs = jobs ?? CaptureJobScheduler(api),
      _now = now ?? DateTime.now;

  final CaptureApi api;
  final Prefs prefs;
  final JobScheduler jobs;
  final DateTime Function() _now;
  late final _log = BackupLog(CaptureKeyValueStore(api));

  @override
  Future<BackupStatus> status() async {
    try {
      if (!(await api.capabilities()).supported) return const BackupStatus(supported: false);
    } on MissingPluginException {
      return const BackupStatus(supported: false);
    }
    final values = await prefs.readAll();
    return BackupStatus(
      place: await _log.place(),
      last: await _log.last(),
      run: await _log.run(),
      auto: values.get(Prefs.backupAuto),
      includeMessages: values.get(Prefs.backupMessages),
      restoring: (await _log.restore())?.phase.running ?? false,
      now: _now(),
    );
  }

  @override
  Future<BackupDestination?> choosePlace() async {
    final picked = await api.docCreate('money-${dayKey(_now())}.moneybackup');
    if (picked == null) return null;
    final before = await _log.place();
    final place = BackupDestination(uri: picked.uri, name: picked.name);
    await _log.savePlace(place);
    if (before != null && before.uri != place.uri) {
      try {
        await api.docForget(before.uri);
      } on Object catch (e) {
        debugPrint('Old backup place kept: ${e.runtimeType}');
      }
    }
    return place;
  }

  @override
  Future<void> backUpNow({String? passphrase}) async {
    if (passphrase != null) await api.secretPut(onceSlot, await api.textNfc(passphrase));
    await _log.saveRun(BackupRun(phase: BackupPhase.waiting, updatedAt: _now()));
    await jobs.schedule(JobKind.backup, _now());
  }

  @override
  Future<void> setAuto(bool on, {String? passphrase}) async {
    if (on) {
      if (passphrase == null) throw ArgumentError('a passphrase is needed for automatic backups');
      await api.secretPut(autoSlot, await api.textNfc(passphrase));
      await prefs.write(Prefs.backupAuto, true);
    } else {
      // The kept passphrase goes first: never kept with weekly backups off.
      await api.secretDelete(autoSlot);
      await prefs.write(Prefs.backupAuto, false);
    }
    await planAutoBackup(jobs, on: on, last: await _log.last(), now: _now());
  }

  @override
  Future<void> setIncludeMessages(bool on) => prefs.write(Prefs.backupMessages, on);

  @override
  Future<PickedBackup?> pickBackup() async {
    final picked = await api.docOpen();
    return picked == null ? null : PickedBackup(path: picked.path, name: picked.name, bytes: picked.bytes);
  }

  @override
  Future<BackupSummary> inspect(PickedBackup file, String typed) async {
    final path = file.path;
    final passphrase = await api.textNfc(typed);
    // The key derivation takes a moment: off the UI isolate.
    final outcome = await Isolate.run(() {
      try {
        final reader = BackupReader.open(
          path,
          passphrase,
          currentSchema: ledgerSchemaVersion,
          currentSettingsVersion: Prefs.version,
        );
        try {
          reader.verify();
          return (backupSummaryOf(reader.meta), null);
        } finally {
          reader.close();
        }
      } on BackupException catch (e) {
        return (null, backupErrorOf(e));
      }
    });
    if (outcome.$2 case final error?) throw BackupProblem(error);
    return outcome.$1!;
  }

  @override
  Future<void> startRestore(PickedBackup file, String passphrase, BackupSummary summary) async {
    final dir = await api.ledgerDirectory();
    final kept = File(restoreFilePath(dir));
    await kept.parent.create(recursive: true);
    // Out of the cache (the system may clear it) into the app's own files.
    await File(file.path).copy(kept.path);
    await api.secretPut(restoreSlot, await api.textNfc(passphrase));
    await _log.saveRestore(
      RestoreRun(phase: RestorePhase.waiting, file: kept.path, updatedAt: _now(), summary: summary),
    );
    await jobs.schedule(JobKind.restore, _now());
    try {
      await File(file.path).delete();
    } on Object {
      // The cache copy goes with the cache.
    }
  }

  @override
  Future<RestoreRun?> restoreStatus() => _log.restore();

  @override
  Future<void> clearRestore() async {
    if ((await _log.restore())?.phase.running ?? false) return;
    await _log.clearRestore();
  }

  @override
  Future<void> resumeRestore() => jobs.schedule(JobKind.restore, _now());
}

/// App start (UI engine): a backup or restore saved as running whose job
/// was lost runs again, and the automatic backup is scheduled from the
/// settings. What no running job needs goes: a restore's passphrase and
/// kept file once it ended, the weekly passphrase with weekly backups off.
/// Never throws.
Future<void> resumeBackups(CaptureApi api, {Prefs? prefs, JobScheduler? jobs, DateTime Function()? now}) async {
  final scheduler = jobs ?? CaptureJobScheduler(api);
  final clock = now ?? DateTime.now;
  final log = BackupLog(CaptureKeyValueStore(api));
  try {
    final restore = await log.restore();
    if (restore?.phase.running ?? false) {
      await scheduler.schedule(JobKind.restore, clock());
    } else {
      await api.secretDelete(restoreSlot);
      final kept = File(restoreFilePath(await api.ledgerDirectory()));
      if (kept.existsSync()) kept.deleteSync();
    }
    if ((await log.run())?.phase.running ?? false) await scheduler.schedule(JobKind.backup, clock());
    final auto = await (prefs ?? prefsOf(api)).read(Prefs.backupAuto);
    if (!auto) await api.secretDelete(autoSlot);
    await planAutoBackup(scheduler, on: auto, last: await log.last(), now: clock());
  } on Object catch (e) {
    debugPrint('Backups not resumed: ${e.runtimeType}');
  }
}
