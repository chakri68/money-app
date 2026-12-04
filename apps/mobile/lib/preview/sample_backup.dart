import 'dart:async';

import '../app/backup/backup_service.dart';
import '../app/backup/backup_state.dart';

/// The preview's backups (made-up, nothing written): `?backup=never` (no
/// backup yet), `running` (one being written), `restoring` (a restore
/// part way), else backed up three days
/// before [now]. A backup "runs" for a few seconds; a restore steps through
/// its phases; the passphrase `wrong passphrase` is refused.
class SampleBackup implements BackupService {
  SampleBackup(String? state, {required this.now}) {
    switch (state) {
      case 'never':
        break;
      case 'running':
        _place = _drive;
        _run = BackupRun(phase: BackupPhase.writing, updatedAt: now);
      case 'restoring':
        _place = _drive;
        _restore = RestoreRun(
          phase: RestorePhase.writing,
          file: samplePicked.path,
          updatedAt: now,
          summary: sampleSummary(now.subtract(const Duration(days: 3))),
        );
      default:
        _place = _drive;
        _last = BackupRecord(
          at: now.subtract(const Duration(days: 3, hours: 2)),
          bytes: 1288490,
          summary: sampleSummary(now.subtract(const Duration(days: 3))),
          place: _drive.name,
        );
        _auto = true;
    }
  }

  final DateTime now;
  static const _drive = BackupDestination(uri: 'content://sample/drive/1', name: 'money-backup.moneybackup');

  BackupDestination? _place;
  BackupRecord? _last;
  BackupRun? _run;
  RestoreRun? _restore;
  var _auto = false;
  var _messages = false;

  @override
  Future<BackupStatus> status() async => BackupStatus(
    place: _place,
    last: _last,
    run: _run,
    auto: _auto,
    includeMessages: _messages,
    restoring: _restore?.phase.running ?? false,
    now: now,
  );

  @override
  Future<BackupDestination?> choosePlace() async => _place = _drive;

  @override
  Future<void> backUpNow({String? passphrase}) async {
    _run = BackupRun(phase: BackupPhase.writing, updatedAt: now);
    Timer(const Duration(seconds: 3), () {
      _last = BackupRecord(at: now, bytes: 1290240, summary: sampleSummary(now), place: _drive.name);
      _run = BackupRun(phase: BackupPhase.done, updatedAt: now);
    });
  }

  @override
  Future<void> setAuto(bool on, {String? passphrase}) async => _auto = on;

  @override
  Future<void> setIncludeMessages(bool on) async => _messages = on;

  @override
  Future<PickedBackup?> pickBackup() async => samplePicked;

  @override
  Future<BackupSummary> inspect(PickedBackup file, String passphrase) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (passphrase == 'wrong passphrase') throw const BackupProblem(BackupError.wrongPassphrase);
    return sampleSummary(now.subtract(const Duration(days: 3)));
  }

  @override
  Future<void> startRestore(PickedBackup file, String passphrase, BackupSummary summary) async {
    var phase = RestorePhase.waiting;
    RestoreRun at(RestorePhase p) => RestoreRun(phase: p, file: file.path, updatedAt: now, summary: summary);
    _restore = at(phase);
    Timer.periodic(const Duration(milliseconds: 900), (t) {
      phase = RestorePhase.values[phase.index + 1];
      _restore = at(phase);
      if (phase == RestorePhase.done) t.cancel();
    });
  }

  @override
  Future<RestoreRun?> restoreStatus() async => _restore;

  @override
  Future<void> clearRestore() async {
    if (!(_restore?.phase.running ?? false)) _restore = null;
  }

  @override
  Future<void> resumeRestore() async {}
}

/// A made-up backup file, as the picker would give it.
const samplePicked = PickedBackup(
  path: '/sample/incoming.moneybackup',
  name: 'money-backup.moneybackup',
  bytes: 1288490,
);

/// What the made-up backup holds.
BackupSummary sampleSummary(DateTime at) => BackupSummary(
  createdAt: at,
  payments: 231,
  people: 6,
  splits: 14,
  groups: 2,
  entries: 9,
  settings: 18,
  appVersion: '1.0.0',
);
