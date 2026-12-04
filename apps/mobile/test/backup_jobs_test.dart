// All payments, people, settings and messages in this file are synthetic test data.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/capture/backup_device.dart' show resumeBackups;
import 'package:money_app/capture/backup_jobs.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart' show prefsOf;
import 'package:money_app/capture/ledger.dart';
import 'package:money_domain/money_domain.dart' show SplitMethod;
import 'package:money_ingestion/money_ingestion.dart' show Observation;
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'ledger_snapshot_test.dart' show message, reading;

const _pass = 'orange river quiet lamp';
const _rule =
    '{"id":"r1","signature":"s1","pattern":"Rs (?<amount>[0-9.]+)","kind":"transaction","version":1,'
    '"direction":"debit","fields":["amount"]}';

/// The capture channel as Kotlin answers it, in memory: the encrypted
/// store, the ledger pointer (key, file, the file a restore replaced) with
/// Kotlin's rules (`LedgerFiles.commit`: a commit of the current file while
/// holding a next key is refused; a commit without one too; a fresh random
/// key after each commit), the Keystore-wrapped slots, the picked document
/// (a file, written back and read back), confirmed formats and the queue.
/// [failAt] throws at that call, once; [hooks] run once at a call before it
/// acts (an overlapping job run, or a kill: a future that never ends).
class _Api extends CaptureApi {
  _Api(this.dir);
  final Directory dir;
  final kv = MemoryKeyValueStore();
  var key = 'a1' * 32;
  var name = 'ledger.db';
  String? previous;
  String? nextKey;
  var _minted = 0;
  final secrets = <String, String>{};
  final rulesById = <String, String>{'r9': _rule.replaceAll('"r1"', '"r9"')};

  /// The queue, as `queueExport` pages it.
  final queue = <Map<String, Object?>>[];
  final restoredMessages = <Map<String, Object?>>[];
  int reserved = 0;
  int queueMax = 0;
  final started = <String>[];
  var fetches = 0;

  /// Writes of the document that store only half the bytes.
  var corruptWrites = 0;
  String? failAt;
  final hooks = <String, Future<void> Function()>{};
  late final document = File('${dir.path}/picked/money.moneybackup');

  Future<void> _at(String call) async {
    if (failAt == call) {
      failAt = null;
      throw PlatformException(code: 'FAILED', message: call);
    }
    final hook = hooks.remove(call);
    if (hook != null) await hook();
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
    await _at('ledgerKeyNext');
    return nextKey ??= (++_minted).toRadixString(16).padLeft(2, '0') * 32;
  }

  @override
  Future<void> ledgerCommit(String n) async {
    await _at('ledgerCommit');
    if (n == name) {
      if (nextKey != null) throw PlatformException(code: 'FAILED', message: 'the current ledger cannot take a new key');
      return;
    }
    if (nextKey == null) throw PlatformException(code: 'FAILED', message: 'no key for the restored ledger');
    key = nextKey!;
    previous = name;
    name = n;
    nextKey = null;
    await _at('ledgerCommit:after');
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
  Future<String> textNfc(String text) async => text;

  @override
  Future<({int bytes, String sha256})> docWrite(String path, String uri) async {
    await _at('docWrite');
    expect(uri, 'content://test/doc');
    document.parent.createSync(recursive: true);
    final bytes = File(path).readAsBytesSync();
    document.writeAsBytesSync(corruptWrites-- > 0 ? bytes.sublist(0, bytes.length ~/ 2) : bytes);
    return (bytes: document.lengthSync(), sha256: fileSha256(document.path));
  }

  @override
  Future<int> docFetch(String uri, String path) async {
    await _at('docFetch');
    fetches++;
    File(path).parent.createSync(recursive: true);
    if (document.existsSync()) {
      document.copySync(path);
    } else {
      File(path).writeAsBytesSync(const []);
    }
    return File(path).lengthSync();
  }

  @override
  Future<List<String>> rules() async => rulesById.values.toList();
  @override
  Future<void> saveRule(String id, String json) async {
    await _at('saveRule');
    rulesById[id] = json;
  }

  @override
  Future<void> deleteRule(String id) async => rulesById.remove(id);

  @override
  Future<List<Map<String, Object?>>> queueExport({required int after, int limit = 1000}) async => [
    for (final m in queue)
      if ((m['id']! as int) > after) m,
  ].take(limit).toList();

  @override
  Future<int> queueMaxId() async {
    await _at('queueMaxId');
    return queueMax;
  }

  @override
  Future<void> queueReserve(int atLeast) async {
    await _at('queueReserve');
    if (atLeast > reserved) reserved = atLeast;
  }

  @override
  Future<int> queueRestore(List<Map<String, Object?>> messages) async {
    restoredMessages.addAll(messages);
    return messages.length;
  }

  @override
  Future<bool> aiJobStart(String kind, {bool now = false}) async {
    started.add(kind);
    return true;
  }

  @override
  Future<String> appVersion() async => '1.0.0-test';
}

/// A queued message as `queueExport` gives it (synthetic).
Map<String, Object?> _queued(int id, {String status = 'processed', String body = 'Synthetic', String? result = '{}'}) =>
    {
      'id': id,
      'source': 'sms-live',
      'receivedAt': id * 10,
      'sentAt': id * 10 - 1,
      'sender': 'XX-TESTBK',
      'body': body,
      'status': status,
      'result': result,
    };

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
  Future<void> restore() => runRestoreJob(api, clock: clock, scheduler: jobs, gateWait: Duration.zero);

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

