// All readings in this file are synthetic test data, not real messages.
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:test/test.dart' hide Skip;

import 'decide_test.dart' show reading, rec, t0;

/// A payment of [amount] entered by hand at [at] (default 5 min after t0),
/// from the card ••1234 of `hdfc` unless [cash] or [account] null.
Observation entry({
  int amount = 50000,
  Direction direction = Direction.debit,
  DateTime? at,
  String? payee = 'Corner shop',
  bool cash = false,
  String? account = '1234',
  bool withdrawn = false,
}) => manualReading(
  amountMinor: amount,
  direction: direction,
  at: at ?? t0.add(const Duration(minutes: 5)),
  payee: payee,
  accountLast4: cash ? null : account,
  institutionId: cash ? cashInstitutionId : (account == null ? null : 'hdfc'),
  withdrawn: withdrawn,
);

List<String> liveOf(MemoryLedger l, String txnId) => [for (final e in l.liveEvidenceOf(txnId)) e.messageId];

void main() {
  test('message ids', () {
    expect(manualMessageId(7), 'manual:7');
    expect(manualEntryId('manual:7'), 7);
    expect(manualEntryId('sms:7'), isNull);
    expect(sourceOf('manual:7', entry()), MessageSource.manual);
  });

  test('an entry by hand posts its own transaction, not verified', () {
    final l = MemoryLedger();
    expect(rec(l, 'manual:1', entry()), const NewTxn());
    final t = l.posted.single;
    expect(t.amountMinor, 50000);
    expect(t.counterparty, 'Corner shop');
    expect(t.verified, isFalse);
    expect(l.liveEvidenceFor('manual:1')!.source, MessageSource.manual);
  });

  group('entered first, then the SMS', () {
    test('a single candidate in the window: the SMS attaches (counted once)', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      final id = l.posted.single.id;
      expect(rec(l, 'sms:1', reading(at: t0.add(const Duration(hours: 2)))), Attach(id));
      expect(l.posted, hasLength(1));
      expect(liveOf(l, id), ['manual:1', 'sms:1']);
      // The confirmed format's reading now backs it.
      expect(l.txn(id)!.verified, isTrue);
    });

    test('an entry without an account attaches too; another card does not', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry(account: null));
      expect(rec(l, 'sms:1', reading()), Attach(l.posted.single.id));
      final m = MemoryLedger();
      rec(m, 'manual:1', entry(account: '9999'));
      expect(rec(m, 'sms:1', reading()), const NewTxn());
    });

    test('outside the window: two payments', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      expect(rec(l, 'sms:1', reading(at: t0.add(manualWindow * 2))), const NewTxn());
      expect(l.posted, hasLength(2));
    });

    test('two entries the SMS could be: review', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      rec(l, 'manual:2', entry(at: t0.add(const Duration(minutes: 40))));
      final ids = (l.posted.map((t) => t.id).toList()..sort());
      expect(rec(l, 'sms:1', reading()), Review(ids, reviewSeveralCandidates));
      expect(l.posted, hasLength(2));
    });

    test('cash is never matched to a message', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry(cash: true));
      expect(rec(l, 'sms:1', reading(account: null)), const NewTxn());
      expect(l.posted, hasLength(2));
    });

    test('a different amount or direction does not attach', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      expect(rec(l, 'sms:1', reading(amount: 50001)), const NewTxn());
      expect(rec(l, 'sms:2', reading(direction: Direction.credit)), const NewTxn());
    });
  });

  group('the SMS first, then entered by hand', () {
    test('goes to review with the recorded payment as "Same as"; settling merges it', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', reading());
      final id = l.posted.single.id;
      expect(rec(l, 'manual:1', entry()), Review([id], reviewLooksRecorded));
      expect(l.posted, hasLength(1));
      expect(l.settle('manual:1', SameAs(id), entry(), reader: manualReader), Attach(id));
      expect(l.posted, hasLength(1));
      expect(liveOf(l, id), ['sms:1', 'manual:1']);
      expect(l.reviews, isEmpty);
    });

    test("It's a payment posts it apart", () {
      final l = MemoryLedger();
      rec(l, 'sms:1', reading());
      rec(l, 'manual:1', entry());
      expect(l.settle('manual:1', const ItsPayment(), entry(), reader: manualReader), const NewTxn());
      expect(l.posted, hasLength(2));
    });

    test('cash entered after an SMS of the same amount is its own payment', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', reading());
      expect(rec(l, 'manual:1', entry(cash: true)), const NewTxn());
    });

    test('a transaction that already has an entry by hand takes no second one', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      expect(rec(l, 'manual:2', entry()), const NewTxn());
      expect(l.posted, hasLength(2));
    });
  });

  group('edit and delete', () {
    test('editing an entry keeps its transaction id, whatever changed', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      final id = l.posted.single.id;
      expect(rec(l, 'manual:1', entry()), const Skip());
      expect(rec(l, 'manual:1', entry(amount: 61000, payee: 'Bakery')), KeepAndRefresh(id));
      expect(l.txn(id)!.amountMinor, 61000);
      expect(l.txn(id)!.counterparty, 'Bakery');
      expect(rec(l, 'manual:1', entry(amount: 61000, direction: Direction.credit)), KeepAndRefresh(id));
      expect(l.txn(id)!.direction, Direction.credit);
      expect(l.posted, hasLength(1));
    });

    test('editing an entry merged with an SMS to another amount takes it out', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      final id = l.posted.single.id;
      rec(l, 'sms:1', reading());
      final d = rec(l, 'manual:1', entry(amount: 12300));
      expect(d, Detach(id, const NewTxn()));
      expect(liveOf(l, id), ['sms:1']);
      expect(l.txn(id)!.amountMinor, 50000);
    });

    test('delete voids the transaction; restoring posts it again', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      final id = l.posted.single.id;
      expect(rec(l, 'manual:1', entry(withdrawn: true)), Detach(id, const Skip()));
      expect(l.posted, isEmpty);
      expect(l.txn(id)!.state, TxnState.void_);
      expect(l.reviews, isEmpty);
      expect(rec(l, 'manual:1', entry(withdrawn: true)), const Skip());
      expect(rec(l, 'manual:1', entry()), const NewTxn());
      expect(l.posted, hasLength(1));
    });

    test("delete wins over the user's decision; restoring brings it back", () {
      final l = MemoryLedger();
      rec(l, 'sms:1', reading());
      final sms = l.posted.single.id;
      rec(l, 'manual:1', entry());
      l.settle('manual:1', const ItsPayment(), entry(), reader: manualReader);
      expect(l.posted, hasLength(2));
      expect(rec(l, 'manual:1', entry(withdrawn: true)), isA<Detach>());
      expect(l.posted.map((t) => t.id), [sms]);
      expect(l.reviews, isEmpty);
      expect(rec(l, 'manual:1', entry()), const NewTxn());
      expect(l.posted, hasLength(2));
    });

    test('deleting an entry merged with an SMS leaves the SMS payment', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      final id = l.posted.single.id;
      rec(l, 'sms:1', reading());
      expect(rec(l, 'manual:1', entry(withdrawn: true)), Detach(id, const Skip()));
      expect(l.posted.single.id, id);
      expect(liveOf(l, id), ['sms:1']);
    });
  });

  test('windowFor: manual pairs use the manual window, statements their own', () {
    expect(windowFor(MessageSource.manual, MessageSource.sms), manualWindow);
    expect(windowFor(MessageSource.email, MessageSource.manual), manualWindow);
    expect(windowFor(MessageSource.manual, MessageSource.statement), statementWindow);
    expect(windowFor(MessageSource.manual, MessageSource.manual), isNull);
  });
}
