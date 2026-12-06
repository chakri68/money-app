// All payments, people, settings and messages in this file are synthetic test data.
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart' show Direction;
import 'package:money_reconciliation/money_reconciliation.dart' show NotPayment;
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'groups_test.dart' show undoSchema9;
import 'ledger_store_test.dart' show fixedClock, reading, t0;
import 'splits_test.dart' show post;

const _pass = 'correct horse battery';
final _now = DateTime.utc(2026, 12, 4, 9);

/// Opens the encrypted ledger at [path] with drift.
LedgerStore _open(String path, String key) => LedgerStore.open(
  NativeDatabase(File(path), setup: (db) => prepareLedgerConnection(db, hexKey: key)),
  clock: () => fixedClock,
);

/// A random ledger at [path]: payments, a hand entry, people (one with a
/// phone), splits with part payments and settled shares, a group with
/// members and payments in it.
Future<void> _randomLedger(String path, String key, Random r) async {
  final store = _open(path, key);
  final txns = <String>[];
  final amounts = <int>[];
  final n = 3 + r.nextInt(12);
  for (var i = 1; i <= n; i++) {
    amounts.add(100 + r.nextInt(500000));
    txns.add(
      await post(
        store,
        'sms:${i * 3}',
        reading(
          amount: amounts.last,
          reference: 'R$i',
          counterparty: 'shop${r.nextInt(5)}@upi',
          at: t0.add(Duration(hours: i * 7)),
          direction: r.nextBool() ? Direction.debit : Direction.credit,
        ),
      ),
    );
  }
  await store.addManual(
    ManualInput(amountMinor: 4200, direction: Direction.debit, occurredAt: t0, payee: 'Tea stall', note: 'chai'),
  );
  final names = ['Asha', 'Ravi', 'Meera', 'Kabir'];
  final people = [for (final name in names.take(1 + r.nextInt(names.length))) await store.personNamed(name)];
  await store.setPersonPhone(people.first.id, '+919800000001');
  final splitCount = min(txns.length, 1 + r.nextInt(4));
  for (var i = 0; i < splitCount; i++) {
    final with_ = people.take(1 + r.nextInt(people.length)).toList();
    final each = amounts[i] ~/ (with_.length + 1);
    final split = await store.saveSplit(
      txns[i],
      method: SplitMethod.amounts,
      yourMinor: amounts[i] - each * with_.length,
      shares: [for (final p in with_) ShareInput(p.name, each)],
    );
    final share = split.shares.first;
    if (r.nextBool() && share.amountMinor > 1) await store.payShare(txns[i], share.person.id, share.amountMinor ~/ 2);
    if (r.nextBool()) await store.payShare(txns[i], share.person.id, share.amountMinor);
  }
  final group = await store.createGroup('Goa trip', members: [for (final p in people) p.id]);
  await store.addToGroup(group.id, txns.skip(splitCount).take(2));
  await store.close();
}

