// All amounts, names and readings in this file are synthetic test data.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions, QueryExecutor;
import 'package:drift/native.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart' show Direction;
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'drift/ledger/generated/schema_v8.dart' show DatabaseAtV8;
import 'ledger_store_test.dart' show fixedClock, reading, t0;
import 'splits_test.dart' show post;

/// The columns of `splits` up to schema 8 (schema 9 adds the group's).
const v8Splits =
    'SELECT id, txn_id, total_minor, direction, method, your_minor, your_weight, created_at, updated_at FROM splits';

/// Takes a current ledger file back to schema 11 (before payment notes,
/// F5). Notes on payments are dropped (a v11 file has none).
void undoSchema12(Database raw) {
  raw.execute('DROP TABLE IF EXISTS payment_notes');
}

/// Takes a current ledger file back to schema 10 (before statements, F4d).
void undoSchema11(Database raw) {
  undoSchema12(raw);
  raw.execute('DROP INDEX IF EXISTS observations_review');
  raw.execute('DROP INDEX IF EXISTS observations_txn');
  raw.execute('DROP TABLE IF EXISTS own_moves');
  raw.execute('DROP TABLE IF EXISTS account_links');
  raw.execute('DROP INDEX IF EXISTS statement_row_imports_import');
  raw.execute('DROP TABLE IF EXISTS statement_row_imports');
  raw.execute('DROP INDEX IF EXISTS statement_rows_account_day');
  raw.execute('DROP TABLE IF EXISTS statement_rows');
  raw.execute('DROP TABLE IF EXISTS statement_imports');
  raw.execute('DROP INDEX IF EXISTS statement_formats_shape');
  raw.execute('DROP TABLE IF EXISTS statement_formats');
}

/// Takes a current ledger file back to schema 9 (before blobs and
/// attachments, T19).
void undoSchema10(Database raw) {
  undoSchema11(raw);
  raw.execute('DROP INDEX IF EXISTS attachments_blob');
  raw.execute('DROP TABLE IF EXISTS attachments');
  raw.execute('DROP TABLE IF EXISTS blob_files');
}