    test('with "Include message texts" every queued message goes in (paged, none left out)', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      api.queue.addAll([for (var id = 1; id <= 2300; id++) _queued(id, status: id == 2300 ? 'pending' : 'processed')]);
      await requestBackup();
      await backUp();
      final r = BackupReader.open(api.document.path, _pass, currentSchema: ledgerSchemaVersion);
      addTearDown(r.close);
      final m = r.messages()!;
      expect(m, hasLength(2300));
      expect((m.last.id, m.last.status, m.first.body), (2300, 'pending', 'Synthetic'));
      expect((await log().last())!.summary.messages, 2300);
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

      await requestBackup();
      await log().saveRestore(RestoreRun(phase: RestorePhase.waiting, file: '/x', updatedAt: now));
      await backUp();
      expect((await log().run())!.error, BackupError.restoring, reason: 'never while a restore runs');
    });

    test('a write that does not check out (read back) puts the backup there before back', () async {
      await seedLedger();
      await requestBackup();
      await backUp();
      final good = api.document.readAsBytesSync();
      final first = (await log().last())!;
      final store = await openLedger(api);
      final o = reading(amount: 5000, at: DateTime(2026, 11, 25, 10), payee: 'Later');
      await store.record(message('sms:30', o), o);
      await store.close();

      await requestBackup();
      api.corruptWrites = 1;
      await backUp();
      expect((await log().run())!.error, BackupError.notSaved);
      expect(api.document.readAsBytesSync(), good, reason: 'the backup before is back');
      expect((await log().last())!.at, first.at);
      expect(File(backupPreviousPath(dir.path)).existsSync(), isFalse);

      await requestBackup();
      await backUp();
      expect((await log().run())!.phase, BackupPhase.done);
      final r = BackupReader.open(api.document.path, _pass, currentSchema: ledgerSchemaVersion);
      expect(r.meta.count('txns'), 3);
      r.close();
    });

    test('a run cut off while copying keeps the copy it made and puts it back if the next write fails', () async {
      await seedLedger();
      await requestBackup();
      await backUp();
      final good = api.document.readAsBytesSync();
      // The process died mid-copy: the place holds half a file; the copy
      // of the backup before is still in the app's storage.
      File(backupPreviousPath(dir.path)).writeAsBytesSync(good);
      api.document.writeAsBytesSync(good.sublist(0, 100));
      final fetches = api.fetches;
      await requestBackup();
      api.failAt = 'docWrite';
      await backUp();
      expect(api.fetches, fetches, reason: 'the kept copy is not replaced by the half file');
      expect((await log().run())!.error, BackupError.placeGone);
      expect(api.document.readAsBytesSync(), good);
    });

    test('an automatic backup never writes one with far fewer payments over the last', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupAuto.key, '{"v":true}');
      api.secrets[autoSlot] = _pass;
      await log().savePlace(const BackupDestination(uri: 'content://test/doc', name: 'money.moneybackup'));
      await log().saveLast(
        BackupRecord(
          at: now.subtract(const Duration(days: 8)),
          bytes: 1,
          summary: BackupSummary(createdAt: now, payments: 40),
          place: 'money.moneybackup',
        ),
      );
      await backUp();
      expect((await log().run())!.error, BackupError.fewerPayments);
      expect(api.document.existsSync(), isFalse);
      // By hand it goes ahead (the owner chose it).
      await requestBackup();
      await backUp();
      expect((await log().run())!.phase, BackupPhase.done);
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
      expect(api.key, isNot('a1' * 32), reason: 'a new Keystore-wrapped key');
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
      expect(api.reserved, 10, reason: 'the same install: ids kept; new SMS ids stay above sms:10');
      expect(api.secrets.containsKey(restoreSlot), isFalse);
      expect(File(file).existsSync(), isFalse);
      expect(jobs.chained, [JobKind.insights]);
      expect(api.started, ['apply'], reason: 'messages since the backup come back now');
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
        expect((run.phase, run.error), (RestorePhase.failed, BackupError.restoreFailed), reason: step);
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

    test('a run cut off at any saved phase before the switch is taken over and finishes, with a new file', () async {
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
        await log().saveRestore(
          RestoreRun(
            phase: phase,
            file: file,
            updatedAt: now.subtract(restoreLease),
            ledgerName: name,
            owner: 'dead run',
            attempts: 1,
          ),
        );
        if (phase.index >= RestorePhase.writing.index) {
          // The process died while writing: half a file, the next key made.
          File('${dir.path}/$name').writeAsStringSync('half');
          await api.ledgerKeyNext();
        }
        expect(await postedIds(), before, reason: '$phase: the old ledger is still the one used');
        await restore();
        expect((await log().restore())!.phase, RestorePhase.done, reason: '$phase');
        expect(api.name, allOf(startsWith('ledger-'), isNot(name)), reason: '$phase: a new file');
        expect(File('${dir.path}/$name').existsSync(), isFalse, reason: '$phase: the cut file is gone');
        expect(await postedIds(), before.take(2), reason: '$phase');
      }
    });

    test('a run killed at each step: the ledger in use stays readable, and the next run finishes', () async {
      for (final step in ['ledgerKeyNext', 'queueReserve', 'ledgerCommit', 'ledgerCommit:after', 'saveRule']) {
        if (step != 'ledgerKeyNext') again();
        final file = await backupThenChange();
        final before = await postedIds();
        await confirm(file);
        final reached = Completer<void>();
        api.hooks[step] = () {
          reached.complete();
          return Completer<void>().future; // never ends: the process died here
        };
        unawaited(restore());
        await reached.future;
        final switched = step == 'ledgerCommit:after' || step == 'saveRule';
        expect(await postedIds(), switched ? before.take(2) : before, reason: '$step: a usable ledger');
        // A new run before the lease ends leaves it alone; after, it takes over.
        await restore();
        expect((await log().restore())!.phase.running, isTrue, reason: step);
        expect(jobs.scheduled[JobKind.restore], isNotNull, reason: '$step: looked at again when the lease ends');
        now = now.add(restoreLease);
        await restore();
        expect((await log().restore())!.phase, RestorePhase.done, reason: step);
        expect(await postedIds(), before.take(2), reason: step);
        expect(api.secrets.containsKey(restoreSlot), isFalse, reason: step);
      }
    });

    test('overlapping runs: a second run never touches the live one (the review reproducer)', () async {
      // A run that starts while another holds the lease leaves at once.
      var file = await backupThenChange();
      var before = await postedIds();
      await confirm(file);
      api.hooks['ledgerKeyNext'] = restore;
      await restore();
      expect((await log().restore())!.phase, RestorePhase.done);
      expect(File('${dir.path}/${api.name}').existsSync(), isTrue);
      expect(await postedIds(), before.take(2));

      // The first run stalls past its lease (a slow phone); a second takes
      // over and finishes; the first, resuming, finds it lost the lease and
      // stops before switching: it deletes and commits nothing.
      again();
      file = await backupThenChange();
      before = await postedIds();
      await confirm(file);
      String? taken;
      api.hooks['ledgerKeyNext'] = () async {
        now = now.add(restoreLease + const Duration(seconds: 1));
        await restore();
        taken = api.name;
      };
      await restore();
      final run = (await log().restore())!;
      expect(run.phase, RestorePhase.done);
      expect(api.name, taken, reason: 'the pointer is the second run\'s file');
      expect(File('${dir.path}/${api.name}').existsSync(), isTrue, reason: 'the live ledger is never deleted');
      expect(await postedIds(), before.take(2), reason: 'and opens with the restored payments');
    });

    test('a run past its attempts ends: failed before the switch (its file goes), the old ledger kept', () async {
      final file = await backupThenChange();
      final before = await postedIds();
      await confirm(file);
      File('${dir.path}/ledger-777.db').writeAsStringSync('half');
      await log().saveRestore(
        RestoreRun(
          phase: RestorePhase.writing,
          file: file,
          updatedAt: now.subtract(restoreLease),
          ledgerName: 'ledger-777.db',
          owner: 'dead run',
          attempts: restoreMaxAttempts,
        ),
      );
      await restore();
      final run = (await log().restore())!;
      expect((run.phase, run.error), (RestorePhase.failed, BackupError.interrupted));
      expect(File('${dir.path}/ledger-777.db').existsSync(), isFalse);
      expect(api.name, 'ledger.db');
      expect(await postedIds(), before);
      expect((api.secrets.containsKey(restoreSlot), File(file).existsSync()), (false, false));
    });

    test('after the switch every record is best-effort: one that fails is counted, the restore ends done', () async {
      final file = await backupThenChange();
      await confirm(file);
      api.failKey = Prefs.budgets.key;
      await restore();
      final run = (await log().restore())!;
      expect((run.phase, run.skipped), (RestorePhase.done, 1));
      expect(api.name, startsWith('ledger-'));
      expect(api.kv.entries['reminded:1'], '{"at":1}');
      expect(api.kv.entries.containsKey('reminded:2'), isFalse);
      expect(api.secrets.containsKey(restoreSlot), isFalse);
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

    test('message texts go back into the queue under their ids; one that fails a check is skipped', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      api.queue.addAll([_queued(5), _queued(6, body: 'x' * 4001)]);
      await requestBackup();
      await backUp();
      final file = '${dir.path}/m.moneybackup';
      api.document.copySync(file);
      await confirm(file);
      await restore();
      expect(api.restoredMessages.single, containsPair('id', 5));
      expect(jsonEncode(api.restoredMessages.single), contains('Synthetic'));
      expect((await log().restore())!.skipped, 1);
    });

    test('a backup from another install onto a phone that captured SMS: restored rows survive reconcile', () async {
      // The old phone: sms:5 (₹10) and sms:10 (₹20), with their texts.
      await seedLedger();
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      api.queue.addAll([_queued(5), _queued(10)]);
      await requestBackup();
      await backUp();
      final file = '${Directory.systemTemp.path}/other-${DateTime.now().microsecondsSinceEpoch}.moneybackup';
      api.document.copySync(file);
      addTearDown(() {
        if (File(file).existsSync()) File(file).deleteSync();
      });

      // The new phone: its own queue already gave ids 1..12; its events 5
      // and 10 are other payments.
      again();
      StoredEvent event(int id, int amount) {
        final o = reading(amount: amount, at: DateTime(2026, 12, 1, id), payee: 'New phone $id');
        final m = message('sms:$id', o);
        return StoredEvent.fromMap({
          'id': id,
          'source': 'sms-live',
          'receivedAt': m.receivedAt.millisecondsSinceEpoch,
          'sentAt': m.sentAt.millisecondsSinceEpoch,
          'sender': m.sender,
          'body': m.body,
          'result': jsonEncode(o.toJson()),
        });
      }

      final events = [event(5, 7000), event(10, 8000)];
      api.queueMax = 12;
      final own = await openLedger(api);
      for (final e in events) {
        await own.record(e.message, Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>));
      }
      await own.close();
      await confirm(file);
      await restore();
      expect((await log().restore())!.phase, RestorePhase.done);
      expect(api.reserved, 22, reason: 'the backup\'s ids moved by 12: sms:17, sms:22');
      expect([for (final m in api.restoredMessages) m['id']], [17, 22]);

      // The apply job's pass over this phone's queue.
      final store = await openLedger(api);
      await reconcileAll(store, events, from: DateTime(2000), fresh: () async => events);
      final posted = {for (final t in await store.posted()) t.amountMinor: t.id};
      expect(posted.keys.toSet(), {1000, 2000, 7000, 8000});
      expect([for (final e in await store.evidenceOf(posted[1000]!)) e.messageId], ['sms:17']);
      expect([for (final e in await store.evidenceOf(posted[2000]!)) e.messageId], ['sms:22']);
      expect([for (final e in await store.evidenceOf(posted[7000]!)) e.messageId], ['sms:5']);
      await store.close();
    });

    test('ledger writes are refused while a restore runs and on a ledger it replaced; reads work', () async {
      final file = await backupThenChange();
      final old = await openLedger(api);
      await confirm(file);
      final o = reading(amount: 4200, at: DateTime(2026, 11, 28, 10), payee: 'Blocked');
      final during = await openLedger(api);
      await expectLater(during.record(message('sms:50', o), o), throwsA(isA<LedgerBusy>()));
      expect(await during.posted(), hasLength(3), reason: 'reads still work');
      await during.close();
      await restore();
      await expectLater(old.record(message('sms:51', o), o), throwsA(isA<LedgerBusy>()), reason: 'the old file');
      await old.close();
      final current = await openLedger(api);
      await current.record(message('sms:52', o), o);
      expect(await current.posted(), hasLength(3));
      await current.close();
    });

    test('after a good open, ledger files a cut restore left a day ago are swept; recent ones kept', () async {
      await seedLedger();
      final old = File('${dir.path}/ledger-123.db')..writeAsStringSync('orphan');
      old.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
      final recent = File('${dir.path}/ledger-456.db')..writeAsStringSync('in progress?');
      await (await openLedger(api)).close();
      expect((old.existsSync(), recent.existsSync(), File('${dir.path}/ledger.db').existsSync()), (false, true, true));
    });
  });

  group('app start', () {
    test('an ended restore leaves no passphrase or kept file; weekly off leaves no kept passphrase', () async {
      api.secrets[restoreSlot] = _pass;
      api.secrets[autoSlot] = _pass;
      final kept = File(restoreFilePath(dir.path))..createSync(recursive: true);
      await log().saveRestore(RestoreRun(phase: RestorePhase.done, file: kept.path, updatedAt: now));
      await resumeBackups(api, jobs: jobs, now: clock);
      expect(
        (api.secrets.containsKey(restoreSlot), kept.existsSync(), api.secrets.containsKey(autoSlot)),
        (false, false, false),
      );
    });

    test('a running restore is scheduled again, its passphrase and file kept', () async {
      api.secrets[restoreSlot] = _pass;
      final kept = File(restoreFilePath(dir.path))..createSync(recursive: true);
      await log().saveRestore(RestoreRun(phase: RestorePhase.writing, file: kept.path, updatedAt: now));
      await resumeBackups(api, jobs: jobs, now: clock);
      expect(jobs.scheduled[JobKind.restore], now);
      expect((api.secrets.containsKey(restoreSlot), kept.existsSync()), (true, true));
    });
  });

  test('Prefs of the fake answer through the store (sanity)', () async {
    expect(await prefsOf(api).read(Prefs.backupAuto), isFalse);
  });
}
