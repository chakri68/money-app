// All observations in this file are synthetic test data, not real messages.
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:test/test.dart' hide Skip;

final t0 = DateTime.utc(2026, 11, 20, 10);

Observation reading({
  ObservationStatus status = ObservationStatus.parsed,
  ObservationKind kind = ObservationKind.transaction,
  String parser = 'rule:r1',
  int? amount = 50000,
  Direction? direction = Direction.debit,
  String? account = '1234',
  String? reference,
  String? counterparty = 'shop@upi',
  DateTime? at,
  String? institution = 'hdfc',
  MessageSource source = MessageSource.sms,
}) => Observation(
  status: status,
  parser: parser,
  kind: kind,
  amountMinor: amount,
  direction: direction,
  accountLast4: account,
  reference: reference,
  counterparty: counterparty,
  occurredAt: at ?? t0,
  institutionId: institution,
  source: source,
);

Decision rec(MemoryLedger l, String id, Observation o) => l.record(id, o, reader: o.parser);

void main() {
  test('isTrustedReader: rules and the model, not the generic parser', () {
    expect(isTrustedReader('rule:abc'), isTrue);
    expect(isTrustedReader('ai:gemma'), isTrue);
    expect(isTrustedReader(genericParserId), isFalse);
  });

  test('upcoming never posts', () {
    final l = MemoryLedger();
    final d = rec(l, 'sms:1', reading(kind: ObservationKind.upcoming));
    expect(d, isA<Upcoming>());
    expect(l.posted, isEmpty);
    expect(l.upcoming.single.messageId, 'sms:1');
    expect(l.upcoming.single.amountMinor, 50000);

    // A held reading (needsReview + upcoming) may be a real payment: no upcoming item, never posted.
    final legacy = Observation.fromJson({
      'status': 'needsReview',
      'parser': 'ai:g',
      'amountMinor': 600000,
      'direction': 'debit',
      'reason': 'not a completed transaction (upcoming)',
    });
    expect(rec(l, 'sms:2', legacy), isA<Skip>());
    expect(l.posted, isEmpty);
    expect(l.upcoming, hasLength(1));
  });

  test('failed and ignored never post', () {
    final l = MemoryLedger();
    expect(rec(l, 'sms:1', reading(kind: ObservationKind.failed)), isA<Skip>());
    expect(rec(l, 'sms:2', reading(kind: ObservationKind.reversal)), isA<Skip>());
    expect(rec(l, 'sms:3', reading(status: ObservationStatus.ignored, kind: ObservationKind.balance)), isA<Skip>());
    expect(rec(l, 'sms:4', reading(status: ObservationStatus.needsReview)), isA<Skip>());
    // Defensive: a parsed transaction without amount or direction cannot post.
    expect(rec(l, 'sms:5', reading(amount: null)), isA<Skip>());
    expect(rec(l, 'sms:6', reading(direction: null)), isA<Skip>());
    expect(l.posted, isEmpty);
    expect(l.evidence, isEmpty);
  });

  test('same reference attaches', () {
    final l = MemoryLedger();
    expect(rec(l, 'sms:1', reading(reference: 'UTR123')), isA<NewTxn>());
    final id = l.posted.single.id;
    final d = rec(l, 'sms:2', reading(reference: ' utr123 ', at: t0.add(const Duration(hours: 1))));
    expect(d, Attach(id));
    expect(l.posted, hasLength(1));
    expect(l.liveEvidenceOf(id).map((e) => e.messageId), unorderedEquals(['sms:1', 'sms:2']));
  });

  test('same reference from another institution does not attach', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading(reference: 'R9'));
    expect(rec(l, 'sms:2', reading(reference: 'R9', institution: 'icici')), isA<NewTxn>());
    // Unknown institution is compatible.
    expect(rec(l, 'sms:3', reading(reference: 'R9', institution: null)), isA<Review>());
  });

  test('same reference different amount → review', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading(reference: 'UTR123'));
    final id = l.posted.single.id;
    final d = rec(l, 'sms:2', reading(reference: 'UTR123', amount: 70000));
    expect(d, isA<Review>().having((r) => r.candidateTxnIds, 'candidates', [id]));
    expect(l.posted, hasLength(1));
    expect(l.reviews.keys, ['sms:2']);
    expect(l.evidence, hasLength(1));

    final dir = rec(l, 'sms:3', reading(reference: 'UTR123', direction: Direction.credit));
    expect(dir, isA<Review>());
  });

  test('two same-amount sms are two payments', () {
    final l = MemoryLedger();
    expect(rec(l, 'sms:1', reading()), isA<NewTxn>());
    expect(rec(l, 'sms:2', reading(at: t0.add(const Duration(minutes: 3)))), isA<NewTxn>());
    expect(l.posted, hasLength(2));
  });

  test('sms and email within 30 min attach', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading());
    final id = l.posted.single.id;
    final email = reading(
      source: MessageSource.email,
      parser: 'ai:g',
      at: t0.add(const Duration(minutes: 25)),
      counterparty: 'Shop Pvt Ltd',
    );
    expect(rec(l, 'email:1', email), Attach(id));
    expect(l.posted, hasLength(1));
    expect(l.posted.single.verified, isTrue);
  });

  test('email with unknown account still attaches; a different card does not', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading());
    final id = l.posted.single.id;
    final near = t0.add(const Duration(minutes: 5));
    expect(rec(l, 'email:1', reading(source: MessageSource.email, account: null, at: near)), Attach(id));
    final l2 = MemoryLedger();
    rec(l2, 'sms:1', reading());
    expect(rec(l2, 'email:1', reading(source: MessageSource.email, account: '9999', at: near)), isA<NewTxn>());
  });

  test('a txn that has an sms takes no second sms, even near its email', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading());
    rec(l, 'email:1', reading(source: MessageSource.email, at: t0.add(const Duration(minutes: 20))));
    final d = rec(l, 'sms:2', reading(at: t0.add(const Duration(minutes: 40))));
    expect(d, isA<NewTxn>());
    expect(l.posted, hasLength(2));
  });

  test('sms and email 2 h apart → new txn', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading());
    final d = rec(l, 'email:1', reading(source: MessageSource.email, at: t0.add(const Duration(hours: 2))));
    expect(d, isA<NewTxn>());
    expect(l.posted, hasLength(2));
  });

  test('statement matches within 3 days', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading());
    final id = l.posted.single.id;
    final st = reading(source: MessageSource.statement, at: DateTime.utc(2026, 11, 22));
    expect(rec(l, 'statement:1', st), Attach(id));
    final far = reading(source: MessageSource.statement, at: DateTime.utc(2026, 11, 25), reference: null);
    expect(rec(l, 'statement:2', far), isA<NewTxn>());
  });

  test('two candidates → review', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading());
    rec(l, 'sms:2', reading(at: t0.add(const Duration(minutes: 10))));
    final ids = l.posted.map((t) => t.id).toList()..sort();
    final d = rec(l, 'email:1', reading(source: MessageSource.email, at: t0.add(const Duration(minutes: 5))));
    expect(d, isA<Review>().having((r) => r.candidateTxnIds, 'candidates', ids));
    expect(l.posted, hasLength(2));
    expect(l.reviews['email:1'], d);
  });

  test('a message without a time cannot window-match', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading());
    final o = Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:g',
      amountMinor: 50000,
      direction: Direction.debit,
      accountLast4: '1234',
      institutionId: 'hdfc',
      source: MessageSource.email,
    );
    expect(rec(l, 'email:1', o), isA<NewTxn>());
  });

  test('reread keeps the transaction id', () {
    final l = MemoryLedger();
    final generic = reading(parser: genericParserId, counterparty: 'SHOP');
    expect(rec(l, 'sms:1', generic), isA<NewTxn>());
    final id = l.posted.single.id;
    expect(l.posted.single.verified, isFalse);

    final ai = reading(parser: 'ai:gemma', counterparty: 'shop@upi', reference: 'UTR5');
    expect(rec(l, 'sms:1', ai), KeepAndRefresh(id));
    expect(l.posted, hasLength(1));
    final txn = l.posted.single;
    expect(txn.id, id);
    expect(txn.verified, isTrue);
    expect(txn.counterparty, 'shop@upi');
    expect(txn.reference, 'UTR5');
    expect(l.evidence, hasLength(1));
    expect(l.liveEvidenceFor('sms:1')!.reader, 'ai:gemma');
  });

  test('a reference found on re-read merges a re-sent sms (both orders)', () {
    final later = t0.add(const Duration(hours: 1));
    Observation generic({DateTime? at}) => reading(parser: genericParserId, at: at);
    Observation ai({DateTime? at}) => reading(parser: 'ai:g', reference: 'UTR123456789', at: at);

    final l = MemoryLedger();
    expect(rec(l, 'sms:1', generic()), isA<NewTxn>());
    expect(rec(l, 'sms:2', generic(at: later)), isA<NewTxn>());
    final first = l.posted.first.id;
    final second = l.posted.last.id;
    expect(rec(l, 'sms:1', ai()), KeepAndRefresh(first));
    expect(rec(l, 'sms:2', ai(at: later)), Detach(second, Attach(first)));
    expect(l.posted.single.id, first);
    expect(l.txn(second)!.state, TxnState.void_);

    final m = MemoryLedger();
    expect(rec(m, 'sms:1', ai()), isA<NewTxn>());
    expect(rec(m, 'sms:2', ai(at: later)), isA<Attach>());
    expect(m.posted, hasLength(1));
  });

  test('reread with a different amount detaches and voids', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading(parser: genericParserId));
    final old = l.posted.single.id;
    final d = rec(l, 'sms:1', reading(parser: 'ai:gemma', amount: 5000));
    expect(d, isA<Detach>().having((x) => x.txnId, 'txnId', old).having((x) => x.next, 'next', isA<NewTxn>()));
    expect(l.txn(old)!.state, TxnState.void_);
    expect(l.posted.single.id, isNot(old));
    expect(l.posted.single.amountMinor, 5000);
    expect(l.evidence.where((e) => e.removedAt == null), hasLength(1));
  });

  test('reread as upcoming detaches into an upcoming item', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading(parser: genericParserId));
    final old = l.posted.single.id;
    final d = rec(l, 'sms:1', reading(parser: 'ai:g', kind: ObservationKind.upcoming));
    expect(d, Detach(old, const Upcoming()));
    expect(l.posted, isEmpty);
    expect(l.upcoming.single.messageId, 'sms:1');
    // Read again as a transaction: the upcoming item goes away.
    rec(l, 'sms:1', reading(parser: 'ai:g'));
    expect(l.upcoming, isEmpty);
    expect(l.posted, hasLength(1));
  });

  test('detaching one of two messages keeps the transaction', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading(reference: 'R1'));
    final id = l.posted.single.id;
    rec(l, 'email:1', reading(source: MessageSource.email, at: t0.add(const Duration(minutes: 2))));
    final d = rec(l, 'email:1', reading(source: MessageSource.email, amount: 1, at: t0));
    expect(d, Detach(id, const NewTxn()));
    expect(l.txn(id)!.state, TxnState.posted);
    expect(l.posted, hasLength(2));
  });

  test('replay is idempotent', () {
    final l = MemoryLedger();
    final o = reading(reference: 'R1');
    rec(l, 'sms:1', o);
    expect(rec(l, 'sms:1', o), const Skip());
    expect(rec(l, 'sms:1', reading(reference: 'R1')), const Skip());
    expect(l.posted, hasLength(1));
    expect(l.evidence, hasLength(1));
  });

  test('a review is decided again on the next record', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading(reference: 'R1'));
    rec(l, 'sms:2', reading(reference: 'R1', amount: 1));
    expect(l.reviews.keys, ['sms:2']);
    expect(rec(l, 'sms:2', reading(reference: 'R2', amount: 1)), isA<NewTxn>());
    expect(l.reviews, isEmpty);
  });

  test('txn fields come from the most trusted evidence', () {
    final l = MemoryLedger();
    rec(l, 'email:1', reading(source: MessageSource.email, parser: genericParserId, counterparty: 'GENERIC'));
    final id = l.posted.single.id;
    rec(l, 'sms:1', reading(parser: 'rule:x', counterparty: 'ruled', at: t0.add(const Duration(minutes: 1))));
    final txn = l.txn(id)!;
    expect(txn.counterparty, 'ruled');
    expect(txn.occurredAt, t0.add(const Duration(minutes: 1)));
    expect(txn.verified, isTrue);
  });

  test('different institutions with the same mask are different accounts', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', reading(institution: 'hdfc'));
    rec(l, 'sms:2', reading(institution: 'icici', at: t0.add(const Duration(days: 1))));
    rec(l, 'sms:3', reading(institution: 'hdfc', at: t0.add(const Duration(days: 2))));
    expect(l.accounts, hasLength(2));
    final ids = l.posted.map((t) => t.accountId).toList();
    expect(ids[0], isNot(ids[1]));
    expect(ids[0], ids[2]);
    expect(l.account(ids[0]!)!.institutionId, 'hdfc');
    expect(l.account(ids[1]!)!.mask, '1234');
  });

  test('re-recording an unchanged reading with a nested card payment is a Skip (T11 review M1)', () {
    final l = MemoryLedger();
    final paid = reading().withContext(cardPayment: const CardPayment(card: '2391'));
    rec(l, 'sms:1', paid);
    expect(rec(l, 'sms:1', reading().withContext(cardPayment: const CardPayment(card: '2391'))), const Skip());
  });
}
