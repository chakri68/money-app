// Schema 11 (statement import, F4d) on a file: migration rigour as T19's
// v10, and backups with the new tables. Synthetic data only.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions, QueryExecutor;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show AccountType;
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'drift/ledger/generated/schema.dart';
import 'drift/ledger/generated/schema_v10.dart' show DatabaseAtV10;
import 'groups_test.dart' show undoSchema11, undoSchema9;
import 'ledger_store_test.dart' show fixedClock, reading;
import 'splits_test.dart' show post;
import 'statement_store_test.dart' show importAll, rowOf, saveFormat;

const _key = 'c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0c0';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late String path;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('statement_schema_test');
    path = '${dir.path}/ledger.db';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void setupFor(Database db, String? key) {
    if (key != null) prepareLedgerConnection(db, hexKey: key);
  }

  LedgerStore open({String? at, String? key}) =>
      LedgerStore.open(NativeDatabase(File(at ?? path), setup: (db) => setupFor(db, key)), clock: () => fixedClock);

  Database openRaw({String? at, String? key}) {
    final db = sqlite3.open(at ?? path);
    setupFor(db, key);
    return db;
  }

  /// A ledger at schema 10 (a payment with a split): exactly a v10 file.
  Future<String> v10File({String? at, String? key}) async {
    final s = open(at: at, key: key);
    final txn = await post(s, 'sms:1', reading(amount: 1000));
    await s.saveSplit(txn, method: SplitMethod.equal, yourMinor: 500, shares: const [ShareInput('Asha', 500)]);
    await s.close();
    final raw = openRaw(at: at, key: key);
    undoSchema11(raw);
    raw.execute('PRAGMA user_version = 10');
    raw.close();
    return txn;
  }

  Set<String> schemaOf(String file, {String? key}) {
    final db = sqlite3.open(file);
    setupFor(db, key);
    try {
      return {
        for (final r in db.select("SELECT type, name, tbl_name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'"))
          if (r['type'] == 'table')
            'table ${r['name']} ${db.select('PRAGMA table_info("${r['name']}")').map((c) => '${c['name']} ${c['type']} ${c['notnull']} ${c['pk']} ${c['dflt_value']}').join(', ')}'
          else
            '${r['type']} ${r['name']} on ${r['tbl_name']}',
      };
    } finally {
      db.close();
    }
  }

  Future<Set<String>> freshSchema({String? key}) async {
    final f = '${dir.path}/fresh-${key == null ? 'plain' : 'enc'}.db';
    final s = LedgerStore.open(NativeDatabase(File(f), setup: (db) => setupFor(db, key)), clock: () => fixedClock);
    await s.statementImports();
    await s.close();
    return schemaOf(f, key: key);
  }

  List<String> dump({String? at, String? key}) {
    final db = openRaw(at: at, key: key);
    try {
      return [
        for (final t in ['txns', 'evidence', 'observations', 'accounts', 'people', 'splits', 'split_shares'])
          for (final r in db.select('SELECT * FROM $t ORDER BY 1')) '$t ${r.values}',
      ];
    } finally {
      db.close();
    }
  }

  int version({String? at, String? key}) {
    final db = openRaw(at: at, key: key);
    try {
      return db.select('PRAGMA user_version').single.values.single as int;
    } finally {
      db.close();
    }
  }

  /// The statement tables work on [s].
  Future<void> expectWorks(LedgerStore s) async {
    final f = await saveFormat(s);
    await importAll(s, f, [rowOf(f, 'w1', day: 5, amount: 4321)]);
    expect((await s.statementRow('stmt:w1'))!.amountMinor, 4321);
    expect((await s.statementImports()).single.state, StatementImportState.done);
  }

  group('schema version 11 (statements) on a file', () {
    test('the test file is a real v10 file', () async {
      await v10File();
      final reference = '${dir.path}/v10.db';
      final v10 = DatabaseAtV10(NativeDatabase(File(reference)));
      await v10.customSelect('SELECT 1').get();
      await v10.close();
      expect(schemaOf(path), schemaOf(reference));
      expect(version(), 10);
    });

    test('a v10 ledger upgrades in place: every row kept, the schema a fresh one\'s', () async {
      final txn = await v10File();
      final before = dump();
      final s = open();
      await expectWorks(s);
      expect((await s.split(txn))!.shares.single.amountMinor, 500);
      await s.close();
      expect(version(), ledgerSchemaVersion);
      // Rows of the v10 tables from before the upgrade are all still there, unchanged.
      expect(dump().toSet().containsAll(before), isTrue);
      expect(schemaOf(path), await freshSchema());
    });

    test('an encrypted 10 → 11 upgrade cut short (statement_formats made, version 10) completes', () async {
      await v10File(key: _key);
      final raw = openRaw(key: _key);
      raw.execute(
        'CREATE TABLE statement_formats (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, signature TEXT NOT NULL, '
        'name TEXT NOT NULL, institution_id TEXT NOT NULL, account_mask TEXT NOT NULL, account_type TEXT NOT NULL, '
        "mapping TEXT NOT NULL, date_column TEXT NOT NULL DEFAULT 'transaction', created_at INTEGER NOT NULL, "
        'updated_at INTEGER NOT NULL)',
      );
      raw.close();
      final s = open(key: _key);
      await expectWorks(s);
      await s.close();
      expect(version(key: _key), ledgerSchemaVersion);
      final check = openRaw(key: _key);
      expect(check.select('PRAGMA integrity_check').single.values.single, 'ok');
      check.close();
      expect(schemaOf(path, key: _key), await freshSchema(key: _key));
      final plain = sqlite3.open(path);
      expect(() => plain.select('SELECT count(*) FROM statement_rows'), throwsA(anything), reason: 'still encrypted');
      plain.close();
    });

    test('a 10 → 11 upgrade run again (version set back to 10) changes nothing, statement rows kept', () async {
      await v10File();
      var s = open();
      await expectWorks(s);
      await s.close();
      List<String> all() {
        final db = openRaw();
        try {
          return [
            for (final t in [
              'statement_formats',
              'statement_imports',
              'statement_rows',
              'statement_row_imports',
              'account_links',
            ])
              for (final r in db.select('SELECT * FROM $t ORDER BY 1')) '$t ${r.values}',
          ];
        } finally {
          db.close();
        }
      }

      final before = all();
      final raw = openRaw();
      raw.execute('PRAGMA user_version = 10');
      raw.close();
      s = open();
      expect(await s.statementImports(), hasLength(1));
      await s.close();
      expect(all(), before);
      expect(version(), ledgerSchemaVersion);
    });

    for (final encrypted in [false, true]) {
      test('two engines opening a${encrypted ? 'n encrypted' : ''} v10 ledger at once both upgrade it', () async {
        final file = path; // this test's file, whatever setUp does after a timeout
        final folder = File(file).parent;
        void setup(Database db) {
          if (encrypted) {
            prepareLedgerConnection(db, hexKey: _key);
          } else {
            db.execute('PRAGMA busy_timeout = 5000');
            db.execute('PRAGMA journal_mode = WAL');
          }
        }

        for (var round = 0; round < 5; round++) {
          if (path != file) return;
          await v10File(at: file, key: encrypted ? _key : null);
          final before = dump(at: file, key: encrypted ? _key : null);
          QueryExecutor connect() => NativeDatabase.createInBackground(File(file), setup: setup);
          final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
          final formats = await Future.wait([saveFormat(stores[0]), saveFormat(stores[1])]);
          expect(formats[0].id, formats[1].id, reason: 'one format per shape and account: round $round');
          for (final x in stores) {
            await x.close();
          }
          expect(version(at: file, key: encrypted ? _key : null), ledgerSchemaVersion);
          expect(dump(at: file, key: encrypted ? _key : null), before, reason: 'round $round');
          for (final f in folder.listSync()) {
            f.deleteSync(recursive: true);
          }
        }
      }, timeout: const Timeout(Duration(minutes: 3)));
    }

    test('a v5 ledger upgrades to 11 in one go, every row kept', () async {
      final txn = await v10File();
      final raw = openRaw();
      undoSchema9(raw);
      raw.execute('ALTER TABLE split_shares DROP COLUMN paid_minor');
      raw.execute('DROP TABLE person_vpa_refusals');
      raw.execute('DROP TABLE person_vpas');
      raw.execute('DROP INDEX people_phone');
      raw.execute('ALTER TABLE people DROP COLUMN phone');
      raw.execute('PRAGMA user_version = 5');
      final before = [for (final r in raw.select('SELECT * FROM txns ORDER BY 1')) '${r.values}'];
      raw.close();
      final s = open();
      await expectWorks(s);
      expect((await s.split(txn))!.shares.single.person.name, 'Asha');
      await s.close();
      expect(version(), ledgerSchemaVersion);
      final after = openRaw();
      expect([for (final r in after.select("SELECT * FROM txns WHERE id = '$txn'"))'${r.values}'], before);
      after.close();
      expect(schemaOf(path), await freshSchema());
    });
  });

  test('migrations from every version (1 to 10) give exactly the version-11 schema', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    for (final from in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) {
      final schema = await verifier.schemaAt(from);
      final db = LedgerDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 11);
      await db.close();
    }
  });

  group('backup', () {
    const pass = 'correct horse battery';
    final now = DateTime.utc(2026, 12, 7, 9);

    Map<String, String> hashes(String file, String key) {
      final db = sqlite3.open(file);
      prepareLedgerConnection(db, hexKey: key);
      try {
        return {
          for (final r in db.select("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"))
            r['name'] as String: tableHash(db, r['name'] as String),
          'user_version': '${db.select('PRAGMA user_version').single.values.single}',
        };
      } finally {
        db.close();
      }
    }

    BackupMeta write(String out) => writeBackup(
      ledgerPath: path,
      ledgerHexKey: _key,
      outPath: out,
      passphrase: pass,
      kv: const {},
      rules: const [],
      appVersion: '1.0.0',
      now: now,
    );

    test('statement formats, imports, rows and links round trip', () async {
      final s = open(key: _key);
      final f = await saveFormat(s);
      await importAll(s, f, [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 700)]);
      await s.addAccountLink((alias: 'acct:acme:1111', account: f.accountId));
      await s.close();
      final meta = write('${dir.path}/out.moneybackup');
      expect(meta.schemaVersion, ledgerSchemaVersion);
      for (final t in ['statement_formats', 'statement_imports', 'statement_rows', 'statement_row_imports', 'account_links', 'own_moves']) {
        expect(meta.hashes.containsKey(t), isTrue, reason: t);
      }
      final reader = BackupReader.open('${dir.path}/out.moneybackup', pass, currentSchema: ledgerSchemaVersion);
      reader.verify();
      reader.restoreLedger('${dir.path}/restored.db', hexKey: 'd1' * 32);
      reader.close();
      expect(hashes('${dir.path}/restored.db', 'd1' * 32), hashes(path, _key));
      final back = LedgerStore.open(
        NativeDatabase(File('${dir.path}/restored.db'), setup: (db) => prepareLedgerConnection(db, hexKey: 'd1' * 32)),
        clock: () => fixedClock,
      );
      expect((await back.statementRow('stmt:b'))!.amountMinor, 700);
      expect((await back.statementFormat(f.id))!.accountType, AccountType.bank);
      expect(await back.accountLinks(), hasLength(1));
      expect(await back.posted(), hasLength(2));
      await back.close();
    });

    test('a v10 backup restores at 10 and migrates to 11 on open', () async {
      await v10File(key: _key);
      final meta = write('${dir.path}/old.moneybackup');
      expect(meta.schemaVersion, 10);
      final reader = BackupReader.open('${dir.path}/old.moneybackup', pass, currentSchema: ledgerSchemaVersion);
      reader.verify();
      reader.restoreLedger('${dir.path}/restored.db', hexKey: 'e2' * 32);
      reader.close();
      final back = LedgerStore.open(
        NativeDatabase(File('${dir.path}/restored.db'), setup: (db) => prepareLedgerConnection(db, hexKey: 'e2' * 32)),
        clock: () => fixedClock,
      );
      expect(await back.posted(), hasLength(1));
      expect(await back.statementImports(), isEmpty);
      await expectWorks(back);
      await back.close();
      expect(hashes('${dir.path}/restored.db', 'e2' * 32)['user_version'], '$ledgerSchemaVersion');
    });
  });
}
