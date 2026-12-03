// All messages, readings, payees and notes in this file are synthetic test data.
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

const card = 'acct:hdfc:1234';

ManualInput input({
  int amount = 50000,
  Direction direction = Direction.debit,
  DateTime? at,
  String? payee = 'Corner shop',
  String? account = cashAccountId,
  String? note = 'Synthetic note',
}) => ManualInput(
  amountMinor: amount,
  direction: direction,
  occurredAt: at ?? t0.add(const Duration(minutes: 5)),
  payee: payee,
  accountId: account,
  note: note,
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late LedgerStore store;
  setUp(() => store = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock));
  tearDown(() => store.close());

  /// Records an SMS (card ••1234 of hdfc) and returns its transaction.
  Future<String> sms(String id, {int amount = 50000, DateTime? at}) async {
    final o = reading(amount: amount, at: at ?? t0);
    await store.record(message(id, o), o);
    return (await store.observation(id))!.txnId!;
  }

  test('a cash entry posts its own transaction, read as the user typed it', () async {
    final saved = await store.addManual(input());
    expect(saved.decision, const NewTxn());
    expect(saved.entry.messageId, 'manual:${saved.entry.id}');
    expect(saved.entry.note, 'Synthetic note');
    expect(saved.entry.accountId, cashAccountId);
    expect(saved.entry.txnId, saved.txnId);
    final p = (await store.postedBetween()).single;
    expect(p.txn.id, saved.txnId);
    expect(p.txn.amountMinor, 50000);
    expect(p.txn.accountId, isNull);
    expect(p.merchant, 'Corner shop');
    expect(p.readers, [manualReader]);
    expect(p.byHandOnly, isTrue);
    expect(p.manual!.id, saved.entry.id);
    // Cash is never matched: an SMS of the same amount is another payment.
    await sms('sms:1');
    expect(await store.posted(), hasLength(2));
  });

  test('refuses an amount not above zero and an unknown account; nothing stored', () async {
    expect(() => store.addManual(input(amount: 0)), throwsArgumentError);
    expect(() => store.addManual(input(account: 'acct:nope:0000')), throwsArgumentError);
    expect(await store.posted(), isEmpty);
    expect(await store.manualEntry(1), isNull);
  });

  test('entered first with the card, then the SMS: attaches, counted once', () async {
    await sms('sms:0', amount: 100); // makes the card account known
    final saved = await store.addManual(input(account: card));
    expect(saved.decision, const NewTxn());
    final id = await sms('sms:1', at: t0.add(const Duration(hours: 1)));
    expect(id, saved.txnId);
    final p = (await store.postedBetween()).firstWhere((p) => p.txn.id == id);
    expect(p.readers, [manualReader, 'rule:r1']);
    expect(p.byHandOnly, isFalse);
    expect(p.merchant, 'Corner shop', reason: 'what the user typed is shown first');
    expect(p.txn.verified, isTrue);
    expect(p.account!.mask, '1234');
  });

  test('the SMS first, then entered: review with "Same as", settled into one', () async {
    final id = await sms('sms:1');
    final saved = await store.addManual(input(account: null));
    expect(saved.decision, Review([id], reviewLooksRecorded));
    expect(saved.txnId, isNull);
    final r = (await store.inReview()).single;
    expect(r.messageId, saved.entry.messageId);
    expect(r.candidateTxnIds, [id]);
    expect(await store.settle(saved.entry.messageId, SameAs(id)), Attach(id));
    expect(await store.posted(), hasLength(1));
    expect(await store.inReview(), isEmpty);
    expect([for (final e in await store.evidenceOf(id)) e.messageId], ['sms:1', saved.entry.messageId]);
  });

  test('edit keeps the transaction id; the new amount, payee and time are its', () async {
    final saved = await store.addManual(input());
    final edited = await store.editManual(
      saved.entry.id,
      input(amount: 12345, payee: 'Bakery', note: '  ', direction: Direction.credit),
    );
    expect(edited.txnId, saved.txnId);
    expect(edited.entry.note, isNull);
    final t = (await store.txn(saved.txnId!))!;
    expect(t.amountMinor, 12345);
    expect(t.direction, Direction.credit);
    expect(t.counterparty, 'Bakery');
    expect(await store.posted(), hasLength(1));
  });

  test('delete voids it (row kept); undo posts it again with its split and category', () async {
    final saved = await store.addManual(input());
    final old = saved.txnId!;
    await store.saveSplit(old, method: SplitMethod.equal, yourMinor: 25000, shares: const [ShareInput('Asha', 25000)]);
    await store.chooseCategory(txnCategoryKey(old), 'food');

    final deleted = await store.deleteManual(saved.entry.id);
    expect(deleted.decision, Detach(old, const Skip()));
    expect(deleted.entry.deleted, isTrue);
    expect(await store.posted(), isEmpty);
    expect((await store.txn(old))!.state, TxnState.void_);
    expect(await store.inReview(), isEmpty);
    expect(() => store.editManual(saved.entry.id, input()), throwsStateError);

    final back = await store.restoreManual(saved.entry.id);
    expect(back.entry.deleted, isFalse);
    final now = back.txnId!;
    expect((await store.posted()).single.id, now);
    expect((await store.split(now))!.shares.single.person.name, 'Asha');
    expect(await store.split(old), isNull);
    expect((await store.categoryChoices())[txnCategoryKey(now)], 'food');
    expect((await store.categoryChoices()).containsKey(txnCategoryKey(old)), isFalse);
  });

  test('entries survive a re-record of every message (reconcile-all)', () async {
    final saved = await store.addManual(input());
    final id = await sms('sms:1', amount: 777);
    final o = reading(amount: 777);
    await store.record(message('sms:1', o), o);
    expect((await store.posted()).map((t) => t.id).toSet(), {saved.txnId, id});
  });

  test('category choices: set, replace, forget', () async {
    await store.chooseCategory('payee:corner shop', 'food');
    await store.chooseCategory('payee:corner shop', 'groceries');
    await store.chooseCategory('txn:txn:9', 'bills');
    expect(await store.categoryChoices(), {'payee:corner shop': 'groceries', 'txn:txn:9': 'bills'});
    await store.chooseCategory('payee:corner shop', null);
    expect(await store.categoryChoices(), {'txn:txn:9': 'bills'});
  });

  group('schema version 4', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('manual_test');
      path = '${dir.path}/ledger.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a version-3 ledger upgrades in place: data kept, entries and choices work', () async {
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final o = reading(amount: 1000);
      await s.record(message('sms:1', o), o);
      final id = (await s.observation('sms:1'))!.txnId!;
      await s.saveSplit(id, method: SplitMethod.equal, yourMinor: 500, shares: const [ShareInput('Asha', 500)]);
      await s.close();
      final raw = sqlite3.open(path);
      for (final t in ['manual_entries', 'category_choices']) {
        raw.execute('DROP TABLE $t');
      }
      raw.execute('PRAGMA user_version = 3');
      const tables = ['observations', 'accounts', 'txns', 'evidence', 'upcoming', 'user_decisions', 'people', 'splits'];
      final before = {
        for (final t in tables) t: raw.select('SELECT * FROM "$t" ORDER BY 1').map((r) => r.values.toString()).toList(),
      };
      raw.close();

      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect(await s.categoryChoices(), isEmpty);
      await s.chooseCategory('payee:asha', 'food');
      await s.close();
      final after = sqlite3.open(path);
      expect(after.select('PRAGMA user_version').single.values.single, 4);
      for (final t in tables) {
        expect(
          after.select('SELECT * FROM "$t" ORDER BY 1').map((r) => r.values.toString()).toList(),
          before[t],
          reason: t,
        );
      }
      after.close();
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final saved = await s.addManual(input());
      expect(saved.decision, const NewTxn());
      await s.close();
    });

    test('a 3 → 4 upgrade cut short (entries made, version still 3) completes on the next open', () async {
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await s.addManual(input());
      await s.close();
      final raw = sqlite3.open(path);
      raw.execute('DROP TABLE category_choices');
      raw.execute('PRAGMA user_version = 3');
      raw.close();
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect((await s.manualEntry(1))!.payee, 'Corner shop');
      await s.chooseCategory('payee:corner shop', 'food');
      await s.close();
    });
  });

  test('migrations 3 → 4, 2 → 4 and 1 → 4 give exactly the version-4 schema', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    for (final from in [1, 2, 3]) {
      final schema = await verifier.schemaAt(from);
      final db = LedgerDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 4);
      await db.close();
    }
  });
}
