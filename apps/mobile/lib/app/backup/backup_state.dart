/// Backup and restore (T16, F9): what is saved about them, what goes into a
/// backup, and when one is due. Capture-free (the preview shows it); the
/// file itself is `packages/storage` (`writeBackup`, `BackupReader`) and the
/// jobs that use it are `lib/capture/backup_jobs.dart` (ADR-002: screens only
/// start them and show what they saved here).
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show immutable;

import '../jobs/job_kind.dart';
import '../jobs/job_plan.dart' show dayKey;
import '../kv.dart';
import '../nudges/nudge.dart';
import '../routes.dart';

/// Which key-value records a backup carries (and a restore replaces): the
/// settings and the features' own records. Device-only state stays out:
/// job runs, the nudge log, waiting notification taps, the widget's
/// figure, the model's proposals (tied to this phone's queue), the model's
/// readings unless message texts go in ([BackupScope.readingPrefix]),
/// backup state itself, and the settings that describe this phone rather
/// than the owner (the backup place and its automatic schedule, whether
/// the notification permission was asked, first-run setup, and this
/// phone's security: the app lock, privacy mode and hiding in Recents; a
/// lock restored onto a phone without its screen lock set up could not be
/// opened as the owner expects, so each phone sets its own).
abstract final class BackupScope {
  /// Carried: every setting, who was reminded when, what auto-settle did,
  /// which payments were scored for unusual charges (so a restore does not
  /// alert again, T17), and the payments the owner labelled (quick labels,
  /// T20: their choice, as a category is), and the items of splits by a
  /// receipt's items (F2: the owner's edited items and who had what), and
  /// the statement names pass's answers (F4g: `stmtname:<row id>`, keyed by
  /// the row's content key, so a restore applies them without asking the
  /// model again for thousands of rows). The owner's notes on payments
  /// (F5) are not records here: they are ledger rows (`payment_notes`), and
  /// a backup carries the whole ledger.
  static const included = ['settings:', 'reminded:', 'payback:', 'alert:', 'label:', 'itemSplit:', 'stmtname:'];

  /// Kept on the phone, whatever a backup holds.
  static const deviceOnly = [
    'settings:backup.',
    'settings:nudges.asked',
    'settings:setup',
    'settings:lock',
    'settings:privacyMode',
    'settings:security.',
    'nudge:',
    'job:',
    'widget:',
    'nudgeAction:',
    'backup:',
    'restore:',
    // The model's readings: carried with message texts, see [readingPrefix].
    'read:',
    'proposal:',
    'selftest:',
    // Ask's questions (T18): may be sensitive, and describe one phone's use.
    'ask:',
    // Statement import (F4): the decide job's run record (`statement:run`)
    // is this phone's progress; the imports themselves are in the ledger.
    'statement:',
    // Receipts being added (T19): uris of this phone's pickers and cache.
    'receiptImport:',
    // Receipts' readings (F2): the model's, like `read:`; read again on a
    // phone that wants them (the owner's edited items travel in itemSplit:).
    'receiptRead:',
    // Notes for the model (F3): the last try names payees and amounts, and
    // a re-read request is this phone's queue (the notes themselves are a
    // setting and go in).
    'modelNotes:',
    // The names pass's "done for these imports" marker (F4g): this phone's
    // progress; after a restore the pass looks once and applies the saved
    // answers without a call.
    'statementNames:',
  ];

  /// The model's readings (ADR-003: `read:<message id>`). Not in [included]
  /// ([filter] never takes them): they travel only with the message texts
  /// they read, since a reading without its message is no use, and a restore
  /// moves each to its message's new id. A reading takes the phone's model
  /// minutes to make, so a restore must not throw them away (v1.0.0: every
  /// payment fell back to the plain parser after a restore).
  static const readingPrefix = 'read:';

  /// The readings in [entries] of the messages [messageIds], by message id.
  static Map<int, String> readings(Map<String, String> entries, Set<int> messageIds) => {
    for (final e in entries.entries)
      if (e.key.startsWith(readingPrefix))
        if (int.tryParse(e.key.substring(readingPrefix.length)) case final id? when messageIds.contains(id)) id: e.value,
  };