/// Every table's hash, and the schema version, of the ledger at [path].
Map<String, String> _hashes(String path, String key) {
  final db = sqlite3.open(path);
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

BackupMeta _write(String ledger, String key, String out, {Map<String, String>? kv, List<BackupMessage>? messages}) =>
    writeBackup(
      ledgerPath: ledger,
      ledgerHexKey: key,
      outPath: out,
      passphrase: _pass,
      kv: kv ?? const {'settings:trackFrom': '{"at":1764547200000}', 'reminded:3': '{"at":1764547200000}'},
      rules: const [BackupRule('r1', '{"id":"r1","pattern":"x"}')],
      messages: messages,
      appVersion: '1.0.0',
      now: _now,
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('backup_test'));
  tearDown(() => dir.deleteSync(recursive: true));
  String at(String name) => '${dir.path}/$name';

  test('no ledger table is named like a backup table', () async {
    final db = LedgerDatabase(NativeDatabase.memory());
    expect({for (final t in db.allTables) t.actualTableName}.intersection(backupTables), isEmpty);
    await db.close();
  });

  group('round trip', () {
    for (var seed = 1; seed <= 6; seed++) {
      test('random ledger $seed: every table, kv and rule comes back equal under a new key', () async {
        final key = 'a1' * 32;
        await _randomLedger(at('ledger.db'), key, Random(seed));
        final kv = {'settings:budgets': '{"v":[]}', 'payback:txn:2': '{"s":"settled"}', 'reminded:1': '{"at":$seed}'};
        final meta = _write(at('ledger.db'), key, at('out.moneybackup'), kv: kv);
        expect(meta.schemaVersion, ledgerSchemaVersion);
        expect(meta.includesMessages, isFalse);
        expect(meta.count('kv'), 3);

        final reader = BackupReader.open(at('out.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
        addTearDown(reader.close);
        reader.verify();
        expect(reader.meta.createdAt, _now.toLocal());
        expect(reader.meta.counts, meta.counts);
        expect(reader.kv(), kv);
        expect(reader.rules(), const [BackupRule('r1', '{"id":"r1","pattern":"x"}')]);
        expect(reader.messages(), isNull);

        final newKey = 'b2' * 32;
        reader.restoreLedger(at('restored.db'), hexKey: newKey);
        expect(_hashes(at('restored.db'), newKey), _hashes(at('ledger.db'), key));
        // The old key does not open the copy.
        final wrong = sqlite3.open(at('restored.db'));
        expect(() => prepareLedgerConnection(wrong, hexKey: key), throwsA(anything));
        wrong.close();

        final before = _open(at('ledger.db'), key);
        final after = _open(at('restored.db'), newKey);
        expect(
          (await after.posted()).map((t) => (t.id, t.amountMinor)),
          (await before.posted()).map((t) => (t.id, t.amountMinor)),
        );
        expect(await after.people(), hasLength((await before.people()).length));
        await before.close();
        await after.close();
      });
    }

    test('a ledger open in another engine (WAL) is copied as one consistent snapshot', () async {
      final key = 'c3' * 32;
      final live = _open(at('ledger.db'), key);
      await post(live, 'sms:1', reading(reference: 'R1'));
      final meta = _write(at('ledger.db'), key, at('out.moneybackup'));
      expect(meta.count('txns'), 1);
      await live.close();
    });

    test('messages are left out by default and round trip when asked for', () async {
      final key = 'c3' * 32;
      await _randomLedger(at('ledger.db'), key, Random(9));
      final plain = _write(at('ledger.db'), key, at('a.moneybackup'));
      expect(plain.includesMessages, isFalse);
      final r1 = BackupReader.open(at('a.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
      expect(r1.messages(), isNull);
      expect(r1.ledgerTables, isNot(contains('messages')));
      r1.close();

      const messages = [
        BackupMessage(
          id: 3,
          source: 'sms-live',
          sender: 'XX-TESTBK',
          body: 'Synthetic body',
          sentAt: 1,
          receivedAt: 2,
          status: 'processed',
          resultJson: '{}',
        ),
        BackupMessage(
          id: 40,
          source: 'sms-history',
          sender: 'XX-TESTBK',
          body: 'Synthetic 2',
          sentAt: 3,
          receivedAt: 4,
          status: 'pending',
        ),
      ];
      final withMessages = _write(at('ledger.db'), key, at('b.moneybackup'), messages: messages);
      expect(withMessages.includesMessages, isTrue);
      final r2 = BackupReader.open(at('b.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
      r2.verify();
      expect(r2.messages(), messages);
      expect(r2.maxSmsEventId(), 40, reason: 'the highest of the ledger (sms:*) and the messages');
      r2.close();
    });

    test('maxSmsEventId is the highest sms:<id> the ledger names', () async {
      final key = 'c3' * 32;
      final store = _open(at('ledger.db'), key);
      await post(store, 'sms:7', reading(reference: 'R1'));
      await post(store, 'sms:12', reading(reference: 'R2', at: t0.add(const Duration(days: 1))));
      await store.close();
      _write(at('ledger.db'), key, at('out.moneybackup'));
      final r = BackupReader.open(at('out.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
      expect(r.maxSmsEventId(), 12);
      r.close();
    });
  });

  group('refusals', () {
    late String file;
    setUp(() async {
      final key = 'd4' * 32;
      await _randomLedger(at('ledger.db'), key, Random(3));
      file = at('out.moneybackup');
      _write(at('ledger.db'), key, file);
    });

    test('a wrong passphrase is WrongPassphrase', () {
      expect(() => BackupReader.open(file, 'wrong horse battery', currentSchema: ledgerSchemaVersion), throwsA(isA<WrongPassphrase>()));
    });

    test('a short passphrase is refused when writing; nothing is left behind', () {
      expect(
        () => writeBackup(
          ledgerPath: at('ledger.db'),
          ledgerHexKey: 'd4' * 32,
          outPath: at('short.moneybackup'),
          passphrase: 'short',
          kv: const {},
          appVersion: '1',
          now: _now,
        ),
        throwsArgumentError,
      );
      expect(File(at('short.moneybackup')).existsSync(), isFalse);
    });

    test('a truncated file is BackupDamaged', () {
      final bytes = File(file).readAsBytesSync();
      File(at('cut.moneybackup')).writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
      expect(() {
        final r = BackupReader.open(at('cut.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
        try {
          r.verify();
        } finally {
          r.close();
        }
      }, throwsA(isA<BackupDamaged>()));
      File(at('tiny.moneybackup')).writeAsBytesSync(bytes.sublist(0, 100));
      expect(() => BackupReader.open(at('tiny.moneybackup'), _pass, currentSchema: ledgerSchemaVersion), throwsA(isA<BackupDamaged>()));
    });

    test('a damaged page is BackupDamaged', () {
      final bytes = File(file).readAsBytesSync();
      // A byte in the last page (past the header page): its HMAC fails.
      bytes[bytes.length - 600] ^= 0xff;
      File(at('bad.moneybackup')).writeAsBytesSync(bytes);
      expect(() {
        final r = BackupReader.open(at('bad.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
        try {
          r.verify();
        } finally {
          r.close();
        }
      }, throwsA(isA<BackupDamaged>()));
    });

    test('a changed table no longer matches its hash', () {
      final db = sqlite3.open(file);
      db.execute("PRAGMA cipher = 'sqlcipher'");
      db.execute('PRAGMA legacy = 4');
      db.execute("PRAGMA key = '$_pass'");
      db.execute('UPDATE txns SET amount_minor = amount_minor + 1');
      db.close();
      final r = BackupReader.open(file, _pass, currentSchema: ledgerSchemaVersion);
      expect(r.verify, throwsA(isA<BackupDamaged>().having((e) => e.reason, 'reason', 'hash txns')));
      r.close();
    });

    test('a later format or schema is BackupTooNew', () {
      final db = sqlite3.open(file);
      db.execute("PRAGMA cipher = 'sqlcipher'");
      db.execute('PRAGMA legacy = 4');
      db.execute("PRAGMA key = '$_pass'");
      db.execute("UPDATE meta SET value = '2' WHERE key = 'format'");
      db.close();
      expect(
        () => BackupReader.open(file, _pass, currentSchema: ledgerSchemaVersion),
        throwsA(isA<BackupTooNew>().having((e) => e.format, 'format', 2)),
      );
      expect(() => BackupReader.open(file, _pass, currentSchema: 8), throwsA(isA<BackupTooNew>()));
    });

    test('an SQLite file that is not a backup is BackupDamaged', () {
      final db = sqlite3.open(at('other.db'));
      db.execute("PRAGMA cipher = 'sqlcipher'");
      db.execute('PRAGMA legacy = 4');
      db.execute("PRAGMA key = '$_pass'");
      db.execute('CREATE TABLE t (a)');
      db.execute("INSERT INTO t VALUES (zeroblob(5000))");
      db.close();
      expect(() => BackupReader.open(at('other.db'), _pass, currentSchema: ledgerSchemaVersion), throwsA(isA<BackupDamaged>()));
    });
  });

  test('a backup of an older schema restores at that version and migrates on open', () async {
    final key = 'e5' * 32;
    final store = _open(at('ledger.db'), key);
    final txn = await post(store, 'sms:1', reading(amount: 3000, reference: 'R1'));
    await store.saveSplit(txn, method: SplitMethod.amounts, yourMinor: 1000, shares: const [ShareInput('Asha', 2000)]);
    await store.close();
    final raw = sqlite3.open(at('ledger.db'));
    prepareLedgerConnection(raw, hexKey: key);
    undoSchema9(raw);
    raw.execute('PRAGMA user_version = 8');
    raw.close();

    final meta = _write(at('ledger.db'), key, at('old.moneybackup'));
    expect(meta.schemaVersion, 8);
    final reader = BackupReader.open(at('old.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
    reader.verify();
    final newKey = 'f6' * 32;
    reader.restoreLedger(at('restored.db'), hexKey: newKey);
    // No receipts in a backup from before them: nothing written, nothing fails.
    expect(reader.restoreBlobs(at('blobs')), (written: 0, kept: 0, damaged: 0));
    expect(Directory(at('blobs')).existsSync(), isFalse);
    reader.close();
    expect(_hashes(at('restored.db'), newKey)['user_version'], '8');

    final restored = _open(at('restored.db'), newKey);
    expect(await restored.posted(), hasLength(1));
    expect((await restored.split(txn))!.shares.single.amountMinor, 2000);
    expect(await restored.groups(), isEmpty, reason: 'schema 9 tables were created by the migration');
    await restored.close();
    expect(_hashes(at('restored.db'), newKey)['user_version'], '$ledgerSchemaVersion');
  });

  test('restoring never overwrites a file: a path already there is refused and kept', () async {
    final key = 'a7' * 32;
    await _randomLedger(at('ledger.db'), key, Random(4));
    _write(at('ledger.db'), key, at('out.moneybackup'));
    File(at('restored.db')).writeAsStringSync('someone else\'s file');
    final reader = BackupReader.open(at('out.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
    expect(() => reader.restoreLedger(at('restored.db'), hexKey: 'b8' * 32), throwsStateError);
    expect(File(at('restored.db')).readAsStringSync(), "someone else's file");
    reader.restoreLedger(at('fresh.db'), hexKey: 'b8' * 32);
    reader.close();
    expect(_hashes(at('fresh.db'), 'b8' * 32), _hashes(at('ledger.db'), key));
  });

  test('a backup from another install moves every sms:<n> by the offset; others stay', () async {
    final key = 'a7' * 32;
    final store = _open(at('ledger.db'), key);
    final t1 = await post(store, 'sms:1', reading(amount: 1000, reference: 'R1'));
    await post(store, 'sms:3', reading(amount: 2000, reference: 'R2', at: t0.add(const Duration(days: 1))));
    await store.settle('sms:3', const NotPayment());
    await store.addManual(
      ManualInput(amountMinor: 500, direction: Direction.debit, occurredAt: t0, payee: 'Tea stall'),
    );
    await store.close();
    _write(at('ledger.db'), key, at('out.moneybackup'));
    final reader = BackupReader.open(at('out.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
    reader.restoreLedger(at('moved.db'), hexKey: 'b8' * 32, smsOffset: 2);
    reader.close();
    final db = sqlite3.open(at('moved.db'));
    prepareLedgerConnection(db, hexKey: 'b8' * 32);
    List<String> ids(String table) => [
      for (final r in db.select('SELECT message_id FROM $table ORDER BY message_id')) r['message_id'] as String,
    ];
    expect(ids('observations').where((i) => i.startsWith('sms:')), ['sms:3', 'sms:5']);
    expect(ids('observations').where((i) => i.startsWith('manual:')), hasLength(1));
    expect(ids('evidence').where((i) => i.startsWith('sms:')).toSet(), {'sms:3', 'sms:5'});
    expect(ids('user_decisions'), ['sms:5']);
    db.close();
    final moved = _open(at('moved.db'), 'b8' * 32);
    expect([for (final e in await moved.evidenceOf(t1)) e.messageId], ['sms:3']);
    await moved.close();
  });

  test('triggers and views in a ledger are carried (none today: a future one is not dropped)', () async {
    final key = 'a7' * 32;
    final store = _open(at('ledger.db'), key);
    await post(store, 'sms:1', reading(amount: 1000, reference: 'R1'));
    await store.close();
    final raw = sqlite3.open(at('ledger.db'));
    prepareLedgerConnection(raw, hexKey: key);
    expect(raw.select("SELECT name FROM sqlite_master WHERE type IN ('trigger', 'view')"), isEmpty);
    raw.execute('CREATE VIEW big AS SELECT id FROM txns WHERE amount_minor > 500');
    raw.execute('CREATE TABLE audit (n INTEGER)');
    raw.execute('CREATE TRIGGER txn_audit AFTER INSERT ON txns BEGIN INSERT INTO audit VALUES (new.n); END');
    raw.close();
    _write(at('ledger.db'), key, at('out.moneybackup'));
    final reader = BackupReader.open(at('out.moneybackup'), _pass, currentSchema: ledgerSchemaVersion);
    reader.restoreLedger(at('restored.db'), hexKey: 'b8' * 32);
    reader.close();
    final db = sqlite3.open(at('restored.db'));
    prepareLedgerConnection(db, hexKey: 'b8' * 32);
    expect(
      {for (final r in db.select("SELECT name FROM sqlite_master WHERE type IN ('trigger', 'view')")) r['name']},
      {'big', 'txn_audit'},
    );
    expect(db.select('SELECT count(*) AS n FROM audit').single['n'], 0, reason: 'no trigger fired on the copy');
    db.close();
  });

  test('install id, settings version and hints are in the meta; a later settings version is BackupTooNew', () async {
    final key = 'a7' * 32;
    await _randomLedger(at('ledger.db'), key, Random(5));
    writeBackup(
      ledgerPath: at('ledger.db'),
      ledgerHexKey: key,
      outPath: at('out.moneybackup'),
      passphrase: _pass,
      kv: const {},
      appVersion: '1',
      now: _now,
      installId: 'install-a',
      settingsVersion: 2,
      hints: const {'lock'},
      sequence: 7,
    );
    final r = BackupReader.open(at('out.moneybackup'), _pass, currentSchema: ledgerSchemaVersion, currentSettingsVersion: 2);
    expect((r.meta.installId, r.meta.settingsVersion), ('install-a', 2));
    expect(r.meta.hints, {'lock'}, reason: 'what the phone said about itself');
    expect(r.meta.sequence, 7, reason: 'the backup counter, for which of two is newer');
    r.close();
    expect(
      () => writeBackup(
        ledgerPath: at('ledger.db'),
        ledgerHexKey: key,
        outPath: at('bad.moneybackup'),
        passphrase: _pass,
        kv: const {},
        appVersion: '1',
        now: _now,
        hints: const {'a,b'},
      ),
      throwsArgumentError,
    );
    expect(
      () => BackupReader.open(at('out.moneybackup'), _pass, currentSchema: ledgerSchemaVersion, currentSettingsVersion: 1),
      throwsA(isA<BackupTooNew>()),
    );
  });

  test("a raw-key-shaped passphrase (x'…') is refused: it would skip the key derivation", () async {
    final key = 'a7' * 32;
    await _randomLedger(at('ledger.db'), key, Random(6));
    final rawKey = "x'${'00' * 32}'";
    expect(passphraseRefused(rawKey), 'raw key shape');
    expect(passphraseRefused("X'abcdef0123'"), 'raw key shape');
    expect(passphraseRefused("x'not hex here'"), isNull);
    expect(
      () => writeBackup(
        ledgerPath: at('ledger.db'),
        ledgerHexKey: key,
        outPath: at('raw.moneybackup'),
        passphrase: rawKey,
        kv: const {},
        appVersion: '1',
        now: _now,
      ),
      throwsArgumentError,
    );
    _write(at('ledger.db'), key, at('out.moneybackup'));
    expect(() => BackupReader.open(at('out.moneybackup'), rawKey, currentSchema: ledgerSchemaVersion), throwsA(isA<WrongPassphrase>()));
  });

  test('fileSha256 is the SHA-256 of the bytes', () {
    File(at('f')).writeAsStringSync('abc');
    expect(fileSha256(at('f')), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });
}
