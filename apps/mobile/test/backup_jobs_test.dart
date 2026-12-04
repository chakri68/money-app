// All payments, people, settings and messages in this file are synthetic test data.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/capture/backup_jobs.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart' show prefsOf;
import 'package:money_app/capture/ledger.dart';
import 'package:money_domain/money_domain.dart' show SplitMethod;
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'ledger_snapshot_test.dart' show message, reading;

const _pass = 'orange river quiet lamp';
const _rule =
    '{"id":"r1","signature":"s1","pattern":"Rs (?<amount>[0-9.]+)","kind":"transaction","version":1,'
    '"direction":"debit","fields":["amount"]}';

/// The capture channel as Kotlin answers it, in memory: the encrypted
/// store, the ledger pointer (key, file, the file a restore replaced), the
/// Keystore-wrapped slots, the picked document (a file), confirmed formats
/// and the queue. [failAt] throws at that call, once.
class _Api extends CaptureApi {
  _Api(this.dir);
  final Directory dir;
  final kv = MemoryKeyValueStore();
  var key = 'a1' * 32;
  var name = 'ledger.db';
  String? previous;
  String? nextKey;
  final secrets = <String, String>{};
  final rulesById = <String, String>{'r9': _rule.replaceAll('"r1"', '"r9"')};
  final pendingMessages = <PendingEvent>[];
  final storedEvents = <StoredEvent>[];
  final restoredMessages = <Map<String, Object?>>[];
  int reserved = 0;
  String? failAt;
  late final document = File('${dir.path}/picked/money.moneybackup');

  void _maybeFail(String call) {
    if (failAt == call) {
      failAt = null;
      throw PlatformException(code: 'FAILED', message: call);
    }
  }

  @override
  Future<Map<String, String>> aiGet(String prefix) => kv.read(prefix);
  @override
  Future<void> aiPut(String k, String json) async {
    if (k == failKey) {
      failKey = null;
      throw PlatformException(code: 'FAILED');
    }
    await kv.write(k, json);
  }

  /// A write of this key throws, once.
  String? failKey;

  @override
  Future<bool> aiUpdate(String k, String? expected, String json) => kv.update(k, expected, json);
  @override
  Future<void> aiDelete(String k) => kv.delete(k);

  @override
  Future<LedgerTarget> ledgerTarget() async => LedgerTarget(key: key, name: name, previous: previous);
  @override
  Future<String> ledgerDirectory() async => dir.path;
  @override
  Future<String> ledgerKeyNext() async {
    _maybeFail('ledgerKeyNext');
    return nextKey ??= 'b2' * 32;
  }

  @override
  Future<void> ledgerCommit(String n) async {
    _maybeFail('ledgerCommit');
    if (n == name) return;
    key = nextKey!;
    previous = name;
    name = n;
    nextKey = null;
  }

  @override
  Future<void> ledgerDiscardNext() async => nextKey = null;
  @override
  Future<void> ledgerForgetPrevious(String n) async {
    if (previous == n) previous = null;
  }

  @override
  Future<void> secretPut(String slot, String value) async => secrets[slot] = value;
  @override
  Future<String?> secretGet(String slot) async => secrets[slot];
  @override
  Future<void> secretDelete(String slot) async => secrets.remove(slot);

  @override
  Future<int> docWrite(String path, String uri) async {
    _maybeFail('docWrite');
    expect(uri, 'content://test/doc');
    document.parent.createSync(recursive: true);
    File(path).copySync(document.path);
    return document.lengthSync();
  }

  @override
  Future<List<String>> rules() async => rulesById.values.toList();
  @override
  Future<void> saveRule(String id, String json) async => rulesById[id] = json;
  @override
  Future<void> deleteRule(String id) async => rulesById.remove(id);

  @override
  Future<List<PendingEvent>> pending({int limit = 50}) async => pendingMessages;
  @override
  Future<List<StoredEvent>> events({int limit = 5000}) async => storedEvents;
  @override
  Future<void> queueReserve(int atLeast) async {
    _maybeFail('queueReserve');
    if (atLeast > reserved) reserved = atLeast;
  }