  /// Whether [key] goes into a backup (and is replaced by a restore). A key
  /// under no listed prefix stays out: a new record must be classified here
  /// (a test lists every prefix the app writes).
  static bool includes(String key) =>
      included.any(key.startsWith) && !deviceOnly.any((p) => key == p || key.startsWith(p));

  /// [entries] without what stays on the phone.
  static Map<String, String> filter(Map<String, String> entries) => {
    for (final e in entries.entries)
      if (includes(e.key)) e.key: e.value,
  };
}

/// One backup document the owner picked in Android's file picker (Drive, a
/// USB stick, Downloads…), written again by later backups.
@immutable
class BackupDestination {
  const BackupDestination({required this.uri, required this.name});
  final String uri;

  /// The file's name as the picker showed it.
  final String name;

  Map<String, Object?> toJson() => {'uri': uri, 'name': name};

  static BackupDestination? fromJson(Object? j) => switch (j) {
    {'uri': final String uri, 'name': final String name} when uri.isNotEmpty => BackupDestination(uri: uri, name: name),
    _ => null,
  };

  @override
  bool operator ==(Object other) => other is BackupDestination && other.uri == uri && other.name == name;
  @override
  int get hashCode => Object.hash(uri, name);
}

/// The two documents of a [BackupPlace].
enum BackupSlot {
  a,
  b;

  BackupSlot get other => this == a ? b : a;
}

/// Where backups go: two documents the owner picked once (A and B, side by
/// side), written in turn. Each backup replaces the older of the two (or
/// one never written), and is read back before it counts, so the newest
/// good backup is never the one being written: a cut-off or bad write
/// leaves the other one whole at the place.
@immutable
class BackupPlace {
  const BackupPlace({required this.a, required this.b});
  final BackupDestination a;
  final BackupDestination b;

  BackupDestination of(BackupSlot slot) => slot == BackupSlot.a ? a : b;

  /// The file names the picker suggests.
  static const names = {BackupSlot.a: 'Money backup A.moneybackup', BackupSlot.b: 'Money backup B.moneybackup'};

  Map<String, Object?> toJson() => {'a': a.toJson(), 'b': b.toJson()};

  static BackupPlace? fromJson(Object? j) => switch (j) {
    {'a': final a, 'b': final b} => switch ((BackupDestination.fromJson(a), BackupDestination.fromJson(b))) {
      (final a?, final b?) when a.uri != b.uri => BackupPlace(a: a, b: b),
      _ => null,
    },
    _ => null,
  };

  @override
  bool operator ==(Object other) => other is BackupPlace && other.a == a && other.b == b;
  @override
  int get hashCode => Object.hash(a, b);
}

/// Which document of the pair the next backup writes: one never written
/// (A first), else the older ([newerBackup]).
BackupSlot nextBackupSlot(BackupRecord? a, BackupRecord? b) {
  if (a == null) return BackupSlot.a;
  if (b == null) return BackupSlot.b;
  return newerBackup(a.summary, b.summary) ? BackupSlot.b : BackupSlot.a;
}

/// Whether [x] is newer than [y]: the higher backup counter
/// ([BackupSummary.sequence]), never the clock (a phone's clock can move
/// back); the time only between backups without a counter.
bool newerBackup(BackupSummary x, BackupSummary y) =>
    x.sequence != y.sequence ? x.sequence > y.sequence : x.createdAt.isAfter(y.createdAt);

/// What a backup holds, as the owner reads it (from the file's meta).
@immutable
class BackupSummary {
  const BackupSummary({
    required this.createdAt,
    this.payments = 0,
    this.people = 0,
    this.splits = 0,
    this.groups = 0,
    this.entries = 0,
    this.settings = 0,
    this.messages,
    this.receipts = 0,
    this.appVersion = '',
    this.sequence = 0,
  });

  final DateTime createdAt;
  final int payments;
  final int people;
  final int splits;
  final int groups;

  /// Payments entered by hand.
  final int entries;

  /// Settings and feature records.
  final int settings;

  /// Message texts, or null when the backup was made without them.
  final int? messages;

  /// Receipts (photos, PDFs) in it (T19).
  final int receipts;
  final String appVersion;

  /// The backup counter it was made with (BackupLog.nextSequence); 0: unknown.
  final int sequence;

