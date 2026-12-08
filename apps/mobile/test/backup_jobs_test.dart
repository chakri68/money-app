// All payments, people, settings and messages in this file are synthetic test data.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max;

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
const _pair = BackupPlace(
  a: BackupDestination(uri: 'content://test/a', name: 'Money backup A.moneybackup'),
  b: BackupDestination(uri: 'content://test/b', name: 'Money backup B.moneybackup'),
);
const _rule =
    '{"id":"r1","signature":"s1","pattern":"Rs (?<amount>[0-9.]+)","kind":"transaction","version":1,'
    '"direction":"debit","fields":["amount"]}';

/// The capture channel as Kotlin answers it, in memory: the encrypted
/// store, the ledger pointer (key, file, the file a restore replaced and
/// its key, the next key and the one file it is for) with Kotlin's rules
/// (`LedgerFiles`: a commit needs the next key held for that file and the
/// file on disk; a drop refuses the current or replaced file and takes the
/// file's key with it; a revert goes back to the replaced file when the
/// current one is missing), the Keystore-wrapped slots, the picked pair of
/// documents (files, written and read back), confirmed formats and the
/// queue (ids reserved in a block).
/// [failAt] throws at that call, once; [hooks] run once at a call before it
/// acts (an overlapping job run, or a kill: a future that never ends).
class _Api extends CaptureApi {
  _Api(this.dir);
  final Directory dir;
  final kv = MemoryKeyValueStore();
  var key = 'a1' * 32;
  var name = 'ledger.db';
  String? previous;
  String? previousKey;
  String? nextKey;
  String? nextName;
  var _minted = 0;
  final secrets = <String, String>{};
  final rulesById = <String, String>{'r9': _rule.replaceAll('"r1"', '"r9"')};

  /// The queue, as `queueExport` pages it.
  final queue = <Map<String, Object?>>[];
  final restoredMessages = <Map<String, Object?>>[];
  int reserved = 0;
  int queueMax = 0;
  final started = <String>[];

  /// Writes of the document that store only half the bytes.
  var corruptWrites = 0;
  String? failAt;
  final hooks = <String, Future<void> Function()>{};

  /// The picked document [slot] (`a` or `b`) of the pair.
  File doc(String slot) => File('${dir.path}/picked/$slot.moneybackup');
  bool _on(String n) => File('${dir.path}/$n').existsSync();

  /// An SMS captured now: the queue's next id.
  int capture() => queueMax = reserved = max(reserved, queueMax) + 1;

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
  Future<LedgerTarget> ledgerTarget() async => LedgerTarget(key: key, name: name, previous: previous, next: nextName);
  @override
  Future<String> ledgerDirectory() async => dir.path;
  @override
  Future<String> ledgerKeyNext(String n, {String? replacing}) async {
    await _at('ledgerKeyNext');
    final held = nextKey == null ? null : nextName;
    if (n == name || n == previous || (held != null && held != n && held != replacing)) {
      throw PlatformException(code: 'FAILED', message: 'not a file a restore may write now');
    }
    if (nextKey != null && nextName == n) return nextKey!;
    nextName = n;
    return nextKey = (++_minted).toRadixString(16).padLeft(2, '0') * 32;
  }

  @override
  Future<void> ledgerCommit(String n) async {
    await _at('ledgerCommit');
    if (n == name) return;
    if (nextKey == null || nextName != n) throw PlatformException(code: 'FAILED', message: 'no key for this ledger');
    if (!_on(n)) throw PlatformException(code: 'FAILED', message: 'the restored ledger is missing');
    previousKey = key;
    key = nextKey!;
    previous = name;
    name = n;
    nextKey = nextName = null;
    await _at('ledgerCommit:after');
  }

  @override
  Future<void> ledgerDiscardNext(String n) async {
    if (nextName == n) nextKey = nextName = null;
  }