  @override
  Future<int> queueRestore(List<Map<String, Object?>> messages) async {
    restoredMessages.addAll(messages);
    return messages.length;
  }

  @override
  Future<String> appVersion() async => '1.0.0-test';
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late _Api api;
  late MemoryJobScheduler jobs;
  var now = DateTime(2026, 12, 4, 10);
  DateTime clock() => now;

  void reset() {
    dir = Directory.systemTemp.createTempSync('backup_jobs');
    api = _Api(dir);
    jobs = MemoryJobScheduler();
    now = DateTime(2026, 12, 4, 10);
  }

  /// A fresh phone for the next case of a loop.
  void again() {
    dir.deleteSync(recursive: true);
    reset();
  }

  setUp(reset);
  tearDown(() => dir.deleteSync(recursive: true));

  BackupLog log() => BackupLog(api.kv);

  /// Two payments, one split with Asha, on the phone's ledger.
  Future<void> seedLedger({int payments = 2}) async {
    final store = await openLedger(api);
    for (var i = 1; i <= payments; i++) {
      final o = reading(amount: 1000 * i, at: DateTime(2026, 11, i, 10), payee: 'Shop $i');
      await store.record(message('sms:${i * 5}', o), o);
    }
    final txn = (await store.posted()).first.id;
    await store.saveSplit(txn, method: SplitMethod.amounts, yourMinor: 500, shares: const [ShareInput('Asha', 500)]);
    await store.close();
  }

  Future<List<String>> postedIds() async {
    final store = await openLedger(api);
    try {
      return [for (final t in await store.posted()) '${t.id}:${t.amountMinor}'];
    } finally {
      await store.close();
    }
  }

  Future<void> requestBackup() async {
    api.secrets[onceSlot] = _pass;
    await log().savePlace(const BackupDestination(uri: 'content://test/doc', name: 'money.moneybackup'));
    await log().saveRun(BackupRun(phase: BackupPhase.waiting, updatedAt: now));
  }

  Future<void> backUp() => runBackupJob(api, clock: clock, scheduler: jobs);
  Future<void> restore() => runRestoreJob(api, clock: clock, scheduler: jobs);