  /// "231 payments · 6 people · 14 splits · 2 groups".
  String get line => [
    _n(payments, 'payment'),
    if (people > 0) _n(people, 'person', 'people'),
    if (splits > 0) _n(splits, 'split'),
    if (groups > 0) _n(groups, 'group'),
    if (receipts > 0) _n(receipts, 'receipt'),
    if (messages case final m?) _n(m, 'message text'),
  ].join(' · ');

  static String _n(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';

  Map<String, Object?> toJson() => {
    'at': createdAt.millisecondsSinceEpoch,
    'payments': payments,
    'people': people,
    'splits': splits,
    'groups': groups,
    'entries': entries,
    'settings': settings,
    'messages': messages,
    if (receipts > 0) 'receipts': receipts,
    'app': appVersion,
    if (sequence > 0) 'seq': sequence,
  };

  static BackupSummary? fromJson(Object? j) {
    if (j is! Map || j['at'] is! int) return null;
    int n(String k) => switch (j[k]) {
      final int v when v >= 0 => v,
      _ => 0,
    };
    return BackupSummary(
      createdAt: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      payments: n('payments'),
      people: n('people'),
      splits: n('splits'),
      groups: n('groups'),
      entries: n('entries'),
      settings: n('settings'),
      messages: switch (j['messages']) {
        final int m => m,
        _ => null,
      },
      receipts: n('receipts'),
      appVersion: j['app'] is String ? j['app'] as String : '',
      sequence: n('seq'),
    );
  }
}

/// A backup that was written, checked, copied to its document and read
/// back there: one per document of the pair ([slot]).
@immutable
class BackupRecord {
  const BackupRecord({
    required this.at,
    required this.bytes,
    required this.summary,
    required this.place,
    this.slot = BackupSlot.a,
  });
  final DateTime at;
  final int bytes;
  final BackupSummary summary;

  /// The document's name (as the picker showed it).
  final String place;
  final BackupSlot slot;

  Map<String, Object?> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'bytes': bytes,
    'summary': summary.toJson(),
    'place': place,
    'slot': slot.name,
  };

  static BackupRecord? fromJson(Object? j) => switch (j) {
    {'at': final int at, 'bytes': final int bytes, 'place': final String place} => switch (BackupSummary.fromJson(
      (j as Map)['summary'],
    )) {
      final summary? => BackupRecord(
        at: DateTime.fromMillisecondsSinceEpoch(at),
        bytes: bytes,
        summary: summary,
        place: place,
        slot: BackupSlot.values.asNameMap()[j['slot']] ?? BackupSlot.a,
      ),
      null => null,
    },
    _ => null,
  };
}

/// Why a backup or restore stopped, in words the owner can act on.
enum BackupError {
  noPassphrase('The passphrase is needed again. Back up now to type it.'),
  noPlace('Choose where backups go first.'),
  nothingYet('Nothing to back up yet.'),
  wrongPassphrase("That passphrase doesn't open this backup."),
  damaged('This file is damaged or not a Money backup.'),
  tooNew('This backup is from a newer version of Money. Update the app first.'),
  placeGone("Couldn't write to the backup place. Choose it again."),
  notSaved("The new backup didn't check out after writing. Your other backup there is untouched; try again."),
  samePlace('Pick two different files: each backup replaces the older one.'),
  tooMany('Pick at most two files: Money backup A and B.'),
  fewerPayments(
    'Skipped: it would have far fewer payments than the last backup. Back up now to replace that one anyway.',
  ),
  interrupted('It was interrupted. Try again.'),
  failed("Something went wrong. Nothing was changed; try again."),
  restoring('A restore is running. Back up once it has finished.'),
  restoreFailed("Something went wrong. What was on this phone is unchanged; try again.");

  const BackupError(this.message);
  final String message;
}

/// How far a backup job got (saved as it goes, `backup:run`).
enum BackupPhase {
  /// "Back up now" was pressed; the job has not started yet.
  waiting,
  writing,
  copying,
  done,
  failed;

  bool get running => this == waiting || this == writing || this == copying;
}

/// The latest backup run (requested, running, done or failed).
@immutable
class BackupRun {
  const BackupRun({required this.phase, required this.updatedAt, this.error});
  final BackupPhase phase;
  final DateTime updatedAt;
  final BackupError? error;

  Map<String, Object?> toJson() => {'phase': phase.name, 'at': updatedAt.millisecondsSinceEpoch, 'error': ?error?.name};

