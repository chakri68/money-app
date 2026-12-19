// All payees, readings and amounts in this file are synthetic test data.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions, QueryExecutor;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_domain/money_domain.dart' show SplitMethod;
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'drift/ledger/generated/schema.dart';
import 'groups_test.dart' show undoSchema9, v8Splits;
import 'drift/ledger/generated/schema_v4.dart' show DatabaseAtV4;
import 'ledger_store_test.dart' show fixedClock, message, reading, t0;
import 'people_test.dart' show v7Shares;

const shop = PayeeKey(Direction.debit, 'corner shop', raw: 'cornershop.123@okbank');

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('payee memory', () {
    late LedgerStore store;
    var now = fixedClock;
    setUp(() {
      now = fixedClock;
      store = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
    });
    tearDown(() => store.close());

    test('forgetting a category clears its payment and payee choices; Undo puts them back', () async {
      const other = PayeeKey(Direction.debit, 'tea stall');
      await store.setPayeeCategory(shop, 'own:abc');
      await store.setPayeeCategory(other, 'food');
      await store.chooseCategory('txn:1', 'own:abc');
      await store.chooseCategory('txn:2', 'bills');
      final gone = await store.forgetCategory('own:abc');
      expect(gone.payments, {'txn:1': 'own:abc'});
      expect(gone.payees.single.key, 'corner shop');
      expect((await store.payeeProfile(shop))?.category, isNull);
      expect((await store.payeeProfile(other))?.category, 'food');
      expect(await store.categoryChoices(), {'txn:2': 'bills'});

      // A payment chosen again since keeps its newer choice.
      await store.chooseCategory('txn:1', 'groceries');
      await store.undoForgetCategory(gone);
      expect((await store.payeeProfile(shop))?.category, 'own:abc');
      expect(await store.categoryChoices(), {'txn:1': 'groceries', 'txn:2': 'bills'});
      expect((await store.forgetCategory('nothing here')).isEmpty, isTrue);
    });

    test('nothing chosen: no profile', () async {
      expect(await store.payeeProfile(shop), isNull);
      expect(await store.payeeProfiles([shop]), isEmpty);
      expect(await store.allPayeeProfiles(), isEmpty);
    });

    test('each typed write sets its field and keeps the others', () async {
      await store.setPayeeCategory(shop, 'groceries');
      now = fixedClock.add(const Duration(hours: 1));
      await store.setPayeeUsualAmount(shop, 25000);
      await store.setPayeeDisplayName(shop, '  Corner Store ');
      await store.markPayeeAsked(shop);
      await store.setPayeeFine(shop, 'farAboveUsual', fine: true);
      await store.setPayeeFine(shop, 'oddHour', fine: true);
      await store.setPayeeFine(shop, 'oddHour', fine: false);
      final p = (await store.payeeProfile(shop))!;
      expect(p.direction, Direction.debit);
      expect(p.key, 'corner shop');
      expect(p.rawKeys, {'cornershop.123@okbank'});
      expect(p.category, 'groceries');
      expect(p.categoryAt, fixedClock);
      expect(p.usualMinor, 25000);
      expect(p.displayName, 'Corner Store');
      expect(p.askedCategoryAt, now);
      expect(p.fine, {'farAboveUsual': now});
      expect(p.createdAt, fixedClock);
      expect(p.updatedAt, now);

      await store.setPayeeCategory(shop, null);
      await store.setPayeeUsualAmount(shop, null);
      await store.setPayeeDisplayName(shop, ' ');
      final cleared = (await store.payeeProfile(shop))!;
      expect((cleared.category, cleared.categoryAt, cleared.usualMinor, cleared.displayName), (null, null, null, null));
      expect(cleared.fine, {'farAboveUsual': now}, reason: 'other fields stay');
    });

    test('a fine flag keeps the amount accepted with it; older time-only flags still read', () async {
      await store.setPayeeFine(shop, 'farAboveUsual', fine: true, amountMinor: 450000);
      await store.setPayeeFine(shop, 'oddHour', fine: true);
      var p = (await store.payeeProfile(shop))!;
      expect(p.fine, {'farAboveUsual': fixedClock, 'oddHour': fixedClock});
      expect(p.fineAmounts, {'farAboveUsual': 450000});
      // Set again without an amount: the old amount goes.
      now = fixedClock.add(const Duration(minutes: 1));
      await store.setPayeeFine(shop, 'farAboveUsual', fine: true);
      p = (await store.payeeProfile(shop))!;
      expect(p.fine['farAboveUsual'], now);
      expect(p.fineAmounts, isEmpty);
      await store.setPayeeFine(shop, 'farAboveUsual', fine: true, amountMinor: 0);
      expect((await store.payeeProfile(shop))!.fineAmounts, {'farAboveUsual': 0});
      // Another write keeps the amounts of the other flags.
      await store.setPayeeFine(shop, 'notSubscription', fine: true);
      await store.setPayeeCategory(shop, 'groceries');
      expect((await store.payeeProfile(shop))!.fineAmounts, {'farAboveUsual': 0});
      await store.setPayeeFine(shop, 'farAboveUsual', fine: false);
      p = (await store.payeeProfile(shop))!;
      expect(p.fineAmounts, isEmpty);
      expect(p.fine.keys, {'oddHour', 'notSubscription'});
      expect(() => store.setPayeeFine(shop, 'farAboveUsual', fine: true, amountMinor: -1), throwsArgumentError);
    });

    test('a renamed payee carries the amounts accepted to the new name', () async {
      await store.setPayeeFine(shop, 'farAboveUsual', fine: true, amountMinor: 450000);
      const renamed = PayeeKey(Direction.debit, 'corner store', raw: 'cornershop.123@okbank');
      await store.setPayeeFine(renamed, 'oddHour', fine: true);
      final p = (await store.payeeProfile(renamed))!;
      expect(p.key, 'corner store');
      expect(p.fineAmounts, {'farAboveUsual': 450000});
      expect(p.fine.keys, {'farAboveUsual', 'oddHour'});
    });

    test('directions are apart: a refund from a shop does not move its spend', () async {
      await store.setPayeeCategory(shop, 'groceries');
      const refund = PayeeKey(Direction.credit, 'corner shop');
      expect(await store.payeeProfile(refund), isNull);
      await store.setPayeeCategory(refund, 'transfers');
      expect((await store.payeeProfile(shop))!.category, 'groceries');
      expect((await store.payeeProfile(refund))!.category, 'transfers');
    });

    test('a renamed payee is found by its raw key; a write copies the profile to the new name', () async {
      await store.setPayeeCategory(shop, 'groceries');
      const renamed = PayeeKey(Direction.debit, 'corner store', raw: 'cornershop.123@okbank');
      expect((await store.payeeProfile(renamed))!.category, 'groceries');
      expect(await store.payeeProfile(const PayeeKey(Direction.debit, 'corner store')), isNull);
      expect(
        await store.payeeProfile(const PayeeKey(Direction.credit, 'corner store', raw: 'cornershop.123@okbank')),
        isNull,
      );

      await store.setPayeeUsualAmount(renamed, 9900);
      final all = {for (final p in await store.allPayeeProfiles()) p.key: p};
      final now = all['corner store']!;
      expect((now.category, now.categoryAt, now.usualMinor), ('groceries', fixedClock, 9900));
      // The old one stays: another payee may still show under that name.
      final old = all['corner shop']!;
      expect((old.category, old.usualMinor), ('groceries', null));
      expect(all, hasLength(2));
    });

    test('the name key wins over a raw match; a raw match picks the newest', () async {
      await store.setPayeeCategory(const PayeeKey(Direction.debit, 'a', raw: 'r'), 'food');
      now = now.add(const Duration(minutes: 1));
      await store.setPayeeCategory(const PayeeKey(Direction.debit, 'b', raw: 'r'), 'bills');
      expect((await store.payeeProfile(const PayeeKey(Direction.debit, 'a', raw: 'r')))!.category, 'food');
      expect((await store.payeeProfile(const PayeeKey(Direction.debit, 'c', raw: 'r')))!.category, 'bills');
    });

    test('a profile keeps every raw key it was seen with: each message form finds it after a rename', () async {
      await store.setPayeeCategory(shop, 'groceries');
      await store.notePayeeRawKeys([
        const PayeeKey(Direction.debit, 'corner shop', raw: 'pyu*cornershop blr'),
        const PayeeKey(Direction.debit, 'corner shop', raw: 'cornershop.123@okbank'), // known: no write
        const PayeeKey(Direction.debit, 'nobody', raw: 'x'), // no profile: nothing
      ]);
      expect((await store.payeeProfile(shop))!.rawKeys, {'cornershop.123@okbank', 'pyu*cornershop blr'});
      expect(await store.allPayeeProfiles(), hasLength(1));
      for (final raw in ['cornershop.123@okbank', 'pyu*cornershop blr']) {
        expect((await store.payeeProfile(PayeeKey(Direction.debit, 'corner store', raw: raw)))!.category, 'groceries');
      }
    });

    test('a profile moved from schema 4 (no raw key) gains its raw keys once, then is found after a rename', () async {
      await store.setPayeeCategory(const PayeeKey(Direction.debit, 'acme'), 'shopping');
      expect((await store.payeeProfile(const PayeeKey(Direction.debit, 'acme')))!.rawKeys, isEmpty);
      const seen = PayeeKey(Direction.debit, 'acme', raw: 'acme.4471@okbank');
      final before = (await store.payeeProfile(seen))!.updatedAt;
      now = now.add(const Duration(hours: 1));
      await store.notePayeeRawKeys([seen]);
      await store.notePayeeRawKeys([seen]);
      final p = (await store.payeeProfile(seen))!;
      expect(p.rawKeys, {'acme.4471@okbank'});
      expect(p.updatedAt, before, reason: 'no choice changed');
      expect(
        (await store.payeeProfile(const PayeeKey(Direction.debit, 'acme foods', raw: 'acme.4471@okbank')))!.category,
        'shopping',
      );
    });

    test("a payee choice made on a payment clears that payment's own choice; undo puts both back", () async {
      await store.chooseCategory('txn:txn:7', 'bills');
      await store.chooseCategory('manual:2', 'food');
      await store.chooseCategory('txn:txn:8', 'travel');
      await store.setPayeeCategory(shop, 'shopping');
      final change = await store.setPayeeCategory(shop, 'groceries', payments: ['txn:txn:7', 'manual:2', 'txn:txn:9']);
      expect(await store.categoryChoices(), {'txn:txn:8': 'travel'});
      expect((await store.payeeProfile(shop))!.category, 'groceries');
      expect(change.before, 'shopping');
      expect(change.payments, {'txn:txn:7': 'bills', 'manual:2': 'food'});
      await store.undoPayeeCategory(change);
      expect(await store.categoryChoices(), {'txn:txn:7': 'bills', 'manual:2': 'food', 'txn:txn:8': 'travel'});
      expect((await store.payeeProfile(shop))!.category, 'shopping');
    });

    test('an entry edited to have a payee and a category: the payee choice replaces its own', () async {
      final saved = await store.addManual(
        ManualInput(amountMinor: 100, direction: Direction.debit, occurredAt: t0, category: 'bills'),
      );
      expect(await store.categoryChoices(), {saved.entry.messageId: 'bills'});
      await store.editManual(
        saved.entry.id,
        ManualInput(
          amountMinor: 100,
          direction: Direction.debit,
          occurredAt: t0,
          payee: 'Corner Store',
          category: 'groceries',
          categoryPayee: const PayeeKey(Direction.debit, 'corner store', raw: 'corner store'),
        ),
      );
      expect(await store.categoryChoices(), isEmpty);
      expect((await store.payeeProfile(const PayeeKey(Direction.debit, 'corner store')))!.category, 'groceries');
    });

    test('a usual amount must be above zero', () async {
      expect(() => store.setPayeeUsualAmount(shop, 0), throwsArgumentError);
      expect(await store.payeeProfile(shop), isNull);
    });
  });

  group('schema version 5 (payee memory) on a file', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('payee_test');
      path = '${dir.path}/ledger.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// A ledger with data and Task 9's category choices, at schema 4: its
    /// tables, indexes and version are exactly those of a v4 file (checked
    /// against one created from the v4 schema).
    Future<void> v4File() async {
      final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final o = reading(amount: 1000);
      await s.record(message('sms:1', o), o);
      final id = (await s.observation('sms:1'))!.txnId!;
      await s.saveSplit(id, method: SplitMethod.equal, yourMinor: 500, shares: const [ShareInput('Asha', 500)]);
      await s.addManual(
        ManualInput(amountMinor: 700, direction: Direction.debit, occurredAt: t0, payee: 'Chai stall', note: 'n'),
      );
      await s.close();
      final raw = sqlite3.open(path);
      raw.execute('DROP TABLE payee_profiles');
      raw.execute('DROP TABLE payee_raw_keys');
      // Schema 9's groups, 8's part payments, then 6's people additions.
      undoSchema9(raw);
      raw.execute('ALTER TABLE split_shares DROP COLUMN paid_minor');
      raw.execute('DROP TABLE person_vpas');
      raw.execute('DROP TABLE person_vpa_refusals');
      raw.execute('DROP INDEX people_phone');
      raw.execute('ALTER TABLE people DROP COLUMN phone');
      raw.execute('PRAGMA user_version = 4');
      final rows = {
        'payee:debit:corner shop': ('groceries', 1),
        'payee:credit:corner shop': ('transfers', 2),
        'payee:swiggy': ('food', 3), // the first build's, both directions
        'payee:debit:swiggy': ('groceries', 4), // its own choice wins for debits
        'txn:$id': ('bills', 5),
        'manual:1': ('food', 6),
      };
      for (final MapEntry(:key, value: (c, at)) in rows.entries) {
        raw.execute('INSERT INTO category_choices (key, category, updated_at) VALUES (?, ?, ?)', [key, c, at]);
      }
      raw.close();
    }

    /// Tables (columns: name, type, not null, primary key) and indexes
    /// (columns), compared by structure: drift words the DDL text of its
    /// schema snapshots differently from a live create.
    Set<String> schemaOf(String file) {
      final db = sqlite3.open(file);
      try {
        final out = <String>{};
        for (final r in db.select("SELECT type, name, tbl_name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'")) {
          final name = r['name'] as String;
          if (r['type'] == 'table') {
            final cols = db
                .select('PRAGMA table_info("$name")')
                .map((c) => '${c['name']} ${c['type']} ${c['notnull']} ${c['pk']}');
            out.add('table $name ${cols.join(', ')}');
          } else {
            final cols = db.select('PRAGMA index_info("$name")').map((c) => c['name']);
            out.add('${r['type']} $name on ${r['tbl_name']} (${cols.join(', ')})');
          }
        }
        return out;
      } finally {
        db.close();
      }
    }

    test('the test file is a real v4 file', () async {
      await v4File();
      final reference = '${dir.path}/v4.db';
      final v4 = DatabaseAtV4(NativeDatabase(File(reference)));
      await v4.customSelect('SELECT 1').get();
      await v4.close();
      expect(schemaOf(path), schemaOf(reference));
      final raw = sqlite3.open(reference);
      expect(raw.select('PRAGMA user_version').single.values.single, 4);
      raw.close();
    });

    const tables = [
      'observations',
      'accounts',
      'txns',
      'evidence',
      'upcoming',
      'user_decisions',
      'people',
      'splits',
      'split_shares',
      'manual_entries',
      'category_choices',
    ];

    Map<String, List<String>> dump(String file) {
      final db = sqlite3.open(file);
      try {
        return {
          for (final t in tables)
            // Schema 6 adds people.phone (null until given), 8
            // split_shares.paid_minor.
            t: db
                .select(switch (t) {
                  'people' => 'SELECT id, name, name_key, created_at FROM people ORDER BY 1',
                  'split_shares' => '$v7Shares ORDER BY 1',
                  'splits' => '$v8Splits ORDER BY 1',
                  _ => 'SELECT * FROM "$t" ORDER BY 1',
                })
                .map((r) => r.values.toString())
                .toList(),
        };
      } finally {
        db.close();
      }
    }

    Future<void> expectMoved(LedgerStore s, {bool written = false}) async {
      final all = {for (final p in await s.allPayeeProfiles()) (p.direction, p.key): p};
      String? cat(Direction d, String k) => all[(d, k)]?.category;
      expect(all, hasLength(4));
      expect(cat(Direction.debit, 'corner shop'), 'groceries');
      expect(cat(Direction.credit, 'corner shop'), 'transfers');
      expect(cat(Direction.debit, 'swiggy'), 'groceries');
      expect(cat(Direction.credit, 'swiggy'), 'food');
      final p = all[(Direction.debit, 'corner shop')]!;
      expect((p.categoryAt, p.createdAt), (_ms(1), _ms(1)));
      if (!written) expect(p.updatedAt, _ms(1));
      // Per-payment choices stay where they were; payee rows are no longer read.
      final txnId = (await s.observation('sms:1'))!.txnId!;
      expect(await s.categoryChoices(), {'txn:$txnId': 'bills', 'manual:1': 'food'});
    }

    test('a v4 ledger upgrades in place: data kept, payee choices moved, old rows kept', () async {
      await v4File();
      final before = dump(path);
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectMoved(s);
      await s.close();
      final raw = sqlite3.open(path);
      expect(raw.select('PRAGMA user_version').single.values.single, ledgerSchemaVersion);
      raw.close();
      expect(dump(path), before, reason: 'no row of the v4 tables changed, category_choices included');
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await s.setPayeeCategory(const PayeeKey(Direction.debit, 'swiggy'), 'shopping');
      expect((await s.payeeProfile(const PayeeKey(Direction.debit, 'swiggy')))!.category, 'shopping');
      expect((await s.payeeProfile(const PayeeKey(Direction.credit, 'swiggy')))!.category, 'food');
      await s.close();
    });

    test(
      'a 4 → 5 upgrade cut short (table made, rows partly copied, version 4) completes; nothing overwritten',
      () async {
        await v4File();
        final raw = sqlite3.open(path);
        raw.execute(
          'CREATE TABLE payee_profiles (direction TEXT NOT NULL, payee_key TEXT NOT NULL, '
          'category TEXT NULL, category_at INTEGER NULL, usual_minor INTEGER NULL, display_name TEXT NULL, '
          'asked_category_at INTEGER NULL, fine TEXT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
          'PRIMARY KEY (direction, payee_key))',
        );
        raw.execute(
          "INSERT INTO payee_profiles (direction, payee_key, category, category_at, created_at, updated_at) "
          "VALUES ('debit', 'corner shop', 'groceries', 1, 1, 1)",
        );
        raw.close();
        final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
        await expectMoved(s);
        await s.close();
      },
    );

    test('the copy is idempotent: running it again changes nothing', () async {
      await v4File();
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await s.setPayeeCategory(const PayeeKey(Direction.debit, 'corner shop'), null); // forgotten after the upgrade
      await s.close();
      final raw = sqlite3.open(path);
      raw.execute('PRAGMA user_version = 4');
      raw.close();
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect((await s.payeeProfile(const PayeeKey(Direction.debit, 'corner shop')))!.category, isNull);
      await s.close();
    });

    test('two engines opening a v4 ledger at once both upgrade it', () async {
      final file = path; // a body outliving its timeout never touches the next test's file
      final folder = dir;
      for (var round = 0; round < 5; round++) {
        if (path != file) return;
        await v4File();
        QueryExecutor connect() => NativeDatabase.createInBackground(File(file), setup: _plainForTests);
        final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
        await Future.wait([
          stores[0].setPayeeUsualAmount(const PayeeKey(Direction.debit, 'corner shop'), 100),
          stores[1].allPayeeProfiles(),
        ]);
        await expectMoved(stores[1], written: true);
        expect((await stores[1].payeeProfile(const PayeeKey(Direction.debit, 'corner shop')))!.usualMinor, 100);
        for (final x in stores) {
          await x.close();
        }
        File(file).deleteSync();
        for (final f in folder.listSync()) {
          f.deleteSync();
        }
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  test('migrations 4 → 5 (and from 1, 2, 3) give exactly the version-5 schema', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    for (final from in [1, 2, 3, 4]) {
      final schema = await verifier.schemaAt(from);
      final db = LedgerDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 5);
      await db.close();
    }
  });
}

DateTime _ms(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

/// Test-only plaintext connection (production code always passes a key).
void _plainForTests(Database db) {
  db.execute('PRAGMA busy_timeout = 5000');
  db.execute('PRAGMA journal_mode = WAL');
}