  group('backup job', () {
    test('Back up now: written, checked, copied to the place; the result saved; nothing left behind', () async {
      await seedLedger();
      await api.kv.write(Prefs.budgets.key, '{"v":[{"category":null,"limit":500000}]}');
      await api.kv.write('job:insights', '{}');
      await api.kv.write('nudge:digest', '{}');
      await api.kv.write('reminded:1', '{"at":1}');
      await requestBackup();
      await backUp();

      expect((await log().run())!.phase, BackupPhase.done);
      final last = (await log().last())!;
      expect((last.at, last.place, last.bytes), (now, 'money.moneybackup', api.document.lengthSync()));
      expect((last.summary.payments, last.summary.people, last.summary.splits, last.summary.messages), (2, 1, 1, null));
      expect(api.secrets.containsKey(onceSlot), isFalse, reason: 'a one-time passphrase never outlives the run');
      expect(File(backupTempPath(dir.path)).existsSync(), isFalse);

      final r = BackupReader.open(api.document.path, _pass, currentSchema: ledgerSchemaVersion);
      addTearDown(r.close);
      r.verify();
      expect(r.kv(), {Prefs.budgets.key: '{"v":[{"category":null,"limit":500000}]}', 'reminded:1': '{"at":1}'});
      expect(r.rules().single.id, 'r9');
      expect(r.messages(), isNull, reason: 'message texts stay on the phone by default');
      expect(r.meta.appVersion, '1.0.0-test');
      expect(
        () => BackupReader.open(api.document.path, 'not the passphrase', currentSchema: 9),
        throwsA(isA<WrongPassphrase>()),
      );
    });

    test('with "Include message texts" the queue goes in too', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      api.pendingMessages.add(
        PendingEvent.fromMap({
          'id': 30,
          'source': 'sms-live',
          'receivedAt': 2,
          'sentAt': 1,
          'sender': 'XX-TESTBK',
          'body': 'Synthetic one',
        }),
      );
      api.storedEvents.add(
        StoredEvent.fromMap({
          'id': 5,
          'source': 'sms-history',
          'receivedAt': 4,
          'sentAt': 3,
          'sender': 'XX-TESTBK',
          'body': 'Synthetic two',
          'result': '{}',
        }),
      );
      await requestBackup();
      await backUp();
      final r = BackupReader.open(api.document.path, _pass, currentSchema: ledgerSchemaVersion);
      addTearDown(r.close);
      expect(
        [for (final m in r.messages()!) (m.id, m.status, m.body)],
        [(5, 'processed', 'Synthetic two'), (30, 'pending', 'Synthetic one')],
      );
      expect((await log().last())!.summary.messages, 2);
    });

    test('stops the owner can act on are saved as the run\'s error', () async {
      await seedLedger();
      await log().saveRun(BackupRun(phase: BackupPhase.waiting, updatedAt: now));
      await backUp();
      expect((await log().run())!.error, BackupError.noPassphrase);

      api.secrets[onceSlot] = _pass;
      await log().saveRun(BackupRun(phase: BackupPhase.waiting, updatedAt: now));
      await backUp();
      expect((await log().run())!.error, BackupError.noPlace);

      await requestBackup();
      api.failAt = 'docWrite';
      await backUp();
      expect((await log().run())!.error, BackupError.placeGone);
      expect(await log().last(), isNull);
      expect(File(backupTempPath(dir.path)).existsSync(), isFalse);
    });

    test('nothing requested and weekly backups off: nothing runs', () async {
      await seedLedger();
      await backUp();
      expect(await log().run(), isNull);
    });

    test('weekly: runs when due with the kept passphrase, plans the next; not again before a week', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupAuto.key, '{"v":true}');
      api.secrets[autoSlot] = _pass;
      await log().savePlace(const BackupDestination(uri: 'content://test/doc', name: 'money.moneybackup'));
      await backUp();
      expect((await log().last())!.at, now);
      expect(jobs.scheduled[JobKind.backup], now.add(autoBackupEvery));
      expect(api.secrets[autoSlot], _pass, reason: 'kept for the next week');

      final first = now;
      now = now.add(const Duration(days: 2));
      await backUp();
      expect((await log().last())!.at, first, reason: 'not due yet');
      expect(jobs.scheduled[JobKind.backup], first.add(autoBackupEvery));

      api.failAt = 'docWrite';
      now = first.add(autoBackupEvery);
      await backUp();
      expect((await log().run())!.phase, BackupPhase.failed);
      expect(jobs.scheduled[JobKind.backup], now.add(autoBackupRetry));
    });

    test('a run cut off (saved as writing, passphrase still kept) runs again from the start', () async {
      await seedLedger();
      await requestBackup();
      await log().saveRun(BackupRun(phase: BackupPhase.writing, updatedAt: now));
      Directory('${dir.path}/backup').createSync();
      File(backupTempPath(dir.path)).writeAsStringSync('half a backup');
      await backUp();
      expect((await log().run())!.phase, BackupPhase.done);
      final r = BackupReader.open(api.document.path, _pass, currentSchema: ledgerSchemaVersion);
      r.verify();
      r.close();
    });
  });

  group('restore job', () {
    /// A backup of the seeded ledger at the picked place, then the phone
    /// changes (a third payment, other settings): what a restore replaces.
    Future<String> backupThenChange() async {
      await seedLedger();
      await api.kv.write(Prefs.budgets.key, '{"v":[]}');
      await api.kv.write('reminded:1', '{"at":1}');
      await requestBackup();
      await backUp();
      final file = '${dir.path}/restore.moneybackup';
      api.document.copySync(file);

      final store = await openLedger(api);
      final o = reading(amount: 99900, at: DateTime(2026, 11, 20, 10), payee: 'After backup');
      await store.record(message('sms:40', o), o);
      await store.close();
      await api.kv.write(Prefs.budgets.key, '{"v":[{"category":null,"limit":1}]}');
      await api.kv.write('reminded:2', '{"at":2}');
      await api.kv.write('job:digest', '{"kept":true}');
      await api.kv.write(Prefs.backupAuto.key, '{"v":true}');
      api.rulesById['r2'] = _rule.replaceAll('"r1"', '"r2"');
      return file;
    }

    Future<void> confirm(String file) async {
      api.secrets[restoreSlot] = _pass;
      await log().saveRestore(RestoreRun(phase: RestorePhase.waiting, file: file, updatedAt: now));
    }

    test('replaces the ledger under a new key, then the records; the old file goes after the next open', () async {
      final file = await backupThenChange();
      final before = await postedIds();
      expect(before, hasLength(3));
      await confirm(file);
      await restore();

      final run = (await log().restore())!;
      expect(run.phase, RestorePhase.done);
      expect(api.name, 'ledger-${now.millisecondsSinceEpoch}.db');
      expect(api.key, 'b2' * 32, reason: 'a new Keystore-wrapped key');
      expect((api.previous, File('${dir.path}/ledger.db').existsSync()), ('ledger.db', true));
      expect(await postedIds(), before.take(2), reason: 'the payment after the backup is gone');
      expect(File('${dir.path}/ledger.db').existsSync(), isFalse, reason: 'deleted after the restored one opened');
      expect(api.previous, isNull);

      expect(api.kv.entries[Prefs.budgets.key], '{"v":[]}');
      expect(api.kv.entries['reminded:1'], '{"at":1}');
      expect(api.kv.entries.containsKey('reminded:2'), isFalse, reason: 'replaced: not in the backup');
      expect(api.kv.entries['job:digest'], '{"kept":true}', reason: 'device-only: never touched');
      expect(api.kv.entries[Prefs.backupAuto.key], '{"v":true}', reason: 'describes this phone');
      expect(api.rulesById.keys, ['r9']);
      expect(api.reserved, 10, reason: 'new SMS ids stay above sms:10');
      expect(api.secrets.containsKey(restoreSlot), isFalse);
      expect(File(file).existsSync(), isFalse);
      expect(jobs.chained, [JobKind.insights]);
    });

    test('a failure before the switch leaves the old ledger as it was', () async {
      for (final step in ['ledgerKeyNext', 'queueReserve', 'ledgerCommit']) {
        if (step != 'ledgerKeyNext') again();
        final file = await backupThenChange();
        final before = await postedIds();
        await confirm(file);
        api.failAt = step;
        await restore();
        final run = (await log().restore())!;
        expect((run.phase, run.error), (RestorePhase.failed, BackupError.failed), reason: step);
        expect((api.name, api.key, api.nextKey), ('ledger.db', 'a1' * 32, null), reason: step);
        expect(await postedIds(), before, reason: step);
        expect(api.kv.entries['reminded:2'], '{"at":2}', reason: step);
        expect(
          dir.listSync().map((e) => e.path.split('/').last).where((n) => n.startsWith('ledger-')),
          isEmpty,
          reason: '$step: the half-written file is gone',
        );
        expect(api.secrets.containsKey(restoreSlot), isFalse);
      }
    });

    test('a run cut off at any saved phase before the switch resumes and finishes', () async {
      for (final phase in [
        RestorePhase.waiting,
        RestorePhase.verifying,
        RestorePhase.writing,
        RestorePhase.switching,
      ]) {
        if (phase != RestorePhase.waiting) again();
        final file = await backupThenChange();
        final before = await postedIds();
        await confirm(file);
        const name = 'ledger-777.db';
        await log().saveRestore(RestoreRun(phase: phase, file: file, updatedAt: now, ledgerName: name));
        if (phase.index >= RestorePhase.writing.index) {
          // The process died while writing: half a file, the next key made.
          File('${dir.path}/$name').writeAsStringSync('half');
          await api.ledgerKeyNext();
        }
        expect(await postedIds(), before, reason: '$phase: the old ledger is still the one used');
        await restore();
        expect((await log().restore())!.phase, RestorePhase.done, reason: '$phase');
        expect(api.name, name);
        expect(await postedIds(), before.take(2), reason: '$phase');
      }
    });

    test('a failure after the switch keeps the restored ledger and finishes on the next run', () async {
      final file = await backupThenChange();
      await confirm(file);
      api.failKey = Prefs.budgets.key;
      await expectLater(restore(), throwsA(isA<PlatformException>()));
      expect((await log().restore())!.phase, RestorePhase.settings);
      expect(api.name, startsWith('ledger-'));
      await restore();
      expect((await log().restore())!.phase, RestorePhase.done);
      expect(api.kv.entries.containsKey('reminded:2'), isFalse);
    });

    test('a wrong passphrase or a damaged file changes nothing', () async {
      final file = await backupThenChange();
      final before = await postedIds();
      api.secrets[restoreSlot] = 'not the passphrase';
      await log().saveRestore(RestoreRun(phase: RestorePhase.waiting, file: file, updatedAt: now));
      await restore();
      expect((await log().restore())!.error, BackupError.wrongPassphrase);

      final bytes = api.document.readAsBytesSync();
      final cut = '${dir.path}/cut.moneybackup';
      File(cut).writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
      await confirm(cut);
      await restore();
      expect((await log().restore())!.error, BackupError.damaged);
      expect(api.name, 'ledger.db');
      expect(await postedIds(), before);
    });

    test('a backup of an older ledger schema is migrated to the current one', () async {
      await seedLedger();
      final raw = sqlite3.open('${dir.path}/ledger.db');
      prepareLedgerConnection(raw, hexKey: api.key);
      raw.execute('DROP INDEX IF EXISTS splits_group');
      for (final c in ['group_id', 'paid_by', 'kind', 'title', 'occurred_at']) {
        raw.execute('ALTER TABLE splits DROP COLUMN $c');
      }
      raw.execute('DROP TABLE group_members');
      raw.execute('DROP TABLE split_groups');
      raw.execute('PRAGMA user_version = 8');
      raw.close();
      await requestBackup();
      await backUp();
      final file = '${dir.path}/old.moneybackup';
      api.document.copySync(file);
      await confirm(file);
      await restore();
      expect((await log().restore())!.phase, RestorePhase.done);
      final store = await openLedger(api);
      expect(await store.groups(), isEmpty);
      expect(await store.posted(), hasLength(2));
      await store.close();
      final check = sqlite3.open('${dir.path}/${api.name}');
      prepareLedgerConnection(check, hexKey: api.key);
      expect(check.select('PRAGMA user_version').single.values.single, ledgerSchemaVersion);
      check.close();
    });

    test('message texts in a backup go back into the queue under their ids', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      api.storedEvents.add(
        StoredEvent.fromMap({
          'id': 5,
          'source': 'sms-live',
          'receivedAt': 4,
          'sentAt': 3,
          'sender': 'XX-TESTBK',
          'body': 'Synthetic',
          'result': '{}',
        }),
      );
      await requestBackup();
      await backUp();
      final file = '${dir.path}/m.moneybackup';
      api.document.copySync(file);
      await confirm(file);
      await restore();
      expect(api.restoredMessages.single, containsPair('id', 5));
      expect(jsonEncode(api.restoredMessages.single), contains('Synthetic'));
    });
  });

  test('Prefs of the fake answer through the store (sanity)', () async {
    expect(await prefsOf(api).read(Prefs.backupAuto), isFalse);
  });
}