  static BackupRun? fromJson(Object? j) => switch (j) {
    {'phase': final String p, 'at': final int at} when BackupPhase.values.asNameMap()[p] != null => BackupRun(
      phase: BackupPhase.values.byName(p),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(at),
      error: BackupError.values.asNameMap()[(j as Map)['error']],
    ),
    _ => null,
  };
}

/// How far a restore got (saved as it goes, `restore:run`). Up to
/// [switching] the phone's ledger is the old one, untouched; from
/// [settings] on it is the restored one.
enum RestorePhase {
  /// Confirmed; the job has not started yet.
  waiting,
  verifying,
  writing,
  switching,
  settings,
  done,
  failed;

  bool get running => index < done.index;
}

/// A restore: the backup it reads (a copy in the app's storage), the new
/// ledger file it writes, and how far it got.
@immutable
class RestoreRun {
  const RestoreRun({
    required this.phase,
    required this.file,
    required this.updatedAt,
    this.summary,
    this.ledgerName,
    this.error,
    this.owner,
    this.attempts = 0,
    this.skipped = 0,
    this.offset = 0,
    this.lockWasOn = false,
  });
  final RestorePhase phase;
  final String file;

  /// When the run last saved (its lease's heartbeat).
  final DateTime updatedAt;
  final BackupSummary? summary;

  /// The ledger file this attempt writes (a new name for each attempt).
  final String? ledgerName;
  final BackupError? error;

  /// The job run holding the restore ([restoreLease]); null: none yet.
  final String? owner;

  /// How many job runs took it on; past [restoreMaxAttempts] it ends.
  final int attempts;

  /// Settings, formats or messages that could not be put back (the restore
  /// still finished).
  final int skipped;

  /// How far the backup's `sms:<id>` message ids were moved (a backup from
  /// another install), for its message texts too.
  final int offset;

  /// The backup's phone had the app lock on and this one has it off: the
  /// done page suggests turning it on (each phone sets its own).
  final bool lockWasOn;

  /// Whether [now] is past the holder's lease (it died, or never started).
  bool leaseOver(DateTime now) => owner == null || !now.isBefore(updatedAt.add(restoreLease));

  /// Saved as running but not heard from for [staleRunAfter]: interrupted.
  bool stale(DateTime now) => phase.running && now.difference(updatedAt) > staleRunAfter;

  RestoreRun copyWith({
    required RestorePhase phase,
    required DateTime at,
    String? ledgerName,
    BackupError? error,
    String? owner,
    int? attempts,
    int? skipped,
    int? offset,
    bool? lockWasOn,
  }) => RestoreRun(
    phase: phase,
    file: file,
    updatedAt: at,
    summary: summary,
    ledgerName: ledgerName ?? this.ledgerName,
    error: error,
    owner: owner ?? this.owner,
    attempts: attempts ?? this.attempts,
    skipped: skipped ?? this.skipped,
    offset: offset ?? this.offset,
    lockWasOn: lockWasOn ?? this.lockWasOn,
  );

  Map<String, Object?> toJson() => {
    'phase': phase.name,
    'file': file,
    'at': updatedAt.millisecondsSinceEpoch,
    'summary': ?summary?.toJson(),
    'ledger': ?ledgerName,
    'error': ?error?.name,
    'owner': ?owner,
    if (attempts > 0) 'attempts': attempts,
    if (skipped > 0) 'skipped': skipped,
    if (offset > 0) 'offset': offset,
    if (lockWasOn) 'lockWasOn': true,
  };

  static RestoreRun? fromJson(Object? j) => switch (j) {
    {'phase': final String p, 'file': final String file, 'at': final int at}
        when RestorePhase.values.asNameMap()[p] != null =>
      RestoreRun(
        phase: RestorePhase.values.byName(p),
        file: file,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(at),
        summary: BackupSummary.fromJson((j as Map)['summary']),
        ledgerName: switch (j['ledger']) {
          final String n => n,
          _ => null,
        },
        error: BackupError.values.asNameMap()[j['error']],
        owner: switch (j['owner']) {
          final String o => o,
          _ => null,
        },
        attempts: switch (j['attempts']) {
          final int n when n >= 0 => n,
          _ => 0,
        },
        skipped: switch (j['skipped']) {
          final int n when n >= 0 => n,
          _ => 0,
        },
        offset: switch (j['offset']) {
          final int n when n >= 0 => n,
          _ => 0,
        },
        lockWasOn: j['lockWasOn'] == true,
      ),
    _ => null,
  };
}

