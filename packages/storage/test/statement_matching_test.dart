// F4c through the store: statement rows recorded with `LedgerStore.record`
// get the same decisions as in `MemoryLedger` with no storage change (the
// statement tables and account links are F4d). Synthetic data only.
import 'package:drift/native.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';
import 'package:test/test.dart' hide Skip;

SourceMessage _msg(String id, MessageSource source, DateTime at, {String? institution = 'acme'}) => SourceMessage(
  id: id,
  source: source,
  sender: 'synthetic',
  senderKey: 'synthetic',
  institutionId: institution,
  sentAt: at,
  receivedAt: at,
  body: '',
);

Observation _reading(String parser, {int amount = 50000, String account = '2222'}) => Observation(
  status: ObservationStatus.parsed,
  parser: parser,
  amountMinor: amount,
  direction: Direction.debit,
  accountLast4: account,
  counterparty: 'acmestore@okbank',
);

void main() {
  late LedgerStore store;
  setUp(() => store = LedgerStore.open(NativeDatabase.memory()));
  tearDown(() => store.close());

  final day = DateTime(2026, 12, 5, 12);

  test('a checked row attaches to the SMS and verifies it; the same row again is a Skip', () async {
    await store.record(_msg('sms:1', MessageSource.sms, DateTime(2026, 12, 5, 9)), _reading(genericParserId));
    final id = (await store.posted()).single.id;
    expect((await store.posted()).single.verified, isFalse);
    final row = _msg('stmt:a', MessageSource.statement, day);
    expect(await store.record(row, _reading('statement:f1')), Attach(id));
    expect((await store.posted()).single.verified, isTrue);
    expect((await store.posted()).single.occurredAt, DateTime(2026, 12, 5, 9).toUtc());
    expect(await store.record(row, _reading('statement:f1')), const Skip());
  });

  test('identical rows pair with identical SMS in order', () async {
    await store.record(_msg('sms:1', MessageSource.sms, DateTime(2026, 12, 5, 9)), _reading('ai:g'));
    await store.record(_msg('sms:2', MessageSource.sms, DateTime(2026, 12, 5, 18)), _reading('ai:g'));
    expect(await store.record(_msg('stmt:a', MessageSource.statement, day), _reading('statement:f1')), isA<Attach>());
    expect(await store.record(_msg('stmt:b', MessageSource.statement, day), _reading('statement:f1')), isA<Attach>());
    expect(await store.posted(), hasLength(2));
    expect(await store.reviews(), isEmpty);
  });

  test('another account of the bank: Review, then Same as; undo of the import unlinks the row', () async {
    await store.record(_msg('sms:1', MessageSource.sms, DateTime(2026, 12, 5, 19)), _reading('ai:g', account: '1111'));
    final card = (await store.posted()).single.id;
    final row = _msg('stmt:a', MessageSource.statement, day);
    expect(await store.record(row, _reading('statement:f1')), Review([card], reviewOtherAccount));
    expect(await store.settle('stmt:a', SameAs(card)), Attach(card));
    expect(await store.posted(), hasLength(1));

    final withdrawn = withdrawnStatementReading(_reading('statement:f1').withMessage(row));
    expect(await store.record(row, withdrawn), Detach(card, const Skip()));
    expect(await store.posted(), hasLength(1), reason: 'the SMS still backs it');
  });

  test('a match-only row with no match waits in Review', () async {
    final row = _msg('stmt:a', MessageSource.statement, day);
    expect(await store.record(row, _reading('statement-unchecked:f1')), const Review([], reviewNotOnAnyMessage));
    expect(await store.posted(), isEmpty);
    expect((await store.reviews()).keys, ['stmt:a']);
  });
}
