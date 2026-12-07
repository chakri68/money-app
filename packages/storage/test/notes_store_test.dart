// F5: the owner's note on any payment (schema 12): set, edited, cleared,
// following the payment when its id changes, one note for hand entries,
// migration rigour and backups. All notes, readings and payees in this file
// are synthetic test data.
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions, QueryExecutor;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';
import 'package:money_storage/src/database.dart' show onUpgradeEnteredForTesting, onUpgradeStepsForTesting;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart' hide Skip;

import 'drift/ledger/generated/schema.dart';
import 'drift/ledger/generated/schema_v11.dart' show DatabaseAtV11;
import 'groups_test.dart' show undoSchema12, undoSchema9;
import 'ledger_store_test.dart' show fixedClock, message, reading, t0;
import 'manual_entries_test.dart' show input;
import 'splits_test.dart' show post;
import 'statement_store_test.dart' show importAll, rowOf, saveFormat;

const _key = 'a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('notes on payments', () {
    late LedgerStore store;
    setUp(() => store = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock));
    tearDown(() => store.close());

    test('added, edited and cleared on a payment read from a message; trimmed', () async {
      final id = await post(store, 'sms:1', reading());
      expect(await store.paymentNote(id), isNull);
      await store.setPaymentNote(id, '  Synthetic gift for a friend  ');
      expect(await store.paymentNote(id), 'Synthetic gift for a friend');
      await store.setPaymentNote(id, 'Synthetic second thought');
      expect(await store.paymentNotes(), {id: 'Synthetic second thought'});
      await store.setPaymentNote(id, '   ');
      expect(await store.paymentNotes(), isEmpty);
      await store.setPaymentNote(id, 'Synthetic again');
      await store.setPaymentNote(id, null);
      expect(await store.paymentNote(id), isNull);
    });

    test('refuses a note over 500 characters, a missing payment and a void one; nothing stored', () async {
      final id = await post(store, 'sms:1', reading());
      expect(() => store.setPaymentNote(id, 'x' * 501), throwsArgumentError);
      expect(() => store.setPaymentNote('txn:nope', 'Synthetic'), throwsA(isA<PaymentGone>()));
      // 500 emoji are 500 characters (code points), not 1000 UTF-16 units.
      await store.setPaymentNote(id, '🍵' * 500);
      expect((await store.paymentNote(id))!.runes.length, 500);
      await store.settle('sms:1', const NotPayment());
      expect(() => store.setPaymentNote(id, 'Synthetic'), throwsA(isA<PaymentGone>()));
    });

    test('the error for a long note does not carry its text', () {
      try {
        cleanPaymentNote('SYNTHETIC-SECRET ${'y' * 600}');
        fail('not refused');
      } on ArgumentError catch (e) {
        expect('$e', isNot(contains('SYNTHETIC-SECRET')));
      }
    });

    test('"Not a payment" then Undo: the note follows the payment re-posted under a new id', () async {
      final id = await post(store, 'sms:1', reading());
      await store.setPaymentNote(id, 'Synthetic note');
      await store.settle('sms:1', const NotPayment());
      await store.settle('sms:1', null);
      final again = (await store.observation('sms:1'))!.txnId!;
      expect(again, isNot(id));
      expect(await store.paymentNotes(), {again: 'Synthetic note'});
    });

    test('a re-read with another amount re-posts it: the note follows', () async {
      final id = await post(store, 'sms:1', reading());
      await store.setPaymentNote(id, 'Synthetic note');
      final o = reading(amount: 61000);
      await store.record(message('sms:1', o), o);
      final again = (await store.observation('sms:1'))!.txnId!;
      expect(again, isNot(id));
      expect(await store.paymentNote(again), 'Synthetic note');
    });

    test('a statement row\'s payment re-posted ("Not a payment", Undo) keeps its note', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'n1', day: 5, amount: 4321)]);
      final id = (await store.observation('stmt:n1'))!.txnId!;
      await store.setPaymentNote(id, 'Synthetic statement note');
      await store.settle('stmt:n1', const NotPayment());
      await store.settle('stmt:n1', null);
      final again = (await store.observation('stmt:n1'))!.txnId!;
      expect(again, isNot(id));
      expect(await store.paymentNote(again), 'Synthetic statement note');
    });

    test('a re-read to the amount of another noted payment: each note stays its own payment\'s', () async {
      final a = await post(store, 'sms:1', reading());
      await store.setPaymentNote(a, 'Synthetic first');
      final b = await post(store, 'sms:2', reading(amount: 70000, at: t0.add(const Duration(days: 2))));
      await store.setPaymentNote(b, 'Synthetic second');
      final o = reading(amount: 70000, at: t0.add(const Duration(days: 2)));
      await store.record(message('sms:1', o), o);
      final now = (await store.observation('sms:1'))!.txnId!;
      expect(now, isNot(a));
      expect(now, isNot(b));
      expect(await store.paymentNotes(), {b: 'Synthetic second', now: 'Synthetic first'});
    });

    test('notes join: a blank line between, never twice, blanks dropped', () {
      expect(joinNotes('A', 'B'), 'A\n\nB');
      expect(joinNotes('A\n\nB', 'B'), 'A\n\nB');
      expect(joinNotes('A\n\nB\n\nC', 'B'), 'A\n\nB\n\nC');
      expect(joinNotes('AB', 'B'), 'AB\n\nB', reason: 'only a whole paragraph counts as there');
      expect(joinNotes(null, ' B '), 'B');
      expect(joinNotes(' A ', '  '), 'A');
      expect(joinNotes(null, null), isNull);
      // A join may pass the limit: nothing is cut.
      expect(joinNotes('x' * 400, 'y' * 400)!.length, 802);
    });

    test('M1: a re-posted payment landing on one with its own note: the two are joined, none left on the void one', () async {
      final saved = await store.addManual(input(account: null, note: 'Synthetic entry note'));
      final old = saved.txnId!;
      await store.deleteManual(saved.entry.id);
      final id = await post(store, 'sms:1', reading(at: t0.add(const Duration(minutes: 5))));
      await store.setPaymentNote(id, 'Synthetic SMS note');
      await store.restoreManual(saved.entry.id);
      await store.settle(saved.entry.messageId, SameAs(id));
      expect(await store.paymentNotes(), {id: 'Synthetic SMS note\n\nSynthetic entry note'});
      expect(await store.paymentNote(old), isNull);
    });

    test('R1: a removed note over 500 comes back whole on Undo (restoring), never as new text', () async {
      final id = await post(store, 'sms:1', reading());
      await store.setPaymentNote(id, 'A' * 300);
      final saved = await store.addManual(input(account: null, note: 'B' * 300));
      await store.settle(saved.entry.messageId, SameAs(id));
      final long = (await store.paymentNote(id))!;
      expect(long.length, 602);
      await store.setPaymentNote(id, null);
      expect(() => store.setPaymentNote(id, long), throwsArgumentError, reason: 'as typed text it is over');
      await store.setPaymentNote(id, long, restoring: true);
      expect(await store.paymentNote(id), long);
    });

    test('the long-note error counts characters as the limit does (code points)', () {
      try {
        cleanPaymentNote('🍵' * 501);
        fail('not refused');
      } on ArgumentError catch (e) {
        expect('$e', contains('501 characters'));
      }
    });

    group('hand entries: one note, the payment\'s', () {
      test('entered with a note: it is the payment\'s; an edit replaces it, blank clears it', () async {
        final saved = await store.addManual(input(note: ' Synthetic tea '));
        expect(await store.paymentNote(saved.txnId!), 'Synthetic tea');
        expect((await store.manualEntry(saved.entry.id))!.note, isNull);
        await store.editManual(saved.entry.id, input(note: 'Synthetic coffee'));
        expect(await store.paymentNotes(), {saved.txnId!: 'Synthetic coffee'});
        await store.editManual(saved.entry.id, input(note: ''));
        expect(await store.paymentNotes(), isEmpty);
      });

      test('a note set from the payment sheet is the one the entry edit shows and keeps', () async {
        final saved = await store.addManual(input(note: null));
        await store.setPaymentNote(saved.txnId!, 'Synthetic from the sheet');
        expect(await store.paymentNote(saved.txnId!), 'Synthetic from the sheet');
        await store.editManual(saved.entry.id, input(amount: 7000, note: 'Synthetic from the sheet'));
        expect(await store.paymentNote(saved.txnId!), 'Synthetic from the sheet');
      });

      test('refuses an entry with a note over 500 characters; nothing stored', () async {
        expect(() => store.addManual(input(note: 'z' * 501)), throwsArgumentError);
        expect(await store.manualEntry(1), isNull);
      });

      test('deleted: the note goes with its payment; Undo brings it back', () async {
        final saved = await store.addManual(input(note: 'Synthetic note'));
        await store.deleteManual(saved.entry.id);
        expect(await store.posted(), isEmpty);
        final back = await store.restoreManual(saved.entry.id);
        expect(await store.paymentNote(back.txnId!), 'Synthetic note');
        expect((await store.paymentNotes()).keys, [back.txnId]);
      });

      test('on Review (no payment yet): the note waits on the entry, then is the payment\'s after "Same as"', () async {
        final id = await post(store, 'sms:1', reading());
        final saved = await store.addManual(input(account: null, note: 'Synthetic waiting'));
        expect(saved.txnId, isNull);
        expect((await store.manualEntry(saved.entry.id))!.note, 'Synthetic waiting');
        await store.settle(saved.entry.messageId, SameAs(id));
        expect(await store.paymentNote(id), 'Synthetic waiting');
        expect((await store.manualEntry(saved.entry.id))!.note, isNull);
      });

      test('delete, its SMS comes, Undo, "Same as": the note follows to the SMS payment', () async {
        final saved = await store.addManual(input(account: null, note: 'Synthetic merged'));
        await store.deleteManual(saved.entry.id);
        final id = await post(store, 'sms:1', reading(at: t0.add(const Duration(minutes: 5))));
        await store.restoreManual(saved.entry.id);
        await store.settle(saved.entry.messageId, SameAs(id));
        expect(await store.paymentNotes(), {id: 'Synthetic merged'});
      });

      test('I1: "Same as" a payment with its own note joins the two; a later entry edit keeps both', () async {
        final id = await post(store, 'sms:1', reading());
        await store.setPaymentNote(id, 'Synthetic SMS note');
        final saved = await store.addManual(input(account: null, note: 'Synthetic entry note'));
        await store.settle(saved.entry.messageId, SameAs(id));
        const both = 'Synthetic SMS note\n\nSynthetic entry note';
        expect(await store.paymentNote(id), both);
        expect((await store.manualEntry(saved.entry.id))!.note, isNull, reason: 'no hidden second note');
        // The entry sheet shows the payment's note; a payee fix saves it as shown.
        await store.editManual(saved.entry.id, input(account: null, payee: 'Fixed payee', note: both));
        expect(await store.paymentNote(id), both);
      });

      test('I1: an edit never writes over a note waiting on an entry with no payment', () async {
        final id = await post(store, 'sms:1', reading());
        final saved = await store.addManual(input(account: null, note: 'Synthetic waiting'));
        expect(saved.txnId, isNull);
        await store.editManual(saved.entry.id, input(account: null, note: 'Synthetic typed'));
        expect((await store.manualEntry(saved.entry.id))!.note, 'Synthetic waiting\n\nSynthetic typed');
        await store.settle(saved.entry.messageId, SameAs(id));
        expect(await store.paymentNotes(), {id: 'Synthetic waiting\n\nSynthetic typed'});
      });

      test('I2: a joined note over 500 is kept on an edit, can be shortened, not made longer', () async {
        final id = await post(store, 'sms:1', reading());
        await store.setPaymentNote(id, 'A' * 400);
        final saved = await store.addManual(input(account: null, note: 'B' * 400));
        await store.settle(saved.entry.messageId, SameAs(id));
        final long = await store.paymentNote(id);
        expect(long!.length, 802, reason: 'joined whole, nothing cut');
        await store.editManual(saved.entry.id, input(account: null, payee: 'Fixed', note: long));
        expect(await store.paymentNote(id), long);
        await store.setPaymentNote(id, long.substring(0, 801));
        expect((await store.paymentNote(id))!.length, 801);
        expect(() => store.setPaymentNote(id, '${long}C'), throwsArgumentError);
        expect(() => store.editManual(saved.entry.id, input(account: null, note: 'Z' * 900)), throwsArgumentError);
        await store.setPaymentNote(id, 'short');
        expect(() => store.setPaymentNote(id, 'L' * 501), throwsArgumentError);
      });
    });
  });

  group('schema version 12 (payment notes) on a file', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('notes_schema_test');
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

    /// A ledger at schema 11 with three hand entries as v11 stored them:
    /// two posted with notes (on their row), one on Review with a note, and
    /// an SMS payment. Returns the entries' payments (null: on Review).
    Future<List<String?>> v11File({String? at, String? key}) async {
      final s = open(at: at, key: key);
      final sms = await post(s, 'sms:1', reading());
      final a = await s.addManual(input(note: null, amount: 1100));
      final b = await s.addManual(input(note: null, amount: 2200));
      final c = await s.addManual(input(account: null, note: null)); // looks like sms:1: on Review
      expect(c.txnId, isNull);
      await s.close();
      final raw = openRaw(at: at, key: key);
      undoSchema12(raw);
      raw.execute("UPDATE manual_entries SET note = 'Synthetic A' WHERE id = ${a.entry.id}");
      raw.execute("UPDATE manual_entries SET note = 'Synthetic B' WHERE id = ${b.entry.id}");
      raw.execute("UPDATE manual_entries SET note = 'Synthetic C' WHERE id = ${c.entry.id}");
      raw.execute('PRAGMA user_version = 11');
      raw.close();
      return [a.txnId, b.txnId, c.txnId, sms];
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
      await s.paymentNotes();
      await s.close();
      return schemaOf(f, key: key);
    }

    /// Every row of the tables a v11 file has, but the entries' notes.
    List<String> dump({String? at, String? key}) {
      final db = openRaw(at: at, key: key);
      try {
        return [
          for (final t in ['txns', 'evidence', 'observations', 'accounts'])
            for (final r in db.select('SELECT * FROM $t ORDER BY 1')) '$t ${r.values}',
          for (final r in db.select('SELECT id, amount_minor, txn_id, deleted_at FROM manual_entries ORDER BY 1'))
            'manual_entries ${r.values}',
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

    Map<int, String?> entryNotes({String? at, String? key}) {
      final db = openRaw(at: at, key: key);
      try {
        return {for (final r in db.select('SELECT id, note FROM manual_entries')) r['id'] as int: r['note'] as String?};
      } finally {
        db.close();
      }
    }

    /// The notes moved: the posted entries' are their payments', the one on
    /// Review waits on its entry.
    Future<void> expectMoved(LedgerStore s, List<String?> ids) async {
      expect(await s.paymentNotes(), {ids[0]!: 'Synthetic A', ids[1]!: 'Synthetic B'});
      expect((await s.manualEntry(1))!.note, isNull);
      expect((await s.manualEntry(2))!.note, isNull);
      expect((await s.manualEntry(3))!.note, 'Synthetic C');
    }

    test('the test file is a real v11 file', () async {
      await v11File();
      final reference = '${dir.path}/v11.db';
      final v11 = DatabaseAtV11(NativeDatabase(File(reference)));
      await v11.customSelect('SELECT 1').get();
      await v11.close();
      expect(schemaOf(path), schemaOf(reference));
      expect(version(), 11);
    });

    test('a v11 ledger upgrades in place: notes moved to their payments, every row kept, a fresh schema', () async {
      final ids = await v11File();
      final before = dump();
      final s = open();
      await expectMoved(s, ids);
      // Works: a note on the SMS payment.
      await s.setPaymentNote(ids[3]!, 'Synthetic new');
      await s.close();
      expect(version(), 12);
      expect(dump(), before);
      expect(schemaOf(path), await freshSchema());
    });

    test('an encrypted 11 → 12 upgrade cut short (table made, one note copied, version 11) completes', () async {
      final ids = await v11File(key: _key);
      final raw = openRaw(key: _key);
      raw.execute('CREATE TABLE payment_notes (txn_id TEXT NOT NULL, note TEXT NOT NULL, updated_at INTEGER NOT NULL, PRIMARY KEY (txn_id))');
      raw.execute("INSERT INTO payment_notes VALUES ('${ids[0]}', 'Synthetic A', 1)");
      raw.close();
      final s = open(key: _key);
      await expectMoved(s, ids);
      await s.close();
      expect(version(key: _key), 12);
      final check = openRaw(key: _key);
      expect(check.select('PRAGMA integrity_check').single.values.single, 'ok');
      check.close();
      expect(schemaOf(path, key: _key), await freshSchema(key: _key));
      final plain = sqlite3.open(path);
      expect(() => plain.select('SELECT count(*) FROM payment_notes'), throwsA(anything), reason: 'still encrypted');
      plain.close();
    });

    test('an 11 → 12 upgrade run again (version set back to 11) changes nothing', () async {
      final ids = await v11File();
      var s = open();
      await s.setPaymentNote(ids[0]!, 'Synthetic edited');
      await s.close();
      final notes = entryNotes();
      final raw = openRaw();
      raw.execute('PRAGMA user_version = 11');
      raw.close();
      s = open();
      expect(await s.paymentNotes(), {ids[0]!: 'Synthetic edited', ids[1]!: 'Synthetic B'});
      await s.close();
      expect(entryNotes(), notes);
      expect(version(), 12);
    });

    for (final encrypted in [false, true]) {
      test(
        'two engines on a${encrypted ? 'n encrypted' : ''} v11 ledger under contention: the upgrade runs once, '
        'the version never goes back',
        () async {
          final file = path;
          final key = encrypted ? _key : null;
          void setup(Database db) {
            if (encrypted) {
              prepareLedgerConnection(db, hexKey: _key);
            } else {
              db.execute('PRAGMA busy_timeout = 5000');
              db.execute('PRAGMA journal_mode = WAL');
            }
          }

          final runs = <(int, int)>[];
          final entered = <int>[];
          onUpgradeStepsForTesting = (from, to) => runs.add((from, to));
          onUpgradeEnteredForTesting = entered.add;
          addTearDown(() {
            onUpgradeStepsForTesting = null;
            onUpgradeEnteredForTesting = null;
          });
          for (var round = 0; round < 3; round++) {
            if (path != file) return; // timed out: never touch another test's file
            runs.clear();
            entered.clear();
            final ids = await v11File(at: file, key: key);
            // Induced contention: another connection holds the write lock
            // while both engines read the old version and queue behind it.
            final holder = openRaw(at: file, key: key);
            setup(holder); // WAL, as the app's connections are: readers go on
            holder.execute('BEGIN IMMEDIATE');
            // A third connection watches the version as the engines go.
            final watcher = openRaw(at: file, key: key);
            setup(watcher);
            final seen = <int>[];
            var watching = true;
            Future<void> watch() async {
              while (watching) {
                seen.add(watcher.select('PRAGMA user_version').single.values.single as int);
                await Future<void>.delayed(const Duration(milliseconds: 2));
              }
            }

            final watched = watch();
            QueryExecutor connect() => NativeDatabase.createInBackground(File(file), setup: setup);
            final opening = Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
            await Future<void>.delayed(const Duration(milliseconds: 300));
            holder.execute('COMMIT');
            holder.close();
            final stores = await opening;
            final notes = await Future.wait([stores[0].paymentNotes(), stores[1].paymentNotes()]);
            for (final x in stores) {
              await x.close();
            }
            watching = false;
            await watched;
            watcher.close();
            // Both engines read 11 and came to upgrade (they contended); the
            // steps ran once.
            expect(entered, [11, 11], reason: 'both engines entered the upgrade: round $round');
            expect(runs, [(11, 12)], reason: 'one engine upgraded, the other found it done: round $round');
            expect(notes[0], {ids[0]!: 'Synthetic A', ids[1]!: 'Synthetic B'}, reason: 'moved once, never joined twice');
            expect(notes[1], notes[0]);
            for (var k = 1; k < seen.length; k++) {
              expect(seen[k], greaterThanOrEqualTo(seen[k - 1]), reason: 'version went back: $seen');
            }
            expect(seen.toSet().difference({11, 12}), isEmpty, reason: 'one step from 11 to 12: $seen');
            expect(version(at: file, key: key), 12);
            for (final f in File(file).parent.listSync()) {
              f.deleteSync(recursive: true);
            }
          }
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );
      test('two engines opening a${encrypted ? 'n encrypted' : ''} v11 ledger at once both upgrade it', () async {
        final file = path; // a body outliving its timeout never touches the next test's file
        final folder = dir;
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
          final ids = await v11File(at: file, key: encrypted ? _key : null);
          final before = dump(at: file, key: encrypted ? _key : null);
          QueryExecutor connect() => NativeDatabase.createInBackground(File(file), setup: setup);
          final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
          final notes = await Future.wait([stores[0].paymentNotes(), stores[1].paymentNotes()]);
          expect(notes[0], {ids[0]!: 'Synthetic A', ids[1]!: 'Synthetic B'}, reason: 'round $round');
          expect(notes[1], notes[0], reason: 'round $round');
          for (final x in stores) {
            await x.close();
          }
          expect(version(at: file, key: encrypted ? _key : null), 12);
          expect(dump(at: file, key: encrypted ? _key : null), before, reason: 'round $round');
          for (final f in folder.listSync()) {
            f.deleteSync(recursive: true);
          }
        }
      }, timeout: const Timeout(Duration(minutes: 3)));
    }

    test('a v5 ledger upgrades to 12 in one go: entries\' notes moved, every row kept', () async {
      final ids = await v11File();
      final raw = openRaw();
      undoSchema9(raw);
      raw.execute('ALTER TABLE split_shares DROP COLUMN paid_minor');
      raw.execute('DROP TABLE person_vpa_refusals');
      raw.execute('DROP TABLE person_vpas');
      raw.execute('DROP INDEX people_phone');
      raw.execute('ALTER TABLE people DROP COLUMN phone');
      raw.execute('PRAGMA user_version = 5');
      raw.close();
      final before = dump();
      final s = open();
      await expectMoved(s, ids);
      await s.close();
      expect(version(), 12);
      expect(dump(), before);
      expect(schemaOf(path), await freshSchema());
    });

    /// Takes the file back to v11 and gives entries their notes as v11
    /// stored them (on the entry row).
    void toV11(Map<int, String> notes, {String? key}) {
      final raw = openRaw(key: key);
      undoSchema12(raw);
      for (final MapEntry(key: id, value: note) in notes.entries) {
        raw.execute('UPDATE manual_entries SET note = ? WHERE id = ?', [note, id]);
      }
      raw.execute('PRAGMA user_version = 11');
      raw.close();
    }

    test('I1: two entries on one payment in a v11 file: both notes joined on it, none left waiting', () async {
      final s = open();
      final sms = await post(s, 'sms:1', reading());
      final a = await s.addManual(input(account: null, note: null));
      final b = await s.addManual(input(account: null, note: null));
      await s.settle(a.entry.messageId, SameAs(sms));
      await s.settle(b.entry.messageId, SameAs(sms));
      await s.close();
      toV11({a.entry.id: 'Synthetic first', b.entry.id: 'Synthetic second'});
      final up = open();
      expect(await up.paymentNotes(), {sms: 'Synthetic first\n\nSynthetic second'});
      expect((await up.manualEntry(a.entry.id))!.note, isNull);
      expect((await up.manualEntry(b.entry.id))!.note, isNull);
      await up.close();
      // Run again (version set back): nothing joined twice.
      final raw = openRaw();
      raw.execute('PRAGMA user_version = 11');
      raw.close();
      final again = open();
      expect(await again.paymentNotes(), {sms: 'Synthetic first\n\nSynthetic second'});
      await again.close();
    });

    test('I2: notes over 500 from before F5 never block a write: Not a payment, an edit, a shortening', () async {
      final s = open();
      await post(s, 'sms:1', reading());
      final a = await s.addManual(input(note: null, amount: 1100));
      final c = await s.addManual(input(account: null, note: null)); // on Review, a candidate: sms:1's payment
      await s.close();
      toV11({a.entry.id: 'A' * 600, c.entry.id: 'C' * 600});
      final up = open();
      expect((await up.paymentNote(a.txnId!))!.length, 600);
      expect((await up.manualEntry(c.entry.id))!.note!.length, 600);
      // Its candidate goes: the waiting entry is decided again, and posts.
      await up.settle('sms:1', const NotPayment());
      final cTxn = (await up.observation(c.entry.messageId))!.txnId;
      if (cTxn != null) expect((await up.paymentNote(cTxn))!.length, 600);
      await up.editManual(a.entry.id, input(note: 'A' * 600, amount: 1200));
      expect((await up.paymentNote(a.txnId!))!.length, 600);
      await up.setPaymentNote(a.txnId!, 'A' * 599);
      expect((await up.paymentNote(a.txnId!))!.length, 599);
      await up.close();
    });

    test('I2: a waiting note over 500 from before F5 joins on "Same as"', () async {
      final s = open();
      final sms = await post(s, 'sms:1', reading());
      final c = await s.addManual(input(account: null, note: null));
      await s.close();
      toV11({c.entry.id: 'C' * 600});
      final up = open();
      await up.settle(c.entry.messageId, SameAs(sms));
      expect((await up.paymentNote(sms))!.length, 600);
      await up.close();
    });

    test('M3: a deleted entry\'s note moves only when its payment is void; Undo brings either back', () async {
      final s = open();
      await post(s, 'sms:0', reading(amount: 100)); // the card account is known
      final merged = await s.addManual(input(account: 'acct:hdfc:1234', amount: 50000));
      final sms = await post(s, 'sms:1', reading(at: t0.add(const Duration(hours: 1))));
      expect(sms, merged.txnId, reason: 'the SMS attached to the entry\'s payment');
      final alone = await s.addManual(input(note: null, amount: 3300));
      await s.deleteManual(merged.entry.id);
      await s.deleteManual(alone.entry.id);
      await s.close();
      toV11({merged.entry.id: 'Synthetic merged', alone.entry.id: 'Synthetic alone'});
      final up = open();
      // The live SMS payment never showed the deleted entry's note: not now either.
      expect(await up.paymentNote(sms), isNull);
      expect((await up.manualEntry(merged.entry.id))!.note, 'Synthetic merged');
      expect(await up.paymentNote(alone.txnId!), 'Synthetic alone');
      final back = await up.restoreManual(alone.entry.id);
      expect(await up.paymentNote(back.txnId!), 'Synthetic alone');
      // Undo: back on its payment, or waiting on the entry while on Review.
      final again = await up.restoreManual(merged.entry.id);
      final where = again.txnId == null
          ? (await up.manualEntry(merged.entry.id))!.note
          : await up.paymentNote(again.txnId!);
      expect(where, 'Synthetic merged');
      await up.close();
    });

    for (final encrypted in [false, true]) {
      test('N1: a${encrypted ? 'n encrypted' : ''} ledger from a newer app is refused and keeps its version', () async {
        final key = encrypted ? _key : null;
        final ids = await v11File(key: key);
        var s = open(key: key);
        await s.paymentNotes(); // upgraded to this app's version
        await s.close();
        final raw = openRaw(key: key);
        raw.execute('PRAGMA user_version = ${ledgerSchemaVersion + 1}');
        raw.close();
        s = open(key: key);
        await expectLater(s.paymentNotes(), throwsA(isA<LedgerTooNew>()));
        await s.close();
        expect(version(key: key), ledgerSchemaVersion + 1, reason: 'never relabelled');
        // Through openReady (the app's open) too.
        await expectLater(
          LedgerStore.openReady(
            () => NativeDatabase(File(path), setup: key == null ? null : (db) => prepareLedgerConnection(db, hexKey: key)),
            attempts: 1,
          ),
          throwsA(isA<LedgerTooNew>()),
        );
        expect(version(key: key), ledgerSchemaVersion + 1);
        // Back at this app's version, it opens with its notes.
        final back = openRaw(key: key);
        back.execute('PRAGMA user_version = $ledgerSchemaVersion');
        back.close();
        s = open(key: key);
        expect(await s.paymentNotes(), {ids[0]!: 'Synthetic A', ids[1]!: 'Synthetic B'});
        await s.close();
      });
    }

    test('migrations from every version (1 to 11) give exactly the version-12 schema', () async {
      final verifier = SchemaVerifier(GeneratedHelper());
      for (var from = 1; from <= 11; from++) {
        final schema = await verifier.schemaAt(from);
        final db = LedgerDatabase(schema.newConnection());
        await verifier.migrateAndValidate(db, 12);
        await db.close();
      }
    });

    group('backup', () {
      const pass = 'correct horse battery';
      final now = DateTime.utc(2026, 12, 7, 9);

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

      LedgerStore restore(String file, String key) {
        final reader = BackupReader.open(file, pass, currentSchema: ledgerSchemaVersion);
        reader.verify();
        reader.restoreLedger('${dir.path}/restored.db', hexKey: key);
        reader.close();
        return LedgerStore.open(
          NativeDatabase(File('${dir.path}/restored.db'), setup: (db) => prepareLedgerConnection(db, hexKey: key)),
          clock: () => fixedClock,
        );
      }

      test('notes travel: a round trip keeps every note', () async {
        final s = open(key: _key);
        final id = await post(s, 'sms:1', reading());
        await s.setPaymentNote(id, 'Synthetic travels');
        final saved = await s.addManual(input(amount: 900, note: 'Synthetic by hand'));
        await s.close();
        final meta = write('${dir.path}/out.moneybackup');
        expect(meta.schemaVersion, 12);
        expect(meta.hashes.containsKey('payment_notes'), isTrue);
        final back = restore('${dir.path}/out.moneybackup', 'd1' * 32);
        expect(await back.paymentNotes(), {id: 'Synthetic travels', saved.txnId!: 'Synthetic by hand'});
        await back.close();
      });

      test('a v11 backup restores at 11 and moves the entries\' notes on open', () async {
        final ids = await v11File(key: _key);
        final meta = write('${dir.path}/old.moneybackup');
        expect(meta.schemaVersion, 11);
        final back = restore('${dir.path}/old.moneybackup', 'e2' * 32);
        expect(await back.paymentNotes(), {ids[0]!: 'Synthetic A', ids[1]!: 'Synthetic B'});
        await back.close();
      });
    });
  });
}