/// A restore run holds the restore this long after its last save; a run
/// that stops saving (the process died) is taken over after it.
const restoreLease = Duration(minutes: 2);

/// Job runs a restore may take; then it ends (done when already switched,
/// else failed), so it never runs for ever.
const restoreMaxAttempts = 3;

/// The saved backup state, in the shared encrypted store: the place
/// (`backup:place`, the pair of documents), the good backup in each
/// (`backup:last.a`, `backup:last.b`), the latest run
/// (`backup:run`) and the restore (`restore:run`). Each key has one writer
/// at a time: the screen writes the place and a request, the job the rest
/// (a restore job holds `restore:run` by compare-and-set, [restoreLease]).
/// `backup:install` is this install's random id ([installId]).
class BackupLog {
  const BackupLog(this._store);
  final KeyValueStore _store;

  static const placeKey = 'backup:place';
  static String lastKey(BackupSlot slot) => 'backup:last.${slot.name}';
  static const runKey = 'backup:run';
  static const restoreKey = 'restore:run';
  static const installKey = 'backup:install';
  static const sequenceKey = 'backup:sequence';

  Future<Object?> _read(String key) async {
    final stored = (await _store.read(key))[key];
    if (stored == null) return null;
    try {
      return jsonDecode(stored);
    } on FormatException {
      return null;
    }
  }

  Future<void> _write(String key, Map<String, Object?> json) => _store.write(key, jsonEncode(json));

  Future<BackupPlace?> place() async => BackupPlace.fromJson(await _read(placeKey));

  /// A new pair: what was saved about the old documents goes.
  Future<void> savePlace(BackupPlace place) async {
    await _write(placeKey, place.toJson());
    for (final s in BackupSlot.values) {
      await _store.delete(lastKey(s));
    }
  }

  /// The good backup in [slot]'s document, if any.
  Future<BackupRecord?> slot(BackupSlot slot) async {
    final r = BackupRecord.fromJson(await _read(lastKey(slot)));
    return r?.slot == slot ? r : null;
  }

  /// The newer of the two good backups.
  Future<BackupRecord?> last() async {
    final (a, b) = (await slot(BackupSlot.a), await slot(BackupSlot.b));
    if (a == null || b == null) return a ?? b;
    return newerBackup(b.summary, a.summary) ? b : a;
  }

  /// The next backup counter: one more than any this phone gave or either
  /// document holds, saved before the backup is written (a run cut off
  /// uses its number up).
  Future<int> nextSequence() async {
    final saved = switch (await _read(sequenceKey)) {
      final int n when n > 0 => n,
      _ => 0,
    };
    var top = saved;
    for (final s in BackupSlot.values) {
      final r = await slot(s);
      if (r != null && r.summary.sequence > top) top = r.summary.sequence;
    }
    await _store.write(sequenceKey, jsonEncode(top + 1));
    return top + 1;
  }

  Future<void> saveLast(BackupRecord record) => _write(lastKey(record.slot), record.toJson());

  /// [slot]'s document is about to be written: what it held no longer counts.
  Future<void> clearSlot(BackupSlot slot) => _store.delete(lastKey(slot));

  Future<BackupRun?> run() async => BackupRun.fromJson(await _read(runKey));
  Future<void> saveRun(BackupRun run) => _write(runKey, run.toJson());

  Future<RestoreRun?> restore() async => RestoreRun.fromJson(await _read(restoreKey));
  Future<void> saveRestore(RestoreRun run) => _write(restoreKey, run.toJson());
  Future<void> clearRestore() => _store.delete(restoreKey);
}

