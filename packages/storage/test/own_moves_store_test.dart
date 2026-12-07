// F4h: the owner's word on moves between their accounts, and cash
// withdrawals on posted payments. Synthetic data only.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show NotPayment;
import 'package:test/test.dart' hide Skip;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  setUp(() => store = LedgerStore.open(NativeDatabase.memory(), clock: () => DateTime(2026, 12, 7)));
  tearDown(() => store.close());

  test('a decision is saved, replaced and forgotten', () async {
    await store.decideOwnMove('txn:1', 'txn:2', paired: true);
    await store.decideOwnMove('txn:3', 'txn:4', paired: false);
    await store.decideOwnMove('txn:1', 'txn:2', paired: false);
    expect([for (final d in await store.ownMoveDecisions()) (d.debitTxnId, d.creditTxnId, d.paired)], unorderedEquals([
      ('txn:3', 'txn:4', false),
      ('txn:1', 'txn:2', false),
    ]));
    await store.forgetOwnMove('txn:1', 'txn:2');
    expect(await store.ownMoveDecisions(), hasLength(1));
  });

  test('a cash withdrawal reading marks its posted payment', () async {
    final at = DateTime(2026, 12, 5, 9);
    final m = SourceMessage(id: 'sms:1', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: 'acme', sentAt: at, receivedAt: at, body: 'Rs.2,000.00 withdrawn at ATM SAMPLE CITY from A/c XX2222');
    await store.record(m, const Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 200000, direction: Direction.debit, accountLast4: '2222'));
    final p = (await store.postedBetween()).single;
    expect(p.cashWithdrawal, isTrue);
  });

  test('M2: the owner\'s word follows a payment re-posted under a new id', () async {
    final at = DateTime(2026, 12, 5, 9);
    SourceMessage m(String id) => SourceMessage(id: id, source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: 'acme', sentAt: at, receivedAt: at, body: '');
    await store.record(m('sms:a'), const Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 500000, direction: Direction.debit, accountLast4: '2222'));
    await store.record(m('sms:b'), const Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 500000, direction: Direction.credit, accountLast4: '3333'));
    final ids = {for (final p in await store.postedBetween()) p.txn.direction: p.txn.id};
    await store.decideOwnMove(ids[Direction.debit]!, ids[Direction.credit]!, paired: false);
    // "Not a payment", then Undo: the debit is posted again under a new id.
    await store.settle('sms:a', const NotPayment());
    await store.settle('sms:a', null);
    final again = (await store.postedBetween()).singleWhere((p) => p.txn.direction == Direction.debit).txn.id;
    expect(again, isNot(ids[Direction.debit]));
    final d = (await store.ownMoveDecisions()).single;
    expect((d.debitTxnId, d.creditTxnId, d.paired), (again, ids[Direction.credit], false));
  });
}
