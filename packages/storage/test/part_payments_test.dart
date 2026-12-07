// All messages, readings and names in this file are synthetic test data.
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions, QueryExecutor;
import 'package:drift/native.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'groups_test.dart' show undoSchema9;

import 'drift/ledger/generated/schema_v7.dart' show DatabaseAtV7;
import 'ledger_store_test.dart' show fixedClock, reading, t0;
import 'people_test.dart' show v7Shares;
import 'splits_test.dart' show post;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('part payments', () {
    late LedgerStore store;
    late String txn;
    late int asha;
    late int ravi;
    var now = fixedClock;
    setUp(() async {
      now = fixedClock;
      store = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
      txn = await post(store, 'sms:1', reading(amount: 3000));
      await store.saveSplit(
        txn,
        method: SplitMethod.amounts,
        yourMinor: 1000,
        shares: const [ShareInput('Asha', 1000), ShareInput('Ravi', 1000)],
      );
      final people = await store.people();
      asha = people.firstWhere((p) => p.name == 'Asha').id;
      ravi = people.firstWhere((p) => p.name == 'Ravi').id;
    });
    tearDown(() => store.close());

    Future<StoredShare> share(int person) async =>
        (await store.split(txn))!.shares.firstWhere((x) => x.person.id == person);

    test('a part payment is kept, settles when it covers the share, never goes past it or below 0', () async {
      var r = await store.payShare(txn, ravi, 400);
      expect((r.appliedMinor, r.paidMinor, r.changed), (400, 400, true));
      var s = await share(ravi);
      expect((s.paidMinor, s.openMinor, s.settled), (400, 600, false));

      now = fixedClock.add(const Duration(days: 1));
      r = await store.payShare(txn, ravi, 900);
      expect((r.appliedMinor, r.paidMinor), (600, 1000), reason: 'only what was owed is applied');
      s = await share(ravi);
      expect((s.paidMinor, s.openMinor, s.settledAt), (1000, 0, now));

      r = await store.payShare(txn, ravi, -600);
      expect((r.appliedMinor, r.paidMinor), (-600, 400));
      expect((await share(ravi)).settled, isFalse);
      r = await store.payShare(txn, ravi, -1000);
      expect((r.appliedMinor, r.paidMinor), (-400, 0));
      expect((await share(asha)).paidMinor, 0, reason: 'only that share changes');
      await expectLater(store.payShare(txn, 999, 1), throwsA(isA<StateError>()));
      await expectLater(store.payShare('txn:99', ravi, 1), throwsA(isA<StateError>()));
    });

    test('a write that settles it stamps its settle time; a retry tells it apart from a settle by hand', () async {
      final stamp = DateTime(2026, 12, 4, 9, 30);
      var r = await store.payShare(txn, ravi, 1000, expectedPaid: 0, at: stamp);
      expect(r.settledAt?.millisecondsSinceEpoch, stamp.millisecondsSinceEpoch);
      r = await store.payShare(txn, ravi, 1000, expectedPaid: 0, at: stamp);
      expect((r.changed, r.settledAt?.millisecondsSinceEpoch), (false, stamp.millisecondsSinceEpoch));
      await store.settleShare(txn, asha, settled: true);
      r = await store.payShare(txn, asha, 1000, expectedPaid: 0, at: stamp);
      expect(
        (r.changed, r.settledAt?.millisecondsSinceEpoch),
        (false, now.millisecondsSinceEpoch),
        reason: 'settled by hand at its own time',
      );
    });

    test('with an expected paid amount, a retry applies nothing', () async {
      var r = await store.payShare(txn, ravi, 300, expectedPaid: 0);
      expect((r.appliedMinor, r.changed), (300, true));
      r = await store.payShare(txn, ravi, 300, expectedPaid: 0);
      expect((r.appliedMinor, r.paidMinor, r.changed), (0, 300, false));
      expect((await share(ravi)).paidMinor, 300);
    });

    test('marking settled pays it in full; reopening clears what was paid', () async {
      await store.payShare(txn, asha, 250);
      await store.settleShare(txn, asha, settled: true);
      expect(((await share(asha)).paidMinor, (await share(asha)).settled), (1000, true));
      await store.settleShare(txn, asha, settled: false);
      expect(((await share(asha)).paidMinor, (await share(asha)).settled), (0, false));
    });

    test('an edit caps what was paid at the new amount; a merge adds paid amounts', () async {
      await store.payShare(txn, ravi, 800);
      var s = await store.saveSplit(
        txn,
        method: SplitMethod.amounts,
        yourMinor: 2400,
        shares: const [ShareInput('Asha', 100), ShareInput('Ravi', 500)],
      );
      expect([for (final x in s.shares) (x.amountMinor, x.paidMinor, x.settled)], [(100, 0, false), (500, 500, true)]);

      final t2 = await post(store, 'sms:2', reading(amount: 3000, at: t0.add(const Duration(hours: 1))));
      await store.saveSplit(
        t2,
        method: SplitMethod.amounts,
        yourMinor: 1000,
        shares: const [ShareInput('Asha', 1000), ShareInput('Ravi K', 1000)],
      );
      final raviK = (await store.people()).firstWhere((p) => p.name == 'Ravi K').id;
      await store.saveSplit(
        t2,
        method: SplitMethod.amounts,
        yourMinor: 0,
        shares: const [ShareInput('Asha', 1000), ShareInput('Ravi', 1000), ShareInput('Ravi K', 1000)],
      );
      await store.payShare(t2, ravi, 300);
      await store.payShare(t2, raviK, 200);
      await store.mergePeople(raviK, into: ravi);
      s = (await store.split(t2))!;
      final merged = s.shares.firstWhere((x) => x.person.id == ravi);
      expect((merged.amountMinor, merged.paidMinor, merged.settled), (2000, 500, false));
    });

    test('property: paid stays between 0 and the amount, settled exactly when it covers it', () async {
      final rnd = Random(8);
      final people = [asha, ravi];
      for (var i = 0; i < 400; i++) {
        final p = people[rnd.nextInt(2)];
        switch (rnd.nextInt(4)) {
          case 0:
            await store.settleShare(txn, p, settled: rnd.nextBool());
          case 1:
            final a = 1 + rnd.nextInt(1500);
            final b = 1 + rnd.nextInt(1500);
            await store.saveSplit(
              txn,
              method: SplitMethod.amounts,
              yourMinor: 3000 - a - b,
              shares: [
                ShareInput('Asha', a, personId: asha),
                ShareInput('Ravi', b, personId: ravi),
              ],
            );
          default:
            final before = (await share(p)).paidMinor;
            final delta = rnd.nextInt(1200) - 500;
            final r = await store.payShare(txn, p, delta);
            expect(r.paidMinor - before, r.appliedMinor);
        }
        for (final x in (await store.split(txn))!.shares) {
          expect(x.paidMinor, inInclusiveRange(0, x.amountMinor), reason: 'step $i');
          expect(x.settled, x.paidMinor >= x.amountMinor, reason: 'step $i');
          expect(x.openMinor, x.amountMinor - x.paidMinor);
        }
      }
    });
  });

  group('schema version 8 (part payments) on a file', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('part_payments_test');
      path = '${dir.path}/ledger.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// A ledger at schema 7 with a split: Asha's share settled, Ravi's open;
    /// encrypted with [key] when given.
    Future<String> v7File({String? at, String? key}) async {
      void setup(Database db) => key == null ? null : prepareLedgerConnection(db, hexKey: key);
      final s = LedgerStore.open(NativeDatabase(File(at ?? path), setup: setup), clock: () => fixedClock);
      final txn = await post(s, 'sms:1', reading(amount: 1000));
      await s.saveSplit(
        txn,
        method: SplitMethod.equal,
        yourMinor: 334,
        shares: const [ShareInput('Asha', 333), ShareInput('Ravi', 333)],
      );
      await s.settleShare(txn, (await s.people()).first.id, settled: true);
      await s.close();
      final raw = sqlite3.open(at ?? path);
      setup(raw);
      undoSchema9(raw);
      raw.execute('ALTER TABLE split_shares DROP COLUMN paid_minor');
      raw.execute('PRAGMA user_version = 7');
      raw.close();
      return txn;
    }

    Set<String> schemaOf(String file, {String? key}) {
      final db = sqlite3.open(file);
      if (key != null) prepareLedgerConnection(db, hexKey: key);
      try {
        return {
          for (final r in db.select(
            "SELECT type, name, tbl_name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'",
          ))
            if (r['type'] == 'table')
              'table ${r['name']} ${db.select('PRAGMA table_info("${r['name']}")').map((c) => '${c['name']} ${c['type']} ${c['notnull']} ${c['pk']}').join(', ')}'
            else
              '${r['type']} ${r['name']} on ${r['tbl_name']}',
        };
      } finally {
        db.close();
      }
    }

    List<String> rows({String? at, String? key, String sql = '$v7Shares ORDER BY 1, 2'}) {
      final db = sqlite3.open(at ?? path);
      if (key != null) prepareLedgerConnection(db, hexKey: key);
      try {
        return [for (final r in db.select(sql)) r.values.toString()];
      } finally {
        db.close();
      }
    }

    int version({String? at, String? key}) =>
        int.parse(rows(at: at, key: key, sql: 'PRAGMA user_version').single.replaceAll(RegExp(r'[\[\]]'), ''));

    Future<void> expectPaid(LedgerStore s, String txn) async {
      final split = (await s.split(txn))!;
      expect(
        [for (final x in split.shares) (x.person.name, x.amountMinor, x.paidMinor, x.settled)],
        [('Asha', 333, 333, true), ('Ravi', 333, 0, false)],
        reason: 'a share settled before part payments was paid in full',
      );
      final ravi = split.shares.last.person.id;
      expect((await s.payShare(txn, ravi, 100)).paidMinor, 100, reason: 'the new column works');
    }

    test('the test file is a real v7 file', () async {
      await v7File();
      final reference = '${dir.path}/v7.db';
      final v7 = DatabaseAtV7(NativeDatabase(File(reference)));
      await v7.customSelect('SELECT 1').get();
      await v7.close();
      expect(schemaOf(path), schemaOf(reference));
      expect(version(), 7);
    });

    test('a v7 ledger upgrades in place: rows kept, settled shares paid in full', () async {
      final txn = await v7File();
      final before = rows();
      final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectPaid(s, txn);
      await s.close();
      expect(version(), ledgerSchemaVersion);
      expect(rows(), before, reason: 'no other column of a share changed');
      final fresh = '${dir.path}/fresh.db';
      final f = LedgerStore.open(NativeDatabase(File(fresh)), clock: () => fixedClock);
      await f.people();
      await f.close();
      expect(schemaOf(path), schemaOf(fresh));
    });

    test('an encrypted 7 → 8 upgrade cut short (column added, nothing filled, version 7) completes', () async {
      const key = 'f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6f6';
      void setup(Database db) => prepareLedgerConnection(db, hexKey: key);
      final txn = await v7File(key: key);
      final raw = sqlite3.open(path);
      setup(raw);
      raw.execute('ALTER TABLE split_shares ADD COLUMN paid_minor INTEGER NOT NULL DEFAULT 0');
      raw.close();
      final s = LedgerStore.open(NativeDatabase(File(path), setup: setup), clock: () => fixedClock);
      await expectPaid(s, txn);
      await s.close();
      expect(version(key: key), ledgerSchemaVersion);
      expect(rows(key: key, sql: 'PRAGMA integrity_check').single, '[ok]');
      final plain = sqlite3.open(path);
      expect(() => plain.select('SELECT count(*) FROM split_shares'), throwsA(anything), reason: 'still encrypted');
      plain.close();
    });

    test('a 7 → 8 upgrade run again (version set back to 7) changes nothing, part payments kept', () async {
      final txn = await v7File();
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectPaid(s, txn);
      await s.close();
      final all = 'SELECT * FROM split_shares ORDER BY 1, 2';
      final before = rows(sql: all);
      final raw = sqlite3.open(path);
      raw.execute('PRAGMA user_version = 7');
      raw.close();
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect((await s.split(txn))!.shares.last.paidMinor, 100);
      await s.close();
      expect(rows(sql: all), before);
      expect(version(), ledgerSchemaVersion);
    });

    for (final encrypted in [false, true]) {
      test('two engines opening a${encrypted ? 'n encrypted' : ''} v7 ledger at once both upgrade it', () async {
        final file = path; // this test's file, whatever setUp does after a timeout
        final folder = File(file).parent;
        const key = 'a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7a7';
        void setup(Database db) {
          if (encrypted) {
            prepareLedgerConnection(db, hexKey: key);
          } else {
            db.execute('PRAGMA busy_timeout = 5000');
            db.execute('PRAGMA journal_mode = WAL');
          }
        }

        for (var round = 0; round < 5; round++) {
          if (path != file) return;
          final txn = await v7File(at: file, key: encrypted ? key : null);
          QueryExecutor connect() => NativeDatabase.createInBackground(File(file), setup: setup);
          final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
          final split = (await stores[0].split(txn))!;
          await Future.wait([stores[0].payShare(txn, split.shares.last.person.id, 50), stores[1].people()]);
          expect(
            [for (final x in (await stores[1].split(txn))!.shares) (x.paidMinor, x.settled)],
            [(333, true), (50, false)],
            reason: 'round $round',
          );
          for (final x in stores) {
            await x.close();
          }
          expect(version(at: file, key: encrypted ? key : null), ledgerSchemaVersion);
          for (final f in folder.listSync()) {
            f.deleteSync();
          }
        }
      }, timeout: const Timeout(Duration(minutes: 3)));
    }
  });
}