/// This install's id: random, made once, device-only (`backup:install`):
/// written into each backup, so a restore knows whether the backup's
/// `sms:<id>` message ids are this phone's queue's own.
Future<String> installId(KeyValueStore store) async {
  String? read(String? json) {
    try {
      return switch (json == null ? null : jsonDecode(json)) {
        final String id when id.isNotEmpty => id,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  Future<String?> saved() async => read((await store.read(BackupLog.installKey))[BackupLog.installKey]);
  if (await saved() case final id?) return id;
  final r = Random.secure();
  final made = [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  if (await store.update(BackupLog.installKey, null, jsonEncode(made))) return made;
  return await saved() ?? made;
}

/// A run saved as running this long ago was cut off (the process died
/// before WorkManager ran it again): shown as interrupted, not running.
const staleRunAfter = Duration(minutes: 20);

/// Automatic backups come this often.
const autoBackupEvery = Duration(days: 7);

/// A failed automatic backup is tried again this much later.
const autoBackupRetry = Duration(days: 1);

/// When the next automatic backup runs, given the last good one: a week
/// after it, or now (never backed up, or overdue).
DateTime nextAutoBackupAt(DateTime? last, DateTime now) {
  if (last == null) return now;
  final due = last.add(autoBackupEvery);
  return due.isAfter(now) ? due : now;
}

/// Schedules (or cancels) the automatic backup from the settings and the
/// last backup. Called at app start, when the switch changes and after each
/// run.
Future<void> planAutoBackup(JobScheduler jobs, {required bool on, BackupRecord? last, required DateTime now}) =>
    on ? jobs.schedule(JobKind.backup, nextAutoBackupAt(last?.at, now)) : jobs.cancel(JobKind.backup);

/// With no backup for this long, a reminder comes.
const backupReminderAfter = Duration(days: 30);

/// The backup reminder (F3, kind `backup`), from the reminders job: when the
/// ledger has payments and there has been no backup for 30 days (counted
/// from the first payment when there never was one). At most once a week:
/// keyed by the week (its Monday), which the kind's dedupe (7 days) and
/// rate (one a day) hold to. Tapping it opens Settings → Backup.
Nudge? backupNudge({required DateTime? lastBackupAt, required DateTime? firstPaymentAt, required DateTime now}) {
  if (firstPaymentAt == null) return null;
  final since = lastBackupAt ?? firstPaymentAt;
  if (now.difference(since) < backupReminderAfter) return null;
  final l = now.toLocal();
  final monday = DateTime(l.year, l.month, l.day - (l.weekday - DateTime.monday));
  return Nudge(
    kind: NudgeKind.backup,
    title: 'Back up Money',
    body: lastBackupAt == null
        ? 'Your payments are only on this phone. Back up to Drive, a USB stick or Downloads.'
        : 'No backup for ${now.difference(lastBackupAt).inDays} days. Back up to keep your payments safe.',
    dedupeKey: 'backup:${dayKey(monday)}',
    createdAt: now,
    route: const SettingsRoute(section: SettingsRoute.backup),
  );
}

/// How strong a new passphrase looks: a hint, not a rule (the rule is
/// [passphraseMinLength]).
enum PassphraseStrength {
  tooShort('At least 8 characters'),
  refused("Can't be x' followed by hex digits"),
  weak('Weak: longer is better, or a few words'),
  fair('Fair'),
  strong('Strong');

  const PassphraseStrength(this.label);
  final String label;

  /// Whether a backup can take it.
  bool get usable => this != tooShort && this != refused;
}

/// The shortest passphrase a backup takes (as `packages/storage` checks).
const passphraseMinLength = 8;

/// A hint from length and kinds of characters: 16+ characters, or 12+ with
/// three kinds (lower, upper, digits, other), is strong.
PassphraseStrength passphraseStrength(String p) {
  final n = p.runes.length;
  if (n < passphraseMinLength) return PassphraseStrength.tooShort;
  // sqlite3mc would take it as a raw key, without the key derivation.
  if (RegExp(r"^[xX]'[0-9a-fA-F]*'$").hasMatch(p.trim())) return PassphraseStrength.refused;
  final kinds = [
    RegExp('[a-z]'),
    RegExp('[A-Z]'),
    RegExp('[0-9]'),
    RegExp(r'[^a-zA-Z0-9]'),
  ].where((r) => r.hasMatch(p)).length;
  final distinct = p.runes.toSet().length;
  if (distinct <= 3) return PassphraseStrength.weak;
  if (n >= 16 || (n >= 12 && kinds >= 3)) return PassphraseStrength.strong;
  if (n >= 10 || kinds >= 3) return PassphraseStrength.fair;
  return PassphraseStrength.weak;
}
