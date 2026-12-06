import 'dart:async';

import '../app/backup/backup_service.dart';
import '../app/backup/backup_state.dart';

/// The preview's backups (made-up, nothing written): `?backup=never` (no
/// backup yet), `running` (one being written), `restoring` (a restore
/// part way), `restored` (a restore done, from a phone whose app lock was
/// on), else backed up to A three days before [now] and to B ten days
/// before. A backup "runs" for a few seconds and replaces the older one; a
/// restore steps through its phases; the passphrase `wrong passphrase` is
/// refused.
class SampleBackup implements BackupService {
  SampleBackup(String? state, {required this.now}) {
    switch (state) {
      case 'never':
        break;
      case 'running':
        _place = _drive;
        _run = BackupRun(phase: BackupPhase.writing, updatedAt: now);
      case 'restoring' || 'restored':
        _place = _drive;
        _restore = RestoreRun(
          phase: state == 'restoring' ? RestorePhase.writing : RestorePhase.done,
          file: samplePicked.path,
          updatedAt: now,
          summary: sampleSummary(now.subtract(const Duration(days: 3))),
          lockWasOn: state == 'restored',
        );
      default:
        _place = _drive;
        _a = _record(BackupSlot.a, now.subtract(const Duration(days: 3, hours: 2)));
        _b = _record(BackupSlot.b, now.subtract(const Duration(days: 10, hours: 2)));
        _auto = true;
    }
  }

  final DateTime now;
  static const _drive = BackupPlace(
    a: BackupDestination(uri: 'content://sample/drive/a', name: 'Money backup A.moneybackup'),
    b: BackupDestination(uri: 'content://sample/drive/b', name: 'Money backup B.moneybackup'),
  );

  BackupPlace? _place;
  BackupRecord? _a;
  BackupRecord? _b;
  BackupRun? _run;
  RestoreRun? _restore;
  var _auto = false;
  var _messages = false;
  var _receipts = true;

  BackupRecord _record(BackupSlot slot, DateTime at) =>
      BackupRecord(at: at, bytes: 1288490, summary: sampleSummary(at), place: _drive.of(slot).name, slot: slot);

  @override
  Future<BackupStatus> status() async => BackupStatus(
    place: _place,
    a: _a,
    b: _b,
    run: _run,
    auto: _auto,
    includeMessages: _messages,
    includeReceipts: _receipts,
    receipts: (count: 3, bytes: 1394000),
    restoring: _restore?.phase.running ?? false,
    now: now,
  );

  @override
  Future<BackupPlace?> choosePlace() async {
    _a = _b = null;
    return _place = _drive;
  }

  @override
  Future<void> backUpNow({String? passphrase}) async {
    _run = BackupRun(phase: BackupPhase.writing, updatedAt: now);
    final slot = nextBackupSlot(_a, _b);
    Timer(const Duration(seconds: 3), () {
      if (slot == BackupSlot.a) {
        _a = _record(slot, now);
      } else {
        _b = _record(slot, now);
      }
      _run = BackupRun(phase: BackupPhase.done, updatedAt: now);
    });
  }

  @override
  Future<void> setAuto(bool on, {String? passphrase}) async => _auto = on;

  @override
  Future<void> setIncludeMessages(bool on) async => _messages = on;

  @override
  Future<void> setIncludeReceipts(bool on) async => _receipts = on;

  @override
  Future<List<PickedBackup>> pickBackups() async => const [samplePicked, sampleOlder];

  @override
  Future<InspectedBackup> inspect(List<PickedBackup> files, String passphrase) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (passphrase == 'wrong passphrase') throw const BackupProblem(BackupError.wrongPassphrase);
    return sampleInspected(now);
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

/// Made-up backup files, as the picker would give them: the pair.
const samplePicked = PickedBackup(
  path: '/sample/incoming-0.moneybackup',
  name: 'Money backup A.moneybackup',
  bytes: 1288490,
);
const sampleOlder = PickedBackup(
  path: '/sample/incoming-1.moneybackup',
  name: 'Money backup B.moneybackup',
  bytes: 1251328,
);

/// The pair opened with the right passphrase: A is the newer.
InspectedBackup sampleInspected(DateTime now) => newestBackup([
  (samplePicked, sampleSummary(now.subtract(const Duration(days: 3)))),
  (sampleOlder, sampleSummary(now.subtract(const Duration(days: 10)))),
], const []);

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
