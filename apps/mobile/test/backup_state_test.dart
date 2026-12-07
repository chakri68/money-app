// All values in this file are synthetic test data.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/statement_names_job.dart' show statementNameKey, statementNamesDoneKey;
import 'package:money_app/app/backup/backup_service.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/home_widget.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/paybacks.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/reminders.dart';

void main() {
  group('what goes into a backup', () {
    test('settings and feature records go in; device-only state stays out', () {
      for (final key in [
        Prefs.budgets.key,
        Prefs.trackFrom.key,
        Prefs.ownerUpiId.key,
        '${ReminderLog.prefix}4',
        '${PaybackLog.prefix}txn:12',
        // F4g review M5: the names pass's answers travel.
        '${statementNameKey}stmt:0123456789abcdef',
      ]) {
        expect(BackupScope.includes(key), isTrue, reason: key);
      }
      for (final key in [
        Prefs.backupAuto.key,
        // This phone's security: each phone sets its own.
        Prefs.lock.key,
        Prefs.privacyMode.key,
        Prefs.hideInRecents.key,
        BackupLog.installKey,
        Prefs.backupMessages.key,
        Prefs.notificationsAsked.key,
        Prefs.setupDone.key,
        JobLog.keyOf(JobKind.insights),
        'nudge:digest',
        HomeWidgetFigure.key,
        '${NudgeActionInbox.prefix}1',
        BackupLog.lastKey(BackupSlot.a),
        BackupLog.lastKey(BackupSlot.b),
        BackupLog.placeKey,
        BackupLog.restoreKey,
        'read:12',
        'proposal:abc',
        'selftest:m',
        'unknown:thing',
        'statement:run',
        'statementNames:done',
      ]) {
        expect(BackupScope.includes(key), isFalse, reason: key);
      }
    });

    test('every key prefix the app writes is classified (a new one must be added to BackupScope)', () {
      // Every `static const prefix = '…'` and `static const key = '…'` in lib/.
      final declared = <String>{};
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        for (final m in RegExp(
          r"static const (?:_?prefix|key|\w+Key) = '([A-Za-z.]+:[^']*)'",
        ).allMatches(f.readAsStringSync())) {
          declared.add(m[1]!);
        }
      }
      // Kotlin and the model's stores write these directly.
      declared.addAll(['read:', 'proposal:', 'selftest:', 'settings:privacyMode']);
      // Top-level key constants (F4g's names pass).
      declared.addAll([statementNameKey, statementNamesDoneKey]);
      expect(declared, containsAll(['settings:', 'job:', 'nudge:', 'reminded:', 'payback:', 'nudgeAction:']));
      bool classified(String k) =>
          BackupScope.included.any(k.startsWith) || BackupScope.deviceOnly.any((p) => k == p || k.startsWith(p));
      expect([
        for (final k in declared)
          if (!classified(k)) k,
      ], isEmpty);
    });

    test('notes on payments (F5) are ledger rows, carried with the ledger: no key-value record holds one', () {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        expect(f.readAsStringSync(), isNot(matches(RegExp(r"'note:"))), reason: f.path);
      }
    });

    test('filter keeps only what goes in', () {
      expect(
        BackupScope.filter({
          'settings:budgets': '1',
          'settings:backup.auto': '2',
          'job:digest': '3',
          'reminded:1': '4',
        }),
        {'settings:budgets': '1', 'reminded:1': '4'},
      );
    });
  });

  group('backup reminder', () {
    final first = DateTime(2026, 10, 1, 12);

    test('none without payments, or within 30 days of the first payment or the last backup', () {
      final now = DateTime(2026, 12, 4, 9);
      expect(backupNudge(lastBackupAt: null, firstPaymentAt: null, now: now), isNull);
      expect(backupNudge(lastBackupAt: null, firstPaymentAt: now.subtract(const Duration(days: 29)), now: now), isNull);
      expect(
        backupNudge(lastBackupAt: now.subtract(const Duration(days: 10)), firstPaymentAt: first, now: now),
        isNull,
      );
    });

    test('after 30 days: once a week (keyed by its Monday), opening Settings → Backup', () {
      final thu = DateTime(2026, 12, 3, 9);
      final n = backupNudge(lastBackupAt: null, firstPaymentAt: first, now: thu)!;
      expect(n.kind, NudgeKind.backup);
      expect(n.dedupeKey, 'backup:2026-11-30');
      expect(n.route?.toUri().toString(), 'money://settings/backup');
      expect(n.body, contains('only on this phone'));
      final sun = DateTime(2026, 12, 6, 9);
      expect(backupNudge(lastBackupAt: null, firstPaymentAt: first, now: sun)!.dedupeKey, n.dedupeKey);
      final nextMon = DateTime(2026, 12, 7, 9);
      expect(backupNudge(lastBackupAt: null, firstPaymentAt: first, now: nextMon)!.dedupeKey, 'backup:2026-12-07');

      final old = backupNudge(lastBackupAt: DateTime(2026, 10, 20, 9), firstPaymentAt: first, now: thu)!;
      expect(old.body, contains('No backup for 44 days'));
      // Nothing about money on the lock screen, as for every kind.
      expect(NudgeKind.backup.lockScreen, 'Time to back up');
      expect(NudgeKind.backup.dedupeFor, const Duration(days: 7));
    });
  });

  group('automatic backups', () {
    test('a week after the last one, or now when never or overdue', () {
      final now = DateTime(2026, 12, 4, 9);
      expect(nextAutoBackupAt(null, now), now);
      expect(nextAutoBackupAt(DateTime(2026, 12, 1, 8), now), DateTime(2026, 12, 8, 8));
      expect(nextAutoBackupAt(DateTime(2026, 11, 1), now), now);
    });

    test('planned when on, cancelled when off', () async {
      final jobs = MemoryJobScheduler();
      final now = DateTime(2026, 12, 4, 9);
      final last = BackupRecord(
        at: DateTime(2026, 12, 2),
        bytes: 1,
        summary: BackupSummary(createdAt: now),
        place: 'x',
      );
      await planAutoBackup(jobs, on: true, last: last, now: now);
      expect(jobs.scheduled[JobKind.backup], DateTime(2026, 12, 9));
      await planAutoBackup(jobs, on: false, last: last, now: now);
      expect(jobs.scheduled.containsKey(JobKind.backup), isFalse);
    });
  });

  test('passphrase strength is a hint from length and kinds of characters', () {
    expect(passphraseStrength(''), PassphraseStrength.tooShort);
    expect(passphraseStrength('abcdefg'), PassphraseStrength.tooShort);
    expect(passphraseStrength('aaaaaaaaaaaaaaaaaaaa'), PassphraseStrength.weak);
    expect(passphraseStrength('abcdefgh'), PassphraseStrength.weak);
    expect(passphraseStrength('abcdefghij'), PassphraseStrength.fair);
    expect(passphraseStrength('Tr4m-Lamp-Q'), PassphraseStrength.fair);
    expect(passphraseStrength('Tr4m-Lamp-Quay'), PassphraseStrength.strong);
    expect(passphraseStrength('orange river quiet lamp'), PassphraseStrength.strong);
    // sqlite3mc would take it as a raw key, skipping the key derivation.
    expect(passphraseStrength("x'${'00' * 32}'"), PassphraseStrength.refused);
    expect(PassphraseStrength.refused.usable, isFalse);
    expect(PassphraseStrength.weak.usable, isTrue);
  });

  test('saved state round trips, and unreadable state reads as none', () {
    final summary = BackupSummary(createdAt: DateTime(2026, 12, 1), payments: 3, people: 1, splits: 2, messages: 4);
    final record = BackupRecord(at: DateTime(2026, 12, 2), bytes: 2048, summary: summary, place: 'a.moneybackup');
    final again = BackupRecord.fromJson(jsonDecode(jsonEncode(record.toJson())))!;
    expect((again.at, again.bytes, again.place, again.summary.line), (record.at, 2048, 'a.moneybackup', summary.line));
    expect(summary.line, '3 payments · 1 person · 2 splits · 4 message texts');

    final run = RestoreRun(
      phase: RestorePhase.writing,
      file: '/x',
      updatedAt: DateTime(2026, 12, 2),
      ledgerName: 'ledger-5.db',
      summary: summary,
    );
    final r = RestoreRun.fromJson(jsonDecode(jsonEncode(run.toJson())))!;
    expect((r.phase, r.file, r.ledgerName, r.summary?.payments), (RestorePhase.writing, '/x', 'ledger-5.db', 3));
    final b = BackupRun.fromJson(
      jsonDecode(
        jsonEncode(
          BackupRun(phase: BackupPhase.failed, updatedAt: DateTime(2026), error: BackupError.placeGone).toJson(),
        ),
      ),
    )!;
    expect((b.phase, b.error), (BackupPhase.failed, BackupError.placeGone));
    expect(BackupRun.fromJson({'phase': 'nope', 'at': 1}), isNull);
    final held = RestoreRun.fromJson(
      jsonDecode(
        jsonEncode(
          run
              .copyWith(
                phase: RestorePhase.writing,
                at: DateTime(2026, 12, 2),
                owner: 'o1',
                attempts: 2,
                skipped: 3,
                offset: 12,
                lockWasOn: true,
              )
              .toJson(),
        ),
      ),
    )!;
    expect((held.owner, held.attempts, held.skipped, held.offset, held.lockWasOn), ('o1', 2, 3, 12, true));
    expect(held.leaseOver(DateTime(2026, 12, 2).add(const Duration(minutes: 1))), isFalse);
    expect(held.leaseOver(DateTime(2026, 12, 2).add(restoreLease)), isTrue);
    expect(run.leaseOver(DateTime(2026, 12, 2)), isTrue, reason: 'no owner: free to take');
    expect(RestoreRun.fromJson('x'), isNull);
  });

  group('the pair of backup files (A and B)', () {
    BackupRecord rec(BackupSlot slot, DateTime at) => BackupRecord(
      at: at,
      bytes: 1,
      summary: BackupSummary(createdAt: at),
      place: slot.name,
      slot: slot,
    );
    const place = BackupPlace(
      a: BackupDestination(uri: 'content://x/a', name: 'Money backup A.moneybackup'),
      b: BackupDestination(uri: 'content://x/b', name: 'Money backup B.moneybackup'),
    );

    test('newer is the higher counter, whatever the dates; the restore offers the highest that opens', () {
      BackupSummary at(DateTime d, int seq) => BackupSummary(createdAt: d, sequence: seq);
      final early = DateTime(2026, 11, 1), late = DateTime(2026, 11, 8);
      expect(newerBackup(at(early, 5), at(late, 4)), isTrue, reason: 'a clock set back');
      expect(newerBackup(at(late, 0), at(early, 0)), isTrue, reason: 'no counter: by time');
      final a = BackupRecord(at: late, bytes: 1, summary: at(late, 4), place: 'A');
      final b = BackupRecord(at: early, bytes: 1, summary: at(early, 5), place: 'B', slot: BackupSlot.b);
      expect(nextBackupSlot(a, b), BackupSlot.a);
      const pa = PickedBackup(path: '/a', name: 'A', bytes: 1);
      const pb = PickedBackup(path: '/b', name: 'B', bytes: 1);
      final picked = newestBackup([(pa, at(late, 4)), (pb, at(early, 5))], const []);
      expect((picked.file.name, picked.older.single.name), ('B', 'A'));
    });

    test('the counter goes up past any backup either file holds, and is saved', () async {
      final kv = MemoryKeyValueStore();
      final log = BackupLog(kv);
      expect(await log.nextSequence(), 1);
      await log.saveLast(
        BackupRecord(
          at: DateTime(2026, 11, 1),
          bytes: 1,
          summary: BackupSummary(createdAt: DateTime(2026, 11, 1), sequence: 9),
          place: 'B',
          slot: BackupSlot.b,
        ),
      );
      expect(await log.nextSequence(), 10);
      expect(await log.nextSequence(), 11);
      expect(BackupScope.includes(BackupLog.sequenceKey), isFalse, reason: 'device-only');
    });

    test('each backup replaces the one never written (A first), else the older', () {
      final early = DateTime(2026, 11, 1), late = DateTime(2026, 11, 8);
      expect(nextBackupSlot(null, null), BackupSlot.a);
      expect(nextBackupSlot(rec(BackupSlot.a, early), null), BackupSlot.b);
      expect(nextBackupSlot(null, rec(BackupSlot.b, early)), BackupSlot.a);
      expect(nextBackupSlot(rec(BackupSlot.a, early), rec(BackupSlot.b, late)), BackupSlot.a);
      expect(nextBackupSlot(rec(BackupSlot.a, late), rec(BackupSlot.b, early)), BackupSlot.b);
    });

    test('the place round trips; the same file twice, or one of them missing, is no place', () {
      expect(BackupPlace.fromJson(jsonDecode(jsonEncode(place.toJson()))), place);
      expect(BackupPlace.fromJson({'a': place.a.toJson(), 'b': place.a.toJson()}), isNull);
      expect(BackupPlace.fromJson({'a': place.a.toJson()}), isNull);
      expect(BackupPlace.fromJson({'uri': 'content://x/old', 'name': 'money.moneybackup'}), isNull);
    });

    test('the log keeps one record per file; last is the newer; a new place forgets both', () async {
      final log = BackupLog(MemoryKeyValueStore());
      await log.savePlace(place);
      expect(await log.last(), isNull);
      await log.saveLast(rec(BackupSlot.a, DateTime(2026, 11, 1)));
      await log.saveLast(rec(BackupSlot.b, DateTime(2026, 11, 8)));
      expect((await log.last())!.slot, BackupSlot.b);
      await log.clearSlot(BackupSlot.b);
      expect((await log.last())!.slot, BackupSlot.a, reason: 'a file being written no longer counts');
      await log.savePlace(place);
      expect((await log.slot(BackupSlot.a), await log.slot(BackupSlot.b)), (null, null));
    });
  });

  test('a run saved as running long ago shows as interrupted, not running', () {
    final now = DateTime(2026, 12, 4, 9);
    final fresh = BackupStatus(
      run: BackupRun(phase: BackupPhase.writing, updatedAt: now),
      now: now,
    );
    expect((fresh.running, fresh.error), (true, null));
    final stale = BackupStatus(
      run: BackupRun(phase: BackupPhase.writing, updatedAt: now.subtract(const Duration(hours: 1))),
      now: now,
    );
    expect((stale.running, stale.error), (false, BackupError.interrupted));
  });

  test('labels', () {
    final now = DateTime(2026, 12, 4, 9);
    expect(agoLabel(DateTime(2026, 12, 4, 1), now), 'today');
    expect(agoLabel(DateTime(2026, 12, 3, 23), now), 'yesterday');
    expect(agoLabel(DateTime(2026, 12, 1), now), '3 days ago');
    expect(agoLabel(DateTime(2026, 10, 1), now), 'on 1 Oct 2026');
    expect(sizeLabel(1288490), '1.2 MB');
    expect(sizeLabel(4096), '4 KB');
  });

  test('the install id is made once and kept', () async {
    final kv = MemoryKeyValueStore();
    final id = await installId(kv);
    expect(id, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(await installId(kv), id);
    expect(await installId(MemoryKeyValueStore()), isNot(id));
  });
}
