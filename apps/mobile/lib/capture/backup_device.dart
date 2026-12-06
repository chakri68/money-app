import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_storage/money_storage.dart';

import '../app/backup/backup_service.dart';
import '../app/backup/backup_state.dart';
import '../app/jobs/job_kind.dart';
import '../app/prefs.dart';
import 'backup_jobs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'receipt_jobs.dart' show receiptsInUse;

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
      a: await _log.slot(BackupSlot.a),
      b: await _log.slot(BackupSlot.b),
      run: await _log.run(),
      auto: values.get(Prefs.backupAuto),
      includeMessages: values.get(Prefs.backupMessages),
      includeReceipts: values.get(Prefs.backupReceipts),
      receipts: await receiptsInUse(api),
      restoring: (await _log.restore())?.phase.running ?? false,
      now: _now(),
    );
  }

  @override
  Future<BackupPlace?> choosePlace() async {
    final picked = <BackupDestination>[];
    Future<void> forgetPicked() async {
      for (final d in picked) {
        await _forget(d.uri);
      }
    }

    for (final slot in BackupSlot.values) {
      final doc = await api.docCreate(BackupPlace.names[slot]!);
      if (doc == null) {
        await forgetPicked();
        return null;
      }
      picked.add(BackupDestination(uri: doc.uri, name: doc.name));
    }
    if (picked[0].uri == picked[1].uri) {
      await forgetPicked();
      throw const BackupProblem(BackupError.samePlace);
    }
    final before = await _log.place();
    final place = BackupPlace(a: picked[0], b: picked[1]);
    await _log.savePlace(place);
    for (final old in [?before?.a, ?before?.b]) {
      if (old.uri != place.a.uri && old.uri != place.b.uri) await _forget(old.uri);
    }
    return place;
  }

  Future<void> _forget(String uri) async {
    try {
      await api.docForget(uri);
    } on Object catch (e) {
      debugPrint('Old backup place kept: ${e.runtimeType}');
    }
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
  Future<void> setIncludeReceipts(bool on) => prefs.write(Prefs.backupReceipts, on);

  @override
  Future<List<PickedBackup>> pickBackups() async {
    try {
      final picked = await api.docOpen();
      return [for (final p in picked ?? const []) PickedBackup(path: p.path, name: p.name, bytes: p.bytes)];
    } on PlatformException catch (e) {
      if (e.code == 'TOO_MANY') throw const BackupProblem(BackupError.tooMany);
      rethrow;
    }
  }

  @override
  Future<InspectedBackup> inspect(List<PickedBackup> files, String typed) async {
    final passphrase = await api.textNfc(typed);
    final opened = <(PickedBackup, BackupSummary)>[];
    final unopened = <PickedBackup>[];
    BackupError? error;
    for (final file in files) {
      final path = file.path;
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
      if (outcome.$1 case final summary?) {
        opened.add((file, summary));
      } else {
        unopened.add(file);
        error = _worse(error, outcome.$2!);
      }
    }
    if (opened.isEmpty) throw BackupProblem(error ?? BackupError.damaged);
    return newestBackup(opened, unopened);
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

/// The error to show when no picked file opened: a newer app is needed
/// before a wrong passphrase, which comes before damage.
BackupError _worse(BackupError? a, BackupError b) {
  const order = [BackupError.tooNew, BackupError.wrongPassphrase, BackupError.damaged];
  if (a == null) return b;
  final ia = order.indexOf(a), ib = order.indexOf(b);
  return (ib >= 0 && (ia < 0 || ib < ia)) ? b : a;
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
