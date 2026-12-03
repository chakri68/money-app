// All messages, readings and names in this file are synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_domain/money_domain.dart' show InvalidSplit, splitEqually;
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;

class _Api extends CaptureApi {
  final kv = <String, String>{Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 12))!};

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => const [];

  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true);

  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in kv.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  @override
  Future<void> aiPut(String key, String json) async => kv[key] = json;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late LedgerMoneySource source;
  late int told;

  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
  Future<String> txnOf(String id) async => (await store.observation(id))!.txnId!;

  setUp(() async {
    store = LedgerStore.open(NativeDatabase.memory());
    await rec('sms:1', reading(amount: 90001, at: DateTime(2026, 12, 14, 20), payee: 'Dinner Place'));
    await rec('sms:2', reading(amount: 50000, at: DateTime(2026, 12, 12, 9), payee: 'Cab Co'));
    await rec(
      'sms:3',
      reading(amount: 120000, at: DateTime(2026, 12, 10, 18), payee: 'Shared Rent', direction: Direction.credit),
    );
    // Before the Track-from date (1 Dec): not listed in Activity.
    await rec('sms:4', reading(amount: 30000, at: DateTime(2026, 11, 20, 13), payee: 'Old Cafe'));
    source = LedgerMoneySource(_Api(), now: () => now, ledger: store);
    told = 0;
    source.addListener(() => told++);
  });
  tearDown(() => store.close());

  test('a split saved from the app is stored, shown on the payment, and in balances', () async {
    final dinner = await txnOf('sms:1');
    final parts = splitEqually(90001, 2);
    await source.saveSplit(
      dinner,
      TxnSplit(
        totalMinor: 90001,
        method: SplitMethod.equal,
        yourMinor: parts.yourMinor,
        shares: [SplitShare('Asha', parts.othersMinor[0]), SplitShare('Ravi', parts.othersMinor[1])],
      ),
    );
    expect(told, 1);
    final s = await source.load();
    final t = s.txns.firstWhere((t) => t.id == dinner);
    expect(t.splitWith, ['Asha', 'Ravi']);
    expect(t.split!.yourMinor, 30001, reason: 'the remainder paisa is yours');
    expect(t.split!.shares.map((x) => x.amountMinor), [30000, 30000]);
    expect(s.knownPeople, ['Asha', 'Ravi']);
    expect({for (final p in s.people) p.name: p.amountMinor}, {'Asha': 30000, 'Ravi': 30000});
    expect(owedToYou(s.people), 60000);
    // Spend still counts the full payment (a split is a receivable).
    expect(s.spentMinor, 90001 + 50000);
  });

  test('a split that does not add up is refused and nothing is stored', () async {
    final dinner = await txnOf('sms:1');
    await expectLater(
      source.saveSplit(
        dinner,
        const TxnSplit(totalMinor: 90001, method: SplitMethod.amounts, yourMinor: 1, shares: [SplitShare('Asha', 1)]),
      ),
      throwsA(isA<InvalidSplit>()),
    );
    expect(await store.splits(), isEmpty);
    expect(told, 0);
  });

  test('settle, undo, edit and delete', () async {
    final cab = await txnOf('sms:2');
    await source.saveSplit(
      cab,
      const TxnSplit(
        totalMinor: 50000,
        method: SplitMethod.amounts,
        yourMinor: 20000,
        shares: [SplitShare('Asha', 30000)],
      ),
    );
    await source.settleShare(cab, 'asha', settled: true);
    var s = await source.load();
    expect(s.people.single.amountMinor, 0);
    expect(s.people.single.payments.single.settled, isTrue);
    await source.settleShare(cab, 'Asha', settled: false);
    s = await source.load();
    expect(s.people.single.amountMinor, 30000);

    await source.saveSplit(
      cab,
      const TxnSplit(
        totalMinor: 50000,
        method: SplitMethod.shares,
        yourMinor: 25000,
        yourWeight: 1,
        shares: [SplitShare('Asha', 25000, weight: 1)],
      ),
    );
    s = await source.load();
    expect(s.txns.firstWhere((t) => t.id == cab).split!.method, SplitMethod.shares);
    await source.deleteSplit(cab);
    s = await source.load();
    expect(s.txns.firstWhere((t) => t.id == cab).split, isNull);
    expect(s.people, isEmpty);
    expect(s.knownPeople, ['Asha'], reason: 'people stay remembered');
    expect(told, 5);
  });

  test('a split of money received is owed by you', () async {
    final rent = await txnOf('sms:3');
    await source.saveSplit(
      rent,
      const TxnSplit(
        totalMinor: 120000,
        method: SplitMethod.equal,
        yourMinor: 60000,
        shares: [SplitShare('Kabir', 60000)],
      ),
    );
    final s = await source.load();
    expect(s.people.single.amountMinor, -60000);
    expect(owedToYou(s.people), 0);
  });

  test(
    'splits survive re-reads; a voided payment keeps its split, orphaned; an untracked one is still listed',
    () async {
      final dinner = await txnOf('sms:1');
      final old = await txnOf('sms:4');
      for (final id in [dinner, old]) {
        await source.saveSplit(
          id,
          TxnSplit(
            totalMinor: id == dinner ? 90001 : 30000,
            method: SplitMethod.equal,
            yourMinor: id == dinner ? 45001 : 15000,
            shares: [SplitShare('Asha', id == dinner ? 45000 : 15000)],
          ),
        );
      }
      // The model re-reads the message: same transaction, split kept.
      await rec('sms:1', reading(amount: 90001, at: DateTime(2026, 12, 14, 20), payee: 'Dinner Place', parser: 'ai:g'));
      var s = await source.load();
      expect(s.txns.firstWhere((t) => t.id == dinner).splitWith, ['Asha']);

      // It turns out to be a failed payment: voided, the split stays, orphaned.
      await rec(
        'sms:1',
        reading(amount: 90001, at: DateTime(2026, 12, 14, 20), payee: 'Dinner Place', kind: ObservationKind.failed),
      );
      expect((await store.txn(dinner))!.state, TxnState.void_);
      s = await source.load();
      expect(s.txns.where((t) => t.id == dinner), isEmpty);
      final asha = s.people.single;
      // Listed until the user deletes it, but not counted (no money moved, or
      // the payment is recorded again under a new id); the untracked one is.
      expect(asha.amountMinor, 15000);
      expect(owedToYou(s.people), 15000);
      final gone = asha.payments.firstWhere((p) => p.payment.txnId == dinner).payment;
      expect(gone.orphaned, isTrue);
      expect(gone.title, 'Dinner Place');
      final untracked = asha.payments.firstWhere((p) => p.payment.txnId == old).payment;
      expect(untracked.orphaned, isFalse);
      expect(untracked.title, 'Old Cafe');

      await source.deleteSplit(dinner);
      s = await source.load();
      expect(s.people.single.payments.map((p) => p.payment.txnId), [old]);
    },
  );

  test('a re-read that changes the amount posts a new payment: the old split stays, orphaned', () async {
    final cab = await txnOf('sms:2');
    await source.saveSplit(
      cab,
      const TxnSplit(
        totalMinor: 50000,
        method: SplitMethod.equal,
        yourMinor: 25000,
        shares: [SplitShare('Asha', 25000)],
      ),
    );
    await rec('sms:2', reading(amount: 52000, at: DateTime(2026, 12, 12, 9), payee: 'Cab Co', parser: 'ai:g'));
    final now2 = await txnOf('sms:2');
    expect(now2, isNot(cab));
    final s = await source.load();
    expect(s.txns.firstWhere((t) => t.id == now2).split, isNull);
    final p = s.people.single.payments.single.payment;
    expect((p.txnId, p.orphaned, p.split.totalMinor), (cab, true, 50000));
    expect(s.people.single.amountMinor, 0, reason: 'a re-split of the new payment must not count twice');
  });

  test('a split whose payment amount differs is flagged as changed', () {
    const split = TxnSplit(totalMinor: 50000, method: SplitMethod.equal, yourMinor: 25000, shares: []);
    expect(const SplitPayment(txnId: 't', title: 'x', split: split, amountMinor: 52000).changed, isTrue);
    expect(const SplitPayment(txnId: 't', title: 'x', split: split, amountMinor: 50000).changed, isFalse);
    expect(const SplitPayment(txnId: 't', title: 'x', split: split, orphaned: true).changed, isFalse);
  });
}
