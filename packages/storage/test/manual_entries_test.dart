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
import 'groups_test.dart' show undoSchema9, v8Splits;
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
    // The note is the payment's (F5): none waits on the entry.
    expect(await store.paymentNote(saved.txnId!), 'Synthetic note');
    expect(saved.entry.note, isNull);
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

  test('payment category choices: set, replace, forget; payee keys are refused (payee memory)', () async {
    await store.chooseCategory('txn:txn:9', 'food');
    await store.chooseCategory('txn:txn:9', 'bills');
    await store.chooseCategory('manual:3', 'food');
    expect(await store.categoryChoices(), {'txn:txn:9': 'bills', 'manual:3': 'food'});
    await store.chooseCategory('txn:txn:9', null);
    expect(await store.categoryChoices(), {'manual:3': 'food'});
    expect(() => store.chooseCategory('payee:debit:corner shop', 'food'), throwsArgumentError);
  });

  test('two ₹200 payments: an entry with no account and an unrelated SMS stay two (review, Not the same)', () async {
    final saved = await store.addManual(input(amount: 20000, account: null));
    final o = reading(amount: 20000, at: t0.add(const Duration(hours: 8)));
    expect(await store.record(message('sms:1', o), o), Review([saved.txnId!], reviewMaybeEnteredByHand));
    expect(await store.posted(), hasLength(1));
    expect((await store.inReview()).single.messageId, 'sms:1');
    await store.settle('sms:1', const ItsPayment());
    expect(await store.posted(), hasLength(2));
    // A re-read keeps them apart.
    await store.record(message('sms:1', o), o);
    expect(await store.posted(), hasLength(2));
  });

  test('"Not the same payment" on an automatic merge, stored as the entry\'s decision', () async {
    await sms('sms:0', amount: 100);
    final saved = await store.addManual(input(account: card));
    final id = await sms('sms:1');
    expect(id, saved.txnId);
    await store.settle(saved.entry.messageId, const ItsPayment());
    final own = (await store.observation(saved.entry.messageId))!.txnId!;
    expect(own, isNot(id));
    expect((await store.manualEntry(saved.entry.id))!.txnId, own);
    expect((await store.postedBetween()).firstWhere((p) => p.txn.id == own).byHandOnly, isTrue);
    final o = reading();
    await store.record(message('sms:1', o), o);
    expect((await store.posted()).where((t) => t.amountMinor == 50000), hasLength(2));
  });

  test(
    'Same as, then "Not the same payment": the SMS keeps its payment on its next read; Undo restores both',
    () async {
      final saved = await store.addManual(input(amount: 20000, account: null));
      final t = saved.txnId!;
      final o = reading(amount: 20000, at: t0.add(const Duration(hours: 2)));
      await store.record(message('sms:1', o), o);
      await store.settle('sms:1', SameAs(t));
      expect(await store.posted(), hasLength(1));
      final converted = await store.separateManual(saved.entry.id);
      expect(converted, ['sms:1']);
      expect(await store.userDecision('sms:1'), const ItsPayment());
      expect(await store.posted(), hasLength(2));
      // The model reads it again.
      final again = reading(amount: 20000, at: t0.add(const Duration(hours: 2)), parser: 'ai:g');
      await store.record(message('sms:1', again), again);
      expect((await store.txn(t))!.state, TxnState.posted);
      expect((await store.observation('sms:1'))!.txnId, t);
      expect(await store.inReview(), isEmpty);
      expect(await store.posted(), hasLength(2));
      // Undo: one payment again, the SMS "Same as" it.
      await store.rejoinManual(saved.entry.id, t, messages: converted);
      expect(await store.posted(), hasLength(1));
      expect((await store.observation(saved.entry.messageId))!.txnId, t);
      expect(await store.userDecision('sms:1'), SameAs(t));
      await store.record(message('sms:1', again), again);
      expect(await store.posted(), hasLength(1));
      expect(await store.inReview(), isEmpty);
    },
  );

  test('Same as an SMS payment, then the SMS reads another amount: not counted twice, the entry asks again', () async {
    final t1 = await sms('sms:1');
    final cash = await store.addManual(input(amount: 50000, payee: 'Other shop')); // unrelated
    final saved = await store.addManual(input(account: null));
    expect(saved.decision, Review([t1], reviewLooksRecorded));
    expect(await store.settle(saved.entry.messageId, SameAs(t1)), Attach(t1));
    expect(await store.posted(), hasLength(2));

    // A re-read gives the SMS another checked amount: it leaves T1.
    final again = reading(amount: 60000);
    await store.record(message('sms:1', again), again);
    final t3 = (await store.observation('sms:1'))!.txnId!;
    expect(t3, isNot(t1));

    final posted = await store.posted();
    expect({for (final t in posted) t.id}, {cash.txnId, t3}, reason: 'the entry no longer backs T1 on its own');
    expect((await store.txn(t1))!.state, TxnState.void_);
    final r = (await store.inReview()).single;
    expect(r.messageId, saved.entry.messageId);
    expect(r.reason, reviewChosenPaymentDiffers);
    expect((await store.observation(saved.entry.messageId))!.txnId, isNull);
    expect(await store.userDecision(saved.entry.messageId), SameAs(t1), reason: 'the decision stands; it asks again');
  });

  test('an entry merged by the app stays when the SMS leaves its payment', () async {
    await sms('sms:0', amount: 100); // makes the card account known
    final saved = await store.addManual(input(account: card));
    final id = await sms('sms:1', at: t0.add(const Duration(hours: 1)));
    expect(id, saved.txnId);
    final again = reading(amount: 60000, at: t0.add(const Duration(hours: 1)));
    await store.record(message('sms:1', again), again);
    expect((await store.observation(saved.entry.messageId))!.txnId, saved.txnId);
    expect((await store.txn(saved.txnId!))!.state, TxnState.posted);
    expect(await store.inReview(), isEmpty);
  });

  test('"Not the same payment" leaves a "Same as" message in review alone', () async {
    final saved = await store.addManual(input(amount: 20000, account: null));
    final t = saved.txnId!;
    final o = reading(amount: 20000, at: t0.add(const Duration(hours: 2)));
    await store.record(message('sms:1', o), o);
    await store.settle('sms:1', SameAs(t));
    // A re-read with another amount: the SMS waits in review, off the payment.
    final other = reading(amount: 30000, at: t0.add(const Duration(hours: 2)));
    await store.record(message('sms:1', other), other);
    expect((await store.observation('sms:1'))!.txnId, isNull);
    expect((await store.inReview()).single.messageId, 'sms:1');
    expect(await store.separateManual(saved.entry.id), isEmpty);
    expect(await store.userDecision('sms:1'), SameAs(t));
    expect(await store.posted(), hasLength(1));
  });

  test('an entry waiting on a payment that goes away is decided again', () async {
    final id = await sms('sms:1');
    final saved = await store.addManual(input(account: null));
    expect(saved.txnId, isNull);
    final gone = reading(status: ObservationStatus.ignored, kind: ObservationKind.other);
    await store.record(message('sms:1', gone), gone);
    expect((await store.txn(id))!.state, TxnState.void_);
    expect(await store.inReview(), isEmpty);
    final p = (await store.postedBetween()).single;
    expect(p.manual!.id, saved.entry.id);
    expect((await store.manualEntry(saved.entry.id))!.txnId, p.txn.id);
  });

  test('delete, its SMS comes, Undo, Same as: the split follows to the SMS payment', () async {
    final saved = await store.addManual(input(account: null));
    final old = saved.txnId!;
    await store.saveSplit(old, method: SplitMethod.equal, yourMinor: 25000, shares: const [ShareInput('Asha', 25000)]);
    await store.deleteManual(saved.entry.id);
    final id = await sms('sms:1');
    final back = await store.restoreManual(saved.entry.id);
    expect(back.txnId, isNull);
    await store.settle(saved.entry.messageId, SameAs(id));
    expect((await store.split(id))!.shares.single.person.name, 'Asha');
    expect((await store.manualEntry(saved.entry.id))!.txnId, id);
  });

  test('a category picked while entering is stored with it: payee key, or the entry itself', () async {
    final a = await store.addManual(
      ManualInput(
        amountMinor: 100,
        direction: Direction.debit,
        occurredAt: _at,
        payee: 'X',
      ).withCategory('food', const PayeeKey(Direction.debit, 'x', raw: 'x')),
    );
    final b = await store.addManual(
      ManualInput(amountMinor: 200, direction: Direction.debit, occurredAt: _at).withCategory('bills', null),
    );
    expect(a.txnId, isNotNull);
    expect(await store.categoryChoices(), {b.entry.messageId: 'bills'});
    final p = (await store.payeeProfile(const PayeeKey(Direction.debit, 'x')))!;
    expect((p.category, p.categoryAt), ('food', fixedClock));
    expect(p.rawKeys, {'x'});
  });

  test('an edit that now looks like a recorded payment says so', () async {
    final id = await sms('sms:1', amount: 70000);
    final saved = await store.addManual(input());
    final edited = await store.editManual(saved.entry.id, input(amount: 70000, account: null));
    expect(edited.txnId, saved.txnId);
    expect(edited.lookalikes, [id]);
    expect((await store.editManual(saved.entry.id, input(amount: 70000))).lookalikes, isEmpty, reason: 'cash');
  });

  test('hand entries are not counted as linked messages', () async {
    await store.addManual(input());
    await sms('sms:1', amount: 3);
    expect((await store.summary()).linkedMessages, 1);
    expect((await store.summary()).posted, 2);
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
      for (final t in [
        'manual_entries',
        'category_choices',
        'payee_profiles',
        'payee_raw_keys',
        'person_vpas',
        'person_vpa_refusals',
      ]) {
        raw.execute('DROP TABLE $t');
      }
      undoSchema9(raw);
      raw.execute('PRAGMA user_version = 3');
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
      ];
      final before = {
        for (final t in tables) t: raw.select(_rows(t)).map((r) => r.values.toString()).toList(),
      };
      raw.close();

      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect(await s.categoryChoices(), isEmpty);
      await s.chooseCategory('txn:txn:1', 'food');
      await s.close();
      final after = sqlite3.open(path);
      expect(after.select('PRAGMA user_version').single.values.single, ledgerSchemaVersion);
      for (final t in tables) {
        expect(
          after.select(_rows(t)).map((r) => r.values.toString()).toList(),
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
      await s.chooseCategory('manual:1', 'food');
      await s.close();
    });
  });

  test('two engines opening a version-3 ledger at once both upgrade it', () async {
    final dir = Directory.systemTemp.createTempSync('manual_two');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/ledger.db';
    for (var round = 0; round < 5; round++) {
      final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final o = reading(amount: 1000);
      await s.record(message('sms:1', o), o);
      await s.close();
      final raw = sqlite3.open(path);
      for (final t in [
        'manual_entries',
        'category_choices',
        'payee_profiles',
        'payee_raw_keys',
        'person_vpas',
        'person_vpa_refusals',
      ]) {
        raw.execute('DROP TABLE $t');
      }
      undoSchema9(raw);
      raw.execute('PRAGMA user_version = 3');
      raw.close();
      final stores = await Future.wait([
        for (var i = 0; i < 2; i++)
          LedgerStore.openReady(() => NativeDatabase.createInBackground(File(path), setup: _plainForTests)),
      ]);
      await Future.wait([stores[0].addManual(input()), stores[1].chooseCategory('txn:txn:1', 'food')]);
      expect(await stores[1].categoryChoices(), {'txn:txn:1': 'food'}, reason: 'round $round');
      expect((await stores[0].posted()), hasLength(2), reason: 'round $round');
      for (final x in stores) {
        await x.close();
      }
      File(path).deleteSync();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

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

final _at = DateTime.utc(2026, 11, 20, 10);

extension on ManualInput {
  ManualInput withCategory(String category, PayeeKey? key) => ManualInput(
    amountMinor: amountMinor,
    direction: direction,
    occurredAt: occurredAt,
    payee: payee,
    accountId: accountId,
    note: note,
    category: category,
    categoryPayee: key,
  );
}

/// Test-only plaintext connection (production code always passes a key).
void _plainForTests(Database db) {
  db.execute('PRAGMA busy_timeout = 5000');
  db.execute('PRAGMA journal_mode = WAL');
}

/// A table's rows, the columns it had before schema 9 for `splits`.
String _rows(String table) => table == 'splits' ? '$v8Splits ORDER BY 1' : 'SELECT * FROM "$table" ORDER BY 1';
