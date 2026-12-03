// All messages and observations in this file are synthetic test data, not real messages.
import 'package:drift/native.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';
import 'package:test/test.dart' hide Skip;

import 'ledger_store_test.dart' show message, reading, t0;

void main() {
  late LedgerStore store;
  setUp(() => store = LedgerStore.open(NativeDatabase.memory()));
  tearDown(() => store.close());
  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
  DateTime h(int hours) => t0.add(Duration(hours: hours));

  group('postedBetween', () {
    test('posted only, newest first, in [since, until), with account and readers', () async {
      await rec('sms:1', reading(parser: genericParserId, reference: 'R1', at: h(0)));
      // A second message about the same payment: one transaction, two readers.
      await rec('sms:2', reading(parser: 'ai:g', reference: 'R1', at: h(0)));
      await rec('sms:3', reading(amount: 900, direction: Direction.credit, account: null, at: h(5)));
      await rec('sms:4', reading(amount: 700, at: h(10)));
      await rec('sms:5', reading(kind: ObservationKind.failed, amount: 300, at: h(6)));

      final all = await store.postedBetween();
      expect([for (final p in all) p.txn.amountMinor], [700, 900, 50000]);
      final first = all.last;
      expect(first.readers, ['ai:g', genericParserId]);
      expect(first.account?.mask, '1234');
      expect(first.account?.institutionId, 'hdfc');
      expect(all[1].account, isNull);
      expect(all[1].txn.direction, Direction.credit);

      // The boundaries: since counts, until does not.
      final window = await store.postedBetween(since: h(5), until: h(10));
      expect([for (final p in window) p.txn.amountMinor], [900]);
    });

    test('a voided transaction is not listed; a removed reader is not either', () async {
      await rec('sms:1', reading(amount: 100, at: h(0)));
      // The same message re-read as a failed payment: its txn has no live evidence.
      await rec('sms:1', reading(amount: 100, at: h(0), kind: ObservationKind.failed));
      expect(await store.postedBetween(), isEmpty);
      expect((await store.txns()).single.state, TxnState.void_);
    });
  });

  test('inReview: review items in the tracked range, newest first', () async {
    await rec('sms:1', reading(reference: 'R1', at: h(0)));
    await rec('sms:2', reading(reference: 'R1', amount: 7, at: h(2)));
    await rec('sms:3', reading(reference: 'R1', amount: 8, at: h(4)));
    final all = await store.inReview();
    expect([for (final r in all) r.messageId], ['sms:3', 'sms:2']);
    expect(all.first.reason, reviewSameReferenceConflict);
    expect(all.first.candidateTxnIds, hasLength(1));
    expect(all.first.observation.amountMinor, 8);
    expect([for (final r in await store.inReview(since: h(3))) r.messageId], ['sms:3']);
  });

  test('upcoming since a date, newest first', () async {
    await rec('sms:1', reading(kind: ObservationKind.upcoming, amount: 100, at: h(0)));
    await rec('sms:2', reading(kind: ObservationKind.upcoming, amount: 200, at: h(3)));
    expect([for (final u in await store.upcoming()) u.amountMinor], unorderedEquals([100, 200]));
    expect([for (final u in await store.upcoming(since: h(1))) u.amountMinor], [200]);
    expect([for (final u in await store.upcoming(since: h(-1))) u.amountMinor], [200, 100]);
  });
}
