import 'package:flutter/foundation.dart' show immutable;

import 'backup_state.dart';

/// What the backup screens can do (T16), without capture code: the phone's
/// `DeviceBackup` (`lib/capture/backup_device.dart`) and the preview's
/// `SampleBackup`. Each call is a short user action (a picker, a small
/// saved write, starting a job) or reads saved state; the backup and the
/// restore themselves are jobs (ADR-002).
abstract interface class BackupService {
  /// What Settings → Backup shows.
  Future<BackupStatus> status();

  /// Android's file picker: where backups go from now on (Drive, a USB
  /// stick, Downloads…). Null when cancelled.
  Future<BackupDestination?> choosePlace();

  /// Starts a backup to the chosen place. [passphrase]: the one typed for
  /// it now; null: the kept one (automatic backups on).
  Future<void> backUpNow({String? passphrase});

  /// Turns weekly backups on (keeping [passphrase], wrapped by the phone's
  /// Keystore, for them) or off (forgetting it).
  Future<void> setAuto(bool on, {String? passphrase});

  Future<void> setIncludeMessages(bool on);

  /// The picker to open a backup file; null when cancelled.
  Future<PickedBackup?> pickBackup();

  /// Opens [file] with [passphrase] and checks it: what it holds. Throws
  /// [BackupProblem] (wrong passphrase, damaged, too new).
  Future<BackupSummary> inspect(PickedBackup file, String passphrase);

  /// Starts the restore of [file] (checked by [inspect]): the job replaces
  /// what is on this phone.
  Future<void> startRestore(PickedBackup file, String passphrase, BackupSummary summary);

  /// The restore as saved (null: none started).
  Future<RestoreRun?> restoreStatus();

  /// Forgets a finished or failed restore (its screen was closed); a
  /// running one is kept.
  Future<void> clearRestore();

  /// Runs an interrupted restore again now (it would at the next start).
  Future<void> resumeRestore();
}

/// Settings → Backup's state.
@immutable
class BackupStatus {
  const BackupStatus({
    this.supported = true,
    this.place,
    this.last,
    this.run,
    this.auto = false,
    this.includeMessages = false,
    this.restoring = false,
    this.now,
  });

  /// False in the core build (no ledger to back up).
  final bool supported;
  final BackupDestination? place;
  final BackupRecord? last;
  final BackupRun? run;
  final bool auto;
  final bool includeMessages;

  /// A restore is under way (backups wait; Restore shows its progress).
  final bool restoring;

  /// When it was read (how long ago the last backup was).
  final DateTime? now;

  /// A backup is being written now (not one saved as running long ago,
  /// whose job was cut off).
  bool get running {
    final r = run;
    if (r == null || !r.phase.running) return false;
    return now == null || now!.difference(r.updatedAt) < staleRunAfter;
  }

  /// Why the latest backup stopped, if it did.
  BackupError? get error {
    final r = run;
    if (r == null) return null;
    if (r.phase == BackupPhase.failed) return r.error ?? BackupError.failed;
    if (r.phase.running && !running) return BackupError.interrupted;
    return null;
  }
}

/// A backup file the owner picked, copied into the app's storage.
@immutable
class PickedBackup {
  const PickedBackup({required this.path, required this.name, required this.bytes});
  final String path;
  final String name;
  final int bytes;
}

/// Why a backup cannot be opened ([BackupService.inspect]).
class BackupProblem implements Exception {
  const BackupProblem(this.error);
  final BackupError error;
  @override
  String toString() => 'BackupProblem(${error.name})';
}

/// "1.2 MB", "840 KB".
String sizeLabel(int bytes) {
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
  return '$bytes B';
}

/// "today", "yesterday", "3 days ago", "on 21 Nov 2026".
String agoLabel(DateTime at, DateTime now) {
  final a = DateTime(at.year, at.month, at.day);
  final n = DateTime(now.year, now.month, now.day);
  final days = n.difference(a).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 30) return '$days days ago';
  return 'on ${dateLabel(at)}';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "21 Nov 2026".
String dateLabel(DateTime at) => '${at.day} ${_months[at.month - 1]} ${at.year}';
