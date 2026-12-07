// F4h: the owner's word on moves between their accounts, and cash
// withdrawals on posted payments. Synthetic data only.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';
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
}
