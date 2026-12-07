// All messages, readings and names in this file are synthetic test data.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart' hide Skip;

import 'drift/ledger/generated/schema.dart';
import 'ledger_store_test.dart' show fixedClock, message, reading, t0;

/// Records [id] with [o] and returns the transaction it posted.
Future<String> post(LedgerStore store, String id, Observation o) async {
  await store.record(message(id, o), o);
  return (await store.observation(id))!.txnId!;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late LedgerStore store;
  late String txn;
  var now = fixedClock;
  setUp(() async {
    now = fixedClock;
    store = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
    txn = await post(store, 'sms:1', reading(amount: 90001));
  });
  tearDown(() => store.close());

  Future<StoredSplit> equalSplit(List<String> names, {String? id}) {
    final p = splitEqually(90001, names.length);
    return store.saveSplit(
      id ?? txn,
      method: SplitMethod.equal,
      yourMinor: p.yourMinor,
      shares: [for (final (i, n) in names.indexed) ShareInput(n, p.othersMinor[i])],
    );
  }

  test('a split is stored with its people, who are remembered by name', () async {
    final s = await equalSplit(['Asha', ' Ravi  Kumar ']);
    expect(s.txnId, txn);
    expect(s.totalMinor, 90001);
    expect(s.direction, Direction.debit);
    expect(s.method, SplitMethod.equal);
    expect(s.yourMinor, 30001);
    expect(
      [for (final x in s.shares) (x.person.name, x.amountMinor, x.settled)],
      [('Asha', 30000, false), ('Ravi Kumar', 30000, false)],
    );
    expect(s.parts.totalMinor, 90001);
    expect((await store.people()).map((p) => p.name), ['Asha', 'Ravi Kumar']);

    // The same names in another case are the same people.
    final t2 = await post(store, 'sms:2', reading(amount: 90001, at: t0.add(const Duration(hours: 2))));
    final s2 = await equalSplit(['asha', 'RAVI kumar'], id: t2);
    expect(s2.shares.map((x) => x.person), s.shares.map((x) => x.person));
    expect((await store.people()).length, 2);
    expect((await store.splits()).map((x) => x.txnId), unorderedEquals([txn, t2]));
  });

  test('refuses parts that do not add up, negative parts, blank or repeated names, unposted payments', () async {
    Future<StoredSplit> save(int yours, List<ShareInput> shares, {String? id}) =>
        store.saveSplit(id ?? txn, method: SplitMethod.amounts, yourMinor: yours, shares: shares);
    await expectLater(save(1, [const ShareInput('Asha', 90001)]), throwsA(isA<InvalidSplit>()));
    await expectLater(save(90002, [const ShareInput('Asha', -1)]), throwsA(isA<InvalidSplit>()));
    await expectLater(save(90001, []), throwsA(isA<InvalidSplit>()));
    await expectLater(save(90001, [const ShareInput('Asha', 0)]), throwsA(isA<InvalidSplit>()));
    await expectLater(save(1, [const ShareInput('  ', 90000)]), throwsA(isA<InvalidSplit>()));
    await expectLater(
      save(1, [const ShareInput('Asha', 45000), const ShareInput('ASHA', 45000)]),
      throwsA(isA<InvalidSplit>()),
    );
    await expectLater(save(1, [const ShareInput('Asha', 90000)], id: 'txn:99'), throwsA(isA<StateError>()));
    expect(await store.splits(), isEmpty);
    expect(await store.people(), isEmpty, reason: 'nothing is remembered from a refused split');
  });

  test('settle and undo a share; an edit keeps what was paid, capped at the new amount', () async {
    await equalSplit(['Asha', 'Ravi']);
    final asha = (await store.people()).firstWhere((p) => p.name == 'Asha');
    final ravi = (await store.people()).firstWhere((p) => p.name == 'Ravi');
    now = fixedClock.add(const Duration(days: 1));
    await store.settleShare(txn, asha.id, settled: true);
    await store.settleShare(txn, ravi.id, settled: true);
    var s = (await store.split(txn))!;
    expect(s.shares.map((x) => x.settledAt), [now, now]);
    await store.settleShare(txn, ravi.id, settled: false);
    expect((await store.split(txn))!.shares.map((x) => x.settled), [true, false]);
    await expectLater(store.settleShare(txn, 999, settled: true), throwsA(isA<StateError>()));
    await expectLater(store.settleShare('txn:99', asha.id, settled: true), throwsA(isA<StateError>()));

    // Asha's amount grows (what she paid is kept: part paid); Ravi (open)
    // changes; Meera is new.
    s = await store.saveSplit(
      txn,
      method: SplitMethod.amounts,
      yourMinor: 10001,
      shares: const [ShareInput('Asha', 40000), ShareInput('Ravi', 20000), ShareInput('Meera', 20000)],
    );
    expect(s.method, SplitMethod.amounts);
    expect(
      [for (final x in s.shares) (x.person.name, x.amountMinor, x.paidMinor, x.settled)],
      [('Asha', 40000, 30000, false), ('Ravi', 20000, 0, false), ('Meera', 20000, 0, false)],
    );
    expect(s.createdAt, fixedClock);
    expect(s.updatedAt, now);
    expect((await store.splits()).length, 1);
  });

  test('shares keep their weights', () async {
    final p = splitByShares(90001, you: 2, others: [1, 3]);
    final s = await store.saveSplit(
      txn,
      method: SplitMethod.shares,
      yourMinor: p.yourMinor,
      yourWeight: 2,
      shares: [ShareInput('Asha', p.othersMinor[0], weight: 1), ShareInput('Ravi', p.othersMinor[1], weight: 3)],
    );
    expect(s.yourWeight, 2);
    expect(s.shares.map((x) => x.weight), [1, 3]);
    expect(s.parts, p);
  });

  test('delete removes the split; the people stay remembered', () async {
    await equalSplit(['Asha']);
    expect(await store.deleteSplit(txn), isTrue);
    expect(await store.split(txn), isNull);
    expect(await store.deleteSplit(txn), isFalse);
    expect((await store.people()).map((p) => p.name), ['Asha']);
  });

  test('survives re-reads; a voided payment keeps its split (orphaned, never dropped)', () async {
    await equalSplit(['Asha', 'Ravi']);
    final before = (await store.split(txn))!;
    // Re-reads by the model and a confirmed format: same transaction id.
    for (final parser in ['ai:g', 'rule:r2', 'rule:r1']) {
      final o = reading(amount: 90001, parser: parser);
      await store.record(message('sms:1', o), o);
      expect((await store.observation('sms:1'))!.txnId, txn);
    }
    expect((await store.split(txn))!.parts, before.parts);

    // The message turns out not to be a payment: the transaction is voided.
    final failed = reading(amount: 90001, kind: ObservationKind.failed);
    await store.record(message('sms:1', failed), failed);
    expect((await store.txn(txn))!.state, TxnState.void_);
    final kept = (await store.split(txn))!;
    expect(kept.parts, before.parts);
    expect(kept.totalMinor, 90001);
    expect((await store.splits()).single.txnId, txn);
    // It can still be settled and deleted, not edited.
    await store.settleShare(txn, kept.shares.first.person.id, settled: true);
    await expectLater(equalSplit(['Asha']), throwsA(isA<StateError>()));
    expect(await store.deleteSplit(txn), isTrue);
  });

  group('schema version 3', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('splits_test');
      path = '${dir.path}/ledger.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a version-2 ledger upgrades in place: data kept, splits work', () async {
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final id = await post(s, 'sms:1', reading(amount: 1000));
      final upcoming = reading(kind: ObservationKind.upcoming, at: t0.add(const Duration(days: 1)));
      await s.record(message('sms:2', upcoming), upcoming);
      await s.settle('sms:2', const NotPayment());
      await s.close();
      final raw = sqlite3.open(path);
      for (final t in ['split_shares', 'splits', 'people', 'manual_entries', 'category_choices', 'payee_profiles', 'payee_raw_keys', 'person_vpas', 'person_vpa_refusals', 'group_members', 'split_groups']) {
        raw.execute('DROP TABLE $t');
      }
      raw.execute('PRAGMA user_version = 2');
      const tables = ['observations', 'accounts', 'txns', 'evidence', 'upcoming', 'user_decisions'];
      final before = {
        for (final t in tables) t: raw.select('SELECT * FROM "$t" ORDER BY 1').map((r) => r.values.toString()).toList(),
      };
      raw.close();
      expect(before['txns'], isNotEmpty);
      expect(before['user_decisions'], isNotEmpty);

      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect(await s.splits(), isEmpty);
      await s.saveSplit(id, method: SplitMethod.equal, yourMinor: 500, shares: const [ShareInput('Asha', 500)]);
      expect((await s.split(id))!.shares.single.person.name, 'Asha');
      await s.close();

      final after = sqlite3.open(path);
      expect(after.select('PRAGMA user_version').single.values.single, ledgerSchemaVersion);
      for (final t in tables) {
        expect(
          after.select('SELECT * FROM "$t" ORDER BY 1').map((r) => r.values.toString()).toList(),
          before[t],
          reason: t,
        );
      }
      after.close();
    });

    test('a 2 → 3 upgrade cut short (people made, version still 2) completes on the next open', () async {
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final id = await post(s, 'sms:1', reading(amount: 1000));
      await s.close();
      final raw = sqlite3.open(path);
      for (final t in ['split_shares', 'splits', 'manual_entries', 'category_choices', 'payee_profiles', 'payee_raw_keys', 'person_vpas', 'person_vpa_refusals', 'group_members', 'split_groups']) {
        raw.execute('DROP TABLE $t');
      }
      raw.execute("INSERT INTO people (name, name_key, created_at) VALUES ('Asha', 'asha', 1)");
      raw.execute('PRAGMA user_version = 2');
      raw.close();

      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect((await s.people()).map((p) => p.name), ['Asha']);
      final split = await s.saveSplit(
        id,
        method: SplitMethod.equal,
        yourMinor: 500,
        shares: const [ShareInput('ASHA', 500)],
      );
      expect(split.shares.single.person.name, 'Asha');
      await s.close();
      final after = sqlite3.open(path);
      expect(after.select('PRAGMA user_version').single.values.single, ledgerSchemaVersion);
      after.close();
    });

    test('two engines opening a version-2 ledger at once both upgrade it', () async {
      final file = path; // this test's file, whatever setUp does after a timeout
      for (var round = 0; round < 5; round++) {
        if (path != file) return;
        final s = LedgerStore.open(NativeDatabase(File(file)), clock: () => fixedClock);
        final id = await post(s, 'sms:1', reading(amount: 1000));
        await s.close();
        final raw = sqlite3.open(file);
        for (final t in ['split_shares', 'splits', 'people', 'manual_entries', 'category_choices', 'payee_profiles', 'payee_raw_keys', 'person_vpas', 'person_vpa_refusals', 'group_members', 'split_groups']) {
          raw.execute('DROP TABLE $t');
        }
        raw.execute('PRAGMA user_version = 2');
        raw.close();
        final stores = await Future.wait([
          for (var i = 0; i < 2; i++)
            LedgerStore.openReady(() => NativeDatabase.createInBackground(File(file), setup: _plainForTests)),
        ]);
        await Future.wait([
          stores[0].saveSplit(id, method: SplitMethod.equal, yourMinor: 500, shares: const [ShareInput('Asha', 500)]),
          stores[1].people(),
        ]);
        expect((await stores[1].split(id))!.yourMinor, 500, reason: 'round $round');
        for (final x in stores) {
          await x.close();
        }
        File(file).deleteSync();
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  test('migrations 2 → 3 and 1 → 3 give exactly the version-3 schema', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    for (final from in [1, 2]) {
      final schema = await verifier.schemaAt(from);
      final db = LedgerDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 3);
      await db.close();
    }
  });
}

/// Test-only plaintext connection (production code always passes a key).
void _plainForTests(Database db) {
  db.execute('PRAGMA busy_timeout = 5000');
  db.execute('PRAGMA journal_mode = WAL');
}
