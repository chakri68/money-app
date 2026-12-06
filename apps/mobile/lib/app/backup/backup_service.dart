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

  /// Android's file picker, twice: the pair of documents backups go to from
  /// now on (Drive, a USB stick, Downloads…; [BackupPlace]). Null when
  /// either pick was cancelled; throws [BackupProblem] when the same file
  /// was picked twice.
  Future<BackupPlace?> choosePlace();

  /// Starts a backup to the chosen place. [passphrase]: the one typed for
  /// it now; null: the kept one (automatic backups on).
  Future<void> backUpNow({String? passphrase});

  /// Turns weekly backups on (keeping [passphrase], wrapped by the phone's
  /// Keystore, for them) or off (forgetting it).
  Future<void> setAuto(bool on, {String? passphrase});

  Future<void> setIncludeMessages(bool on);

  /// Whether backups carry the payments' receipts (T19).
  Future<void> setIncludeReceipts(bool on);

  /// The picker to open backup files (one, or both of a pair); empty when
  /// cancelled. Throws [BackupProblem] for more than two.
  Future<List<PickedBackup>> pickBackups();

  /// Opens each of [files] with [passphrase] and checks it: the newest one
  /// that opens and checks out, with what it holds. Throws [BackupProblem]
  /// (wrong passphrase, damaged, too new) when none does.
  Future<InspectedBackup> inspect(List<PickedBackup> files, String passphrase);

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
    this.a,
    this.b,
    this.run,
    this.auto = false,
    this.includeMessages = false,
    this.includeReceipts = true,
    this.receipts,
    this.restoring = false,
    this.now,
  });

  /// False in the core build (no ledger to back up).
  final bool supported;
  final BackupPlace? place;

  /// The good backup in each document of the pair.
  final BackupRecord? a;
  final BackupRecord? b;

  /// The newer of the two.
  BackupRecord? get last {
    if (a == null || b == null) return a ?? b;
    return newerBackup(b!.summary, a!.summary) ? b : a;
  }

  /// The document the next backup replaces.
  BackupSlot get next => nextBackupSlot(a, b);

  /// Its name, if a place is chosen.
  String? get nextName => place?.of(next).name;
  final BackupRun? run;
  final bool auto;
  final bool includeMessages;
  final bool includeReceipts;

  /// The receipts payments use now (how many, their bytes): what a backup
  /// with receipts carries; null when unknown.
  final ({int count, int bytes})? receipts;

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

/// The backup a restore would use ([BackupService.inspect]): the newest of
/// the picked files that opened, and what happened to the others.
@immutable
class InspectedBackup {
  const InspectedBackup({required this.file, required this.summary, this.older = const [], this.unopened = const []});
  final PickedBackup file;
  final BackupSummary summary;

  /// Picked files that opened but are older (not used).
  final List<PickedBackup> older;

  /// Picked files that did not open with the passphrase or did not check out.
  final List<PickedBackup> unopened;

  /// One line about the other picked file, if any.
  String? get othersLine {
    if (older.isNotEmpty) return '${older.first.name} is an older backup, so this newer one is used.';
    if (unopened.isNotEmpty) return "${unopened.first.name} didn't open with this passphrase, so this one is used.";
    return null;
  }
}

/// The newest of the [opened] backups (the highest backup counter that
/// opened, [newerBackup]), with the
/// others as older and [unopened] as they were.
InspectedBackup newestBackup(List<(PickedBackup, BackupSummary)> opened, List<PickedBackup> unopened) {
  final sorted = [...opened]
    ..sort(
      (x, y) => newerBackup(x.$2, y.$2)
          ? -1
          : newerBackup(y.$2, x.$2)
          ? 1
          : 0,
    );
  return InspectedBackup(
    file: sorted.first.$1,
    summary: sorted.first.$2,
    older: [for (final o in sorted.skip(1)) o.$1],
    unopened: unopened,
  );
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