/// Takes a current ledger file back to schema 8 (before groups): the test
/// files of older versions are made from a current one.
void undoSchema9(Database raw) {
  undoSchema10(raw);
  raw.execute('DROP INDEX IF EXISTS splits_group');
  for (final c in ['group_id', 'paid_by', 'kind', 'title', 'occurred_at']) {
    raw.execute('ALTER TABLE splits DROP COLUMN $c');
  }
  raw.execute('DROP TABLE group_members');
  raw.execute('DROP TABLE split_groups');
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('groups', () {
    late LedgerStore store;
    late int asha;
    late int ravi;
    var now = fixedClock;
    setUp(() async {
      now = fixedClock;
      store = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
      asha = (await store.personNamed('Asha')).id;
      ravi = (await store.personNamed('Ravi')).id;
    });
    tearDown(() => store.close());

    Future<String> pay(String id, int amount, {int hours = 0, Direction direction = Direction.debit}) => post(
      store,
      id,
      reading(
        amount: amount,
        reference: id,
        direction: direction,
        at: t0.add(Duration(hours: hours)),
      ),
    );

    test('made with members and dates; renamed, members added and removed, archived', () async {
      var g = await store.createGroup(
        '  Goa   trip ',
        startsOn: DateTime(2026, 12, 10, 15),
        endsOn: DateTime(2026, 12, 14),
        members: [asha],
      );
      expect(
        (g.name, g.startsOn, g.endsOn, g.archived),
        ('Goa trip', DateTime(2026, 12, 10), DateTime(2026, 12, 14), false),
      );
      expect([for (final m in g.members) m.name], ['Asha']);
      g = await store.addGroupMember(g.id, ravi);
      g = await store.addGroupMember(g.id, ravi);
      expect([for (final m in g.members) m.name], ['Asha', 'Ravi'], reason: 'once each');
      g = await store.updateGroup(g.id, name: 'Goa', startsOn: null, endsOn: null);
      expect((g.name, g.startsOn, g.endsOn), ('Goa', null, null));
      g = await store.removeGroupMember(g.id, asha);
      expect([for (final m in g.members) m.name], ['Ravi']);
      g = await store.setGroupArchived(g.id, archived: true);
      expect(g.archivedAt, fixedClock);
      expect((await store.groups()).single.archived, isTrue);
      g = await store.setGroupArchived(g.id, archived: false);
      expect(g.archived, isFalse);
      expect(() => store.createGroup(' '), throwsArgumentError);
      expect(() => store.createGroup('x' * 61), throwsArgumentError);
      expect(
        () => store.createGroup('Trip', startsOn: DateTime(2026, 12, 10), endsOn: DateTime(2026, 12, 9)),
        throwsArgumentError,
      );
      await expectLater(store.createGroup('Trip', members: [999]), throwsStateError);
      await expectLater(store.addGroupMember(999, asha), throwsStateError);
    });

    test('payments added by the owner: split equally (remainder yours), or keep their split', () async {
      final g = await store.createGroup('Goa', members: [asha, ravi]);
      final dinner = await pay('sms:1', 100000);
      final cab = await pay('sms:2', 1000, hours: 1);
      final lunch = await pay('sms:3', 90000, hours: 2);
      await store.saveSplit(
        lunch,
        method: SplitMethod.amounts,
        yourMinor: 60000,
        shares: const [ShareInput('Kabir', 30000)],
      );
      expect(await store.addToGroup(g.id, [dinner, cab, lunch, dinner]), 3);
      final d = (await store.split(dinner))!;
      expect((d.groupId, d.method, d.yourMinor), (g.id, SplitMethod.equal, 33334));
      expect([for (final x in d.shares) (x.person.name, x.amountMinor)], [('Asha', 33333), ('Ravi', 33333)]);
      final l = (await store.split(lunch))!;
      expect((l.groupId, l.yourMinor, l.shares.single.person.name), (g.id, 60000, 'Kabir'), reason: 'its split kept');
      expect(await store.addToGroup(g.id, [dinner]), 0, reason: 'already in it');
      expect(await store.splits(), hasLength(3));

      final other = await store.createGroup('Flat', members: [asha]);
      await expectLater(
        store.addToGroup(other.id, [dinner]),
        throwsA(isA<GroupConflict>().having((e) => e.kind, 'kind', GroupConflictKind.inAnotherGroup)),
      );
      await store.moveSplitToGroup(dinner, null);
      expect((await store.split(dinner))!.groupId, isNull, reason: 'out of the group, still split');
      await store.moveSplitToGroup(dinner, other.id);
      expect((await store.split(dinner))!.groupId, other.id);

      final empty = await store.createGroup('Empty');
      await expectLater(
        store.addToGroup(empty.id, [await pay('sms:4', 500, hours: 3)]),
        throwsA(isA<GroupConflict>().having((e) => e.kind, 'kind', GroupConflictKind.noMembers)),
      );
      await store.setGroupArchived(g.id, archived: true);
      await expectLater(
        store.addToGroup(g.id, [await pay('sms:5', 500, hours: 4)]),
        throwsA(isA<GroupConflict>().having((e) => e.kind, 'kind', GroupConflictKind.archived)),
      );
      // Editing a split already in an archived group keeps it there.
      final edited = await store.saveSplit(
        cab,
        method: SplitMethod.amounts,
        yourMinor: 500,
        shares: [ShareInput('Asha', 500, personId: asha)],
        groupId: g.id,
      );
      expect(edited.groupId, g.id);
    });

    test('a split saved with a group; a payment not posted is refused', () async {
      final g = await store.createGroup('Goa', members: [asha]);
      final t = await pay('sms:1', 1000);
      final s = await store.saveSplit(
        t,
        method: SplitMethod.equal,
        yourMinor: 500,
        shares: [ShareInput('Asha', 500, personId: asha)],
        groupId: g.id,
      );
      expect(s.groupId, g.id);
      await expectLater(store.addToGroup(g.id, ['txn:99']), throwsStateError);
      await expectLater(
        store.saveSplit(t, method: SplitMethod.equal, yourMinor: 1000, shares: const [], groupId: 999),
        throwsStateError,
      );
    });

    test('an expense a member paid: outside the ledger, never a split of a payment', () async {
      final g = await store.createGroup('Goa', members: [asha, ravi]);
      final e = await store.saveExpense(
        g.id,
        ExpenseInput(
          title: ' Hotel ',
          at: t0,
          totalMinor: 600000,
          paidBy: asha,
          yourMinor: 200000,
          shares: [
            ShareInput('', 200000, personId: asha),
            ShareInput('', 200000, personId: ravi),
          ],
        ),
      );
      expect(e.txnId, startsWith(groupEntryPrefix));
      expect(
        (e.kind, e.title, e.paidBy?.name, e.groupId, e.totalMinor),
        (EntryKind.expense, 'Hotel', 'Asha', g.id, 600000),
      );
      expect(e.occurredAt, t0);
      expect(await store.splits(), isEmpty, reason: 'not a split of a ledger payment');
      expect(await store.posted(), isEmpty, reason: 'nothing in the ledger');
      expect([for (final x in await store.groupEntries()) x.txnId], [e.txnId]);

      // Part paid back, then edited: what was paid is kept, capped.
      await store.payShare(e.txnId, ravi, 150000);
      final edited = await store.saveExpense(
        g.id,
        ExpenseInput(
          title: 'Hotel (2 nights)',
          at: t0,
          totalMinor: 400000,
          paidBy: asha,
          yourMinor: 200000,
          shares: [
            ShareInput('', 100000, personId: asha),
            ShareInput('', 100000, personId: ravi),
          ],
        ),
        entryId: e.txnId,
      );
      expect(edited.txnId, e.txnId);
      expect(
        [for (final x in edited.shares) (x.person.name, x.amountMinor, x.paidMinor, x.settled)],
        [('Asha', 100000, 0, false), ('Ravi', 100000, 100000, true)],
      );
      await expectLater(
        store.saveExpense(
          g.id,
          ExpenseInput(
            title: 'Bad',
            at: t0,
            totalMinor: 1000,
            paidBy: asha,
            yourMinor: 0,
            shares: [ShareInput('', 999, personId: ravi)],
          ),
        ),
        throwsA(isA<InvalidSplit>()),
      );
      await expectLater(
        store.saveExpense(
          g.id,
          ExpenseInput(title: ' ', at: t0, totalMinor: 1000, paidBy: asha, yourMinor: 1000, shares: const []),
        ),
        throwsArgumentError,
      );
      expect(await store.deleteGroupEntry(e.txnId), isTrue);
      expect(await store.groupEntries(), isEmpty);
      expect(await store.deleteGroupEntry(e.txnId), isFalse);
    });

    test('settle-ups between members and with the owner', () async {
      final g = await store.createGroup('Goa', members: [asha, ravi]);
      final r = await store.recordSettlement(g.id, from: ravi, to: asha, amountMinor: 30000, at: t0);
      expect((r.kind, r.paidBy?.name, r.yourMinor, r.totalMinor), (EntryKind.settlement, 'Ravi', 0, 30000));
      expect([for (final x in r.shares) (x.person.name, x.amountMinor)], [('Asha', 30000)]);
      final mine = await store.recordSettlement(g.id, from: null, to: asha, amountMinor: 1000, at: t0);
      expect((mine.paidBy, mine.shares.single.person.name), (null, 'Asha'));
      final theirs = await store.recordSettlement(g.id, from: ravi, to: null, amountMinor: 800, at: t0);
      expect(theirs.yourMinor, 800);
      expect(theirs.shares, isEmpty);
      expect(await store.groupEntries(), hasLength(3));
      expect(() => store.recordSettlement(g.id, from: ravi, to: ravi, amountMinor: 1, at: t0), throwsArgumentError);
      expect(() => store.recordSettlement(g.id, from: null, to: asha, amountMinor: 0, at: t0), throwsArgumentError);
      await expectLater(store.recordSettlement(g.id, from: 999, to: asha, amountMinor: 1, at: t0), throwsStateError);
    });

    test(
      'entries name members only; a retried settle-up with its id records once; deleteSplit leaves entries',
      () async {
        final g = await store.createGroup('Goa', members: [asha]);
        final outsider = ravi;
        Matcher notMember = throwsA(isA<GroupConflict>().having((e) => e.kind, 'kind', GroupConflictKind.notMember));
        await expectLater(store.recordSettlement(g.id, from: outsider, to: null, amountMinor: 1, at: t0), notMember);
        ExpenseInput hotel({required int paidBy, required int other}) => ExpenseInput(
          title: 'Hotel',
          at: t0,
          totalMinor: 3000,
          paidBy: paidBy,
          yourMinor: 1000,
          shares: [
            ShareInput('', 1000, personId: asha),
            ShareInput('', 1000, personId: other),
          ],
        );
        await expectLater(store.saveExpense(g.id, hotel(paidBy: outsider, other: asha)), notMember);
        await expectLater(store.saveExpense(g.id, hotel(paidBy: asha, other: outsider)), notMember);
        final a = await store.recordSettlement(
          g.id,
          from: asha,
          to: null,
          amountMinor: 500,
          at: t0,
          entryId: 'entry:x',
        );
        final b = await store.recordSettlement(
          g.id,
          from: asha,
          to: null,
          amountMinor: 500,
          at: t0,
          entryId: 'entry:x',
        );
        expect((a.txnId, b.txnId), ('entry:x', 'entry:x'));
        expect(await store.groupEntries(), hasLength(1));
        await expectLater(store.deleteSplit('entry:x'), throwsStateError);
        expect(await store.groupEntries(), hasLength(1));
      },
    );

    test('a line settled in one go: parts paid while unchanged, the rest a settle-up; undone exactly', () async {
      final g = await store.createGroup('Goa', members: [asha, ravi]);
      final dinner = await pay('sms:1', 90000);
      final cab = await pay('sms:2', 30000, hours: 1);
      await store.addToGroup(g.id, [dinner, cab]);
      // Asha owes 30000 + 10000; the cab part changed since it was read.
      await store.payShare(cab, asha, 1000);
      final done = await store.settleGroupLine(
        g.id,
        from: asha,
        to: null,
        amountMinor: 45000,
        at: t0,
        parts: [
          ShareApply(dinner, asha, deltaMinor: 30000, expectedPaid: 0),
          ShareApply(cab, asha, deltaMinor: 10000, expectedPaid: 0),
        ],
      );
      expect([for (final p in done.parts) (p.txnId, p.appliedMinor, p.paidAfter)], [(dinner, 30000, 30000)]);
      expect(done.entryMinor, 15000, reason: 'what the changed cab part did not take');
      expect((await store.split(done.entryId!))!.yourMinor, 15000);
      // A failing write rolls everything back.
      await expectLater(
        store.settleGroupLine(
          g.id,
          from: asha,
          to: null,
          amountMinor: 100,
          at: t0,
          parts: [ShareApply(cab, ravi, deltaMinor: 100, expectedPaid: 0)],
        ),
        throwsArgumentError,
      );
      expect(await store.groupEntries(), hasLength(1));
      expect(await store.undoGroupSettle(done), 45000);
      expect((await store.split(dinner))!.shares.firstWhere((x) => x.person.id == asha).paidMinor, 0);
      expect(await store.groupEntries(), isEmpty);
      expect(await store.undoGroupSettle(done), 0, reason: 'nothing left to take back');
    });

    test('a member with parts stays; only an empty group is deleted', () async {
      final g = await store.createGroup('Goa', members: [asha, ravi]);
      await store.addToGroup(g.id, [await pay('sms:1', 1000)]);
      await expectLater(
        store.removeGroupMember(g.id, asha),
        throwsA(isA<GroupConflict>().having((e) => e.kind, 'kind', GroupConflictKind.memberHasEntries)),
      );
      await expectLater(
        store.deleteGroup(g.id),
        throwsA(isA<GroupConflict>().having((e) => e.kind, 'kind', GroupConflictKind.notEmpty)),
      );
      final empty = await store.createGroup('Flat', members: [asha]);
      await store.deleteGroup(empty.id);
      expect([for (final x in await store.groups()) x.name], ['Goa']);
    });

    test('a merge moves parts, entries they paid and group memberships; paid amounts add up', () async {
      final g = await store.createGroup('Goa', members: [asha, ravi]);
      final dup = (await store.personNamed('A. Rao')).id;
      await store.addGroupMember(g.id, dup);
      final t = await pay('sms:1', 90000);
      await store.saveSplit(
        t,
        method: SplitMethod.equal,
        yourMinor: 30000,
        shares: [
          ShareInput('', 30000, personId: asha),
          ShareInput('', 30000, personId: dup),
        ],
        groupId: g.id,
      );
      await store.settleShare(t, asha, settled: true);
      await store.payShare(t, dup, 10000);
      final hotel = await store.saveExpense(
        g.id,
        ExpenseInput(
          title: 'Hotel',
          at: t0,
          totalMinor: 300000,
          paidBy: dup,
          yourMinor: 100000,
          shares: [
            ShareInput('', 100000, personId: dup),
            ShareInput('', 100000, personId: ravi),
          ],
        ),
      );
      final other = await store.createGroup('Flat', members: [dup]);
      await store.mergePeople(dup, into: asha);
      final s = (await store.split(t))!;
      expect(
        [for (final x in s.shares) (x.person.id, x.amountMinor, x.paidMinor, x.settled)],
        [(asha, 60000, 40000, false)],
      );
      expect((s.method, s.parts.totalMinor), (SplitMethod.amounts, 90000));
      expect((await store.split(hotel.txnId))!.paidBy?.id, asha);
      final groups = {for (final x in await store.groups()) x.id: x};
      expect([for (final m in groups[g.id]!.members) m.id], [asha, ravi]);
      expect([for (final m in groups[other.id]!.members) m.id], [asha]);
    });
  });

  group('schema version 9 (groups) on a file', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('groups_test');
      path = '${dir.path}/ledger.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// A ledger at schema 8: a split with one share settled and one paid in
    /// part, people with a phone; encrypted with [key] when given.
    Future<String> v8File({String? at, String? key}) async {
      void setup(Database db) => key == null ? null : prepareLedgerConnection(db, hexKey: key);
      final s = LedgerStore.open(NativeDatabase(File(at ?? path), setup: setup), clock: () => fixedClock);
      final txn = await post(s, 'sms:1', reading(amount: 1000));
      await s.personWithPhone('9876543210', name: 'Asha');
      await s.saveSplit(
        txn,
        method: SplitMethod.equal,
        yourMinor: 334,
        shares: const [ShareInput('Asha', 333), ShareInput('Ravi', 333)],
      );
      final people = await s.people();
      await s.settleShare(txn, people.first.id, settled: true);
      await s.payShare(txn, people.last.id, 100);
      await s.close();
      final raw = sqlite3.open(at ?? path);
      setup(raw);
      undoSchema9(raw);
      raw.execute('PRAGMA user_version = 8');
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
              'table ${r['name']} ${db.select('PRAGMA table_info("${r['name']}")').map((c) => '${c['name']} ${c['type']} ${c['notnull']} ${c['pk']} ${c['dflt_value']}').join(', ')}'
            else
              '${r['type']} ${r['name']} on ${r['tbl_name']}',
        };
      } finally {
        db.close();
      }
    }

    List<String> rows({String? at, String? key, required String sql}) {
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

    /// Every v8 table's rows (the v8 columns only), to show nothing changed.
    final v8Rows = [
      '$v8Splits ORDER BY 1',
      'SELECT * FROM split_shares ORDER BY 1, 2',
      'SELECT * FROM people ORDER BY 1',
      'SELECT * FROM txns ORDER BY 1',
      'SELECT * FROM evidence ORDER BY 1',
      'SELECT * FROM observations ORDER BY 1',
    ];
    List<String> dump({String? at, String? key}) => [for (final q in v8Rows) ...rows(at: at, key: key, sql: q)];

    Future<void> expectUpgraded(LedgerStore s, String txn) async {
      final split = (await s.split(txn))!;
      expect(split.groupId, isNull, reason: 'an old split is in no group');
      expect(
        [for (final x in split.shares) (x.person.name, x.paidMinor, x.settled)],
        [('Asha', 333, true), ('Ravi', 100, false)],
      );
      // The new tables and columns work.
      final people = await s.people();
      final g = await s.createGroup('Goa', members: [for (final p in people) p.id]);
      await s.moveSplitToGroup(txn, g.id);
      expect((await s.split(txn))!.groupId, g.id);
      final e = await s.recordSettlement(g.id, from: people.last.id, to: null, amountMinor: 50, at: t0);
      expect((await s.groupEntries()).single.txnId, e.txnId);
    }

    test('the test file is a real v8 file', () async {
      await v8File();
      final reference = '${dir.path}/v8.db';
      final v8 = DatabaseAtV8(NativeDatabase(File(reference)));
      await v8.customSelect('SELECT 1').get();
      await v8.close();
      expect(schemaOf(path), schemaOf(reference));
      expect(version(), 8);
    });

    test('a v8 ledger upgrades in place: every row kept, the schema a fresh one\'s', () async {
      final txn = await v8File();
      final before = dump();
      final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect((await s.split(txn))!.groupId, isNull);
      await s.close();
      expect(version(), ledgerSchemaVersion);
      expect(dump(), before, reason: 'no row of the v8 tables changed');
      final fresh = '${dir.path}/fresh.db';
      final f = LedgerStore.open(NativeDatabase(File(fresh)), clock: () => fixedClock);
      await f.groups();
      await f.close();
      expect(schemaOf(path), schemaOf(fresh));
      final again = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectUpgraded(again, txn);
      await again.close();
    });

    test('an encrypted 8 → 9 upgrade cut short (tables made, two columns added, version 8) completes', () async {
      const key = 'b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9b9';
      void setup(Database db) => prepareLedgerConnection(db, hexKey: key);
      final txn = await v8File(key: key);
      final raw = sqlite3.open(path);
      setup(raw);
      raw.execute(
        'CREATE TABLE split_groups (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, '
        'starts_on INTEGER NULL, ends_on INTEGER NULL, archived_at INTEGER NULL, created_at INTEGER NOT NULL, '
        'updated_at INTEGER NOT NULL)',
      );
      raw.execute('ALTER TABLE splits ADD COLUMN group_id INTEGER NULL');
      raw.execute('ALTER TABLE splits ADD COLUMN paid_by INTEGER NULL');
      raw.close();
      final s = LedgerStore.open(NativeDatabase(File(path), setup: setup), clock: () => fixedClock);
      await expectUpgraded(s, txn);
      await s.close();
      expect(version(key: key), ledgerSchemaVersion);
      expect(rows(key: key, sql: 'PRAGMA integrity_check').single, '[ok]');
      final fresh = '${dir.path}/fresh.db';
      final f = LedgerStore.open(NativeDatabase(File(fresh), setup: setup), clock: () => fixedClock);
      await f.groups();
      await f.close();
      expect(schemaOf(path, key: key), schemaOf(fresh, key: key));
      final plain = sqlite3.open(path);
      expect(() => plain.select('SELECT count(*) FROM splits'), throwsA(anything), reason: 'still encrypted');
      plain.close();
    });

    test('an 8 → 9 upgrade run again (version set back to 8) changes nothing, groups kept', () async {
      final txn = await v8File();
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectUpgraded(s, txn);
      await s.close();
      const all = [
        'SELECT * FROM splits ORDER BY 1',
        'SELECT * FROM split_shares ORDER BY 1, 2',
        'SELECT * FROM split_groups ORDER BY 1',
        'SELECT * FROM group_members ORDER BY 1, 2',
      ];
      final before = [for (final q in all) ...rows(sql: q)];
      final raw = sqlite3.open(path);
      raw.execute('PRAGMA user_version = 8');
      raw.close();
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect((await s.groups()).single.name, 'Goa');
      await s.close();
      expect([for (final q in all) ...rows(sql: q)], before);
      expect(version(), ledgerSchemaVersion);
    });

    for (final encrypted in [false, true]) {
      test('two engines opening a${encrypted ? 'n encrypted' : ''} v8 ledger at once both upgrade it', () async {
        final file = path; // this test's file, whatever setUp does after a timeout
        final folder = File(file).parent;
        const key = 'c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9';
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
          final txn = await v8File(at: file, key: encrypted ? key : null);
          final before = dump(at: file, key: encrypted ? key : null);
          QueryExecutor connect() => NativeDatabase.createInBackground(File(file), setup: setup);
          final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
          final people = await stores[0].people();
          final made = await Future.wait([
            stores[0].createGroup('Goa', members: [for (final p in people) p.id]),
            stores[1].createGroup('Flat'),
          ]);
          await stores[1].moveSplitToGroup(txn, made.first.id);
          expect((await stores[0].split(txn))!.groupId, made.first.id, reason: 'round $round');
          expect((await stores[1].groups()).length, 2);
          for (final x in stores) {
            await x.close();
          }
          expect(version(at: file, key: encrypted ? key : null), ledgerSchemaVersion);
          expect(rows(at: file, key: encrypted ? key : null, sql: 'PRAGMA integrity_check').single, '[ok]');
          final after = dump(at: file, key: encrypted ? key : null);
          // Only the split's updated time changed (moved into the group).
          expect(after.skip(1), before.skip(1), reason: 'round $round');
          for (final f in folder.listSync()) {
            f.deleteSync();
          }
        }
      }, timeout: const Timeout(Duration(minutes: 3)));
    }
  });
}