  @override
  Future<bool> ledgerDrop(String n) async {
    await _at('ledgerDrop');
    if (n == name || n == previous) return false;
    if (nextName == n) nextKey = nextName = null;
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File('${dir.path}/$n$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    return true;
  }

  @override
  Future<bool> ledgerDropPrevious(String n) async {
    if (previous != n || !_on(name)) return false;
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File('${dir.path}/$n$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    previous = previousKey = null;
    return true;
  }

  @override
  Future<LedgerTarget> ledgerRevert(String n) async {
    final back = previous;
    if (n == name && !_on(name) && back != null && _on(back) && previousKey != null) {
      key = previousKey!;
      name = back;
      previous = previousKey = null;
    }
    return ledgerTarget();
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
    expect(uri, anyOf('content://test/a', 'content://test/b'));
    writes.add(uri);
    final document = doc(uri.split('/').last);
    document.parent.createSync(recursive: true);
    final bytes = File(path).readAsBytesSync();
    document.writeAsBytesSync(corruptWrites-- > 0 ? bytes.sublist(0, bytes.length ~/ 2) : bytes);
    return (bytes: document.lengthSync(), sha256: fileSha256(document.path));
  }

  /// The documents written, in order.
  final writes = <String>[];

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
  Future<int> queueReserveBlock(int count) async {
    await _at('queueReserveBlock');
    final base = max(reserved, queueMax);
    reserved = base + count;
    return base;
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

  Future<void> choosePair() async {
    if (await log().place() == null) await log().savePlace(_pair);
  }

  Future<void> requestBackup() async {
    api.secrets[onceSlot] = _pass;
    await choosePair();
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
      expect((last.at, last.place, last.bytes), (now, 'Money backup A.moneybackup', api.doc('a').lengthSync()));
      expect((last.summary.payments, last.summary.people, last.summary.splits, last.summary.messages), (2, 1, 1, null));
      expect(api.secrets.containsKey(onceSlot), isFalse, reason: 'a one-time passphrase never outlives the run');
      expect(File(backupTempPath(dir.path)).existsSync(), isFalse);

      final r = BackupReader.open(api.doc('a').path, _pass, currentSchema: ledgerSchemaVersion);
      addTearDown(r.close);
      r.verify();
      expect(r.kv(), {Prefs.budgets.key: '{"v":[{"category":null,"limit":500000}]}', 'reminded:1': '{"at":1}'});
      expect(r.rules().single.id, 'r9');
      expect(r.messages(), isNull, reason: 'message texts stay on the phone by default');
      expect(r.meta.appVersion, '1.0.0-test');
      expect(
        () => BackupReader.open(api.doc('a').path, 'not the passphrase', currentSchema: 9),
        throwsA(isA<WrongPassphrase>()),
      );
    });

    test('with "Include message texts" every queued message goes in (paged, none left out)', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      api.queue.addAll([for (var id = 1; id <= 2300; id++) _queued(id, status: id == 2300 ? 'pending' : 'processed')]);
      await requestBackup();
      await backUp();
      final r = BackupReader.open(api.doc('a').path, _pass, currentSchema: ledgerSchemaVersion);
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

    Future<void> addPayment(int amount, String id) async {
      final store = await openLedger(api);
      final o = reading(amount: amount, at: DateTime(2026, 11, 25, 10), payee: 'Later');
      await store.record(message(id, o), o);
      await store.close();
    }

    int paymentsIn(String slot) {
      final r = BackupReader.open(api.doc(slot).path, _pass, currentSchema: ledgerSchemaVersion);
      try {
        r.verify();
        return r.meta.count('txns');
      } finally {
        r.close();
      }
    }

    test('backups take turns between the two files: each replaces the older (A, B, A…)', () async {
      await seedLedger();
      for (final (i, slot) in [(0, 'a'), (1, 'b'), (2, 'a')]) {
        if (i > 0) await addPayment(3000 + i, 'sms:${30 + i}');
        now = now.add(const Duration(days: 1));
        await requestBackup();
        await backUp();
        expect((await log().run())!.phase, BackupPhase.done, reason: slot);
        expect(api.writes.last, 'content://test/$slot');
        final last = (await log().last())!;
        expect((last.slot.name, last.place, last.at), (slot, 'Money backup ${slot.toUpperCase()}.moneybackup', now));
      }
      expect((paymentsIn('a'), paymentsIn('b')), (4, 3), reason: 'B still holds the backup before');
      expect((await log().slot(BackupSlot.b))!.summary.payments, 3);
    });

    test('a write that does not check out leaves the newer file whole; the next run writes the same file', () async {
      await seedLedger();
      await requestBackup();
      await backUp();
      final good = api.doc('a').readAsBytesSync();
      final first = (await log().last())!;
      await addPayment(5000, 'sms:30');

      now = now.add(const Duration(days: 1));
      await requestBackup();
      api.corruptWrites = 1;
      await backUp();
      expect((await log().run())!.error, BackupError.notSaved);
      expect(api.writes, ['content://test/a', 'content://test/b'], reason: 'the newer file is never written');
      expect(api.doc('a').readAsBytesSync(), good);
      expect((await log().last())!.at, first.at, reason: 'the good one is still the last');
      expect(await log().slot(BackupSlot.b), isNull, reason: 'a half-written file does not count');

      await requestBackup();
      await backUp();
      expect(api.writes.last, 'content://test/b');
      expect((paymentsIn('a'), paymentsIn('b')), (2, 3));
    });

    test('a run cut off mid-copy leaves the other file whole and is no backup; the next run rewrites it', () async {
      await seedLedger();
      await requestBackup();
      await backUp();
      final good = api.doc('a').readAsBytesSync();
      await addPayment(5000, 'sms:30');
      now = now.add(const Duration(days: 1));
      await requestBackup();
      final reached = Completer<void>();
      api.hooks['docWrite'] = () {
        // The process dies while the provider holds half a file.
        api.doc('b')
          ..createSync(recursive: true)
          ..writeAsBytesSync(good.sublist(0, 100));
        reached.complete();
        return Completer<void>().future;
      };
      unawaited(backUp());
      await reached.future;
      expect((await log().slot(BackupSlot.b), (await log().last())!.slot), (null, BackupSlot.a));
      expect(api.doc('a').readAsBytesSync(), good, reason: 'the last good backup is whole at the place');
      expect(paymentsIn('a'), 2);

      now = now.add(const Duration(days: 1));
      await requestBackup();
      await backUp();
      expect(api.writes.last, 'content://test/b', reason: 'the cut file is the one written next');
      expect((paymentsIn('b'), (await log().last())!.slot), (3, BackupSlot.b));
    });

    test('the turn goes by the backup counter, not the clock: a clock set back still replaces the older', () async {
      await seedLedger();
      for (final (i, slot) in [(0, 'a'), (1, 'b'), (2, 'a'), (3, 'b')]) {
        // The clock goes back a day each time.
        now = now.subtract(const Duration(days: 1));
        await requestBackup();
        await backUp();
        expect(api.writes.last, 'content://test/$slot', reason: 'run $i');
        final last = (await log().last())!;
        expect((last.slot.name, last.summary.sequence), (slot, i + 1), reason: 'the last one is the newest');
      }
      final r = BackupReader.open(api.doc('b').path, _pass, currentSchema: ledgerSchemaVersion);
      expect(r.meta.sequence, 4, reason: 'written into the meta');
      r.close();
    });

    test('with the app lock on, the backup says so (a hint, never restored)', () async {
      await seedLedger();
      await api.kv.write(Prefs.lock.key, Prefs.lock.encode(const LockPref(on: true))!);
      await requestBackup();
      await backUp();
      final r = BackupReader.open(api.doc('a').path, _pass, currentSchema: ledgerSchemaVersion);
      expect(r.meta.hints, {'lock'});
      expect(r.kv().containsKey(Prefs.lock.key), isFalse);
      r.close();
    });

    test('an automatic backup never writes one with far fewer payments over the last', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupAuto.key, '{"v":true}');
      api.secrets[autoSlot] = _pass;
      await choosePair();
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
      expect(api.doc('a').existsSync(), isFalse);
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
      await choosePair();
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
      final r = BackupReader.open(api.doc('a').path, _pass, currentSchema: ledgerSchemaVersion);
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
      api.doc('a').copySync(file);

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
          await api.ledgerKeyNext(name);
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

      final bytes = api.doc('a').readAsBytesSync();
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
      api.doc('a').copySync(file);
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
      api.doc('a').copySync(file);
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
      api.doc('a').copySync(file);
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

    test('the model\'s readings go with message texts and come back under the messages\' new ids', () async {
      // The old phone: sms:5 and sms:10 read by the model; read:99's message
      // is gone from the queue.
      await seedLedger();
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      api.queue.addAll([_queued(5), _queued(10)]);
      await api.kv.write('read:5', '{"raw":"five","model":"m","prompt":1,"ms":1}');
      await api.kv.write('read:10', '{"raw":"ten","model":"m","prompt":1,"ms":1}');
      await api.kv.write('read:99', '{"raw":"gone","model":"m","prompt":1,"ms":1}');
      await requestBackup();
      await backUp();
      final file = '${Directory.systemTemp.path}/reads-${DateTime.now().microsecondsSinceEpoch}.moneybackup';
      api.doc('a').copySync(file);
      addTearDown(() {
        if (File(file).existsSync()) File(file).deleteSync();
      });

      // Another install whose queue already gave ids 1..12.
      again();
      api.queueMax = 12;
      await confirm(file);
      await restore();
      expect((await log().restore())!.phase, RestorePhase.done);
      final reads = await api.kv.read('read:');
      expect(reads.keys.toSet(), {'read:17', 'read:22'}, reason: 'moved by 12 with their messages; read:99 had none');
      expect(reads['read:17'], contains('"five"'));
      expect(reads['read:22'], contains('"ten"'));
    });

    test('without message texts no reading goes in; a reading the phone already has is kept', () async {
      await seedLedger();
      api.queue.addAll([_queued(5)]);
      await api.kv.write('read:5', '{"raw":"old phone","model":"m","prompt":1,"ms":1}');
      await requestBackup();
      await backUp();
      final reader = BackupReader.open(api.doc('a').path, _pass, currentSchema: ledgerSchemaVersion);
      try {
        expect(reader.kv().keys.where((k) => k.startsWith('read:')), isEmpty);
      } finally {
        reader.close();
      }

      // Same install, texts on: the phone's newer reading of sms:5 stays.
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      await requestBackup();
      await backUp();
      final file = '${dir.path}/same.moneybackup';
      api.doc('b').copySync(file);
      await api.kv.write('read:5', '{"raw":"newer","model":"m","prompt":1,"ms":1}');
      await confirm(file);
      await restore();
      expect((await api.kv.read('read:'))['read:5'], contains('"newer"'));
    });

    test('the review interleave, drop first: the stale run cannot commit; the old ledger is kept', () async {
      // Run A stalls just before its commit, past its lease. Run B takes
      // over, deletes A's file (Kotlin: not named by the pointer) and then
      // fails before its own switch. A resumes: its commit is refused (its
      // file and key are gone), and it touches nothing else.
      final file = await backupThenChange();
      final before = await postedIds();
      await confirm(file);
      String? aFile;
      api.hooks['ledgerCommit'] = () async {
        aFile = (await log().restore())!.ledgerName;
        now = now.add(restoreLease + const Duration(seconds: 1));
        api.failAt = 'queueReserve';
        await restore();
      };
      await restore();
      final run = (await log().restore())!;
      expect((run.phase, run.error), (RestorePhase.failed, BackupError.restoreFailed));
      expect((api.name, api.nextKey), ('ledger.db', null));
      expect(File('${dir.path}/$aFile').existsSync(), isFalse);
      expect(await postedIds(), before, reason: 'the old ledger opens, whole');
      expect(File('${dir.path}/ledger.db').existsSync(), isTrue, reason: 'never dropped for a missing file');
    });

    test('the review interleave, commit first: the taker never deletes the file the stale run switched to', () async {
      // B reads the pointer (old) before A's commit and tries to drop A's
      // file after it: Kotlin refuses (it is current now), and B, seeing
      // the switch, finishes the restore A started.
      final file = await backupThenChange();
      final before = await postedIds();
      await confirm(file);
      final bAtDrop = Completer<void>();
      final aCommitted = Completer<void>();
      Future<void>? b;
      api.hooks['ledgerCommit'] = () async {
        now = now.add(restoreLease + const Duration(seconds: 1));
        api.hooks['ledgerDrop'] = () {
          bAtDrop.complete();
          return aCommitted.future;
        };
        b = restore();
        await bAtDrop.future;
      };
      api.hooks['ledgerCommit:after'] = () async => aCommitted.complete();
      await restore();
      await b;
      final run = (await log().restore())!;
      expect(run.phase, RestorePhase.done);
      expect(api.name, run.ledgerName, reason: 'the file A switched to');
      expect(File('${dir.path}/${api.name}').existsSync(), isTrue, reason: 'the live ledger is never deleted');
      expect(await postedIds(), before.take(2));
    });

    test('a run stalled before its key cannot replace the key of the run that took over', () async {
      // A saved its file name and stalls in ledgerKeyNext past its lease; B
      // takes over, drops A's (not yet written) file, makes its own key
      // and reaches its commit; then A asks for its key: refused, so B's
      // key stands and B finishes.
      final file = await backupThenChange();
      final before = await postedIds();
      await confirm(file);
      final bAtCommit = Completer<void>();
      final aDone = Completer<void>();
      Future<void>? b;
      api.hooks['ledgerKeyNext'] = () async {
        now = now.add(restoreLease + const Duration(seconds: 1));
        api.hooks['ledgerCommit'] = () {
          bAtCommit.complete();
          return aDone.future;
        };
        b = restore();
        await bAtCommit.future;
      };
      await restore();
      aDone.complete();
      await b;
      final run = (await log().restore())!;
      expect(run.phase, RestorePhase.done, reason: 'the takeover is never made to fail');
      expect(api.name, run.ledgerName);
      expect(await postedIds(), before.take(2));
    });

    test('a key left held by an ended restore does not block the next one', () async {
      final file = await backupThenChange();
      await api.ledgerKeyNext('ledger-5.db');
      File('${dir.path}/ledger-5.db').writeAsStringSync('left');
      await confirm(file);
      await restore();
      expect((await log().restore())!.phase, RestorePhase.done);
      expect(File('${dir.path}/ledger-5.db').existsSync(), isFalse);
    });

    test('opening never creates a missing restored ledger: back to the replaced one, else no ledger', () async {
      await seedLedger();
      final before = await postedIds();
      // A commit that should not have happened: the pointer names a file
      // that is not there, the old one is still the replaced file.
      api
        ..previous = 'ledger.db'
        ..previousKey = api.key
        ..name = 'ledger-9.db'
        ..key = 'bb' * 32;
      expect(await postedIds(), before, reason: 'the replaced ledger, under its own key');
      expect((api.name, api.previous), ('ledger.db', null));
      expect(File('${dir.path}/ledger-9.db').existsSync(), isFalse, reason: 'no empty ledger made');
      expect(File('${dir.path}/ledger.db').existsSync(), isTrue);

      api.name = 'ledger-9.db';
      await expectLater(openLedger(api), throwsStateError, reason: 'nothing to go back to: no ledger');
      expect(File('${dir.path}/ledger-9.db').existsSync(), isFalse);
    });

    test('an SMS captured while a restore from another install runs never takes a restored id', () async {
      await seedLedger();
      await api.kv.write(Prefs.backupMessages.key, '{"v":true}');
      api.queue.addAll([_queued(5), _queued(10)]);
      await requestBackup();
      await backUp();
      final file = '${Directory.systemTemp.path}/sms-${DateTime.now().microsecondsSinceEpoch}.moneybackup';
      api.doc('a').copySync(file);
      addTearDown(() {
        if (File(file).existsSync()) File(file).deleteSync();
      });
      again();
      api.queueMax = 12;
      await seedLedger();
      await confirm(file);
      int? captured;
      // Between the reservation and the switch (writing takes seconds).
      api.hooks['ledgerKeyNext'] = () async => captured = api.capture();
      await restore();
      expect((await log().restore())!.phase, RestorePhase.done);
      final restoredIds = [for (final m in api.restoredMessages) m['id']];
      expect(restoredIds, [17, 22]);
      expect(captured, 23, reason: 'above the reserved block');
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
