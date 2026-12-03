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

    test('an entry without an account, or an SMS without one: review, never merged unasked', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry(account: null));
      final id = l.posted.single.id;
      expect(rec(l, 'sms:1', reading()), Review([id], reviewMaybeEnteredByHand));
      expect(l.posted, hasLength(1));
      // "Same as" merges; the user said so.
      expect(l.settle('sms:1', SameAs(id), reading(), reader: 'rule:r1'), Attach(id));
      final m = MemoryLedger();
      rec(m, 'manual:1', entry());
      expect(rec(m, 'sms:1', reading(account: null)), Review([m.posted.single.id], reviewMaybeEnteredByHand));
      // "It's a payment" (not the same): two payments.
      expect(m.settle('sms:1', const ItsPayment(), reading(account: null), reader: 'rule:r1'), const NewTxn());
      expect(m.posted, hasLength(2));
    });

    test('It\'s a payment: its scope', () {
      // An SMS waiting in review is unlinked: It's a payment posts it alone and
      // leaves the candidate as it was.
      final l = MemoryLedger();
      rec(l, 'manual:1', entry(account: null));
      final id = l.posted.single.id;
      expect(rec(l, 'sms:1', reading()), Review([id], reviewMaybeEnteredByHand));
      expect(l.settle('sms:1', const ItsPayment(), reading(), reader: 'rule:r1'), const NewTxn());
      expect(liveOf(l, id), ['manual:1']);
      // A message the app attached to another message's payment stays there
      // on every re-read (no decision); the app offers It's a payment only
      // for a message in review or, through "Not the same payment", for a
      // hand entry (manual:), never for a linked message.
      final m = MemoryLedger();
      rec(m, 'sms:1', reading());
      final t = m.posted.single.id;
      final note = reading(source: MessageSource.notification, at: t0.add(const Duration(minutes: 1)));
      expect(rec(m, 'notification:1', note), Attach(t));
      expect(rec(m, 'notification:1', note), const Skip());
      expect(rec(m, 'sms:1', reading()), const Skip());
      expect(liveOf(m, t), unorderedEquals(['sms:1', 'notification:1']));
      // A link made under It's a payment is kept on re-reads.
      expect(m.settle('manual:2', const ItsPayment(), entry(cash: true), reader: manualReader), const NewTxn());
      final own = m.liveEvidenceFor('manual:2')!.txnId;
      expect(rec(m, 'manual:2', entry(cash: true)), const Skip());
      expect(m.liveEvidenceFor('manual:2')!.txnId, own);
    });

    test('another card does not attach', () {
      final m = MemoryLedger();
      rec(m, 'manual:1', entry(account: '9999'));
      expect(rec(m, 'sms:1', reading()), const NewTxn());
    });

    test('"Not the same payment" splits an automatic merge apart, and stays apart', () {
      final l = MemoryLedger();
      rec(l, 'manual:1', entry());
      final id = l.posted.single.id;
      expect(rec(l, 'sms:1', reading()), Attach(id));
      final d = l.settle('manual:1', const ItsPayment(), entry(), reader: manualReader);
      expect(d, isA<Detach>());
      expect(l.posted, hasLength(2));
      expect(liveOf(l, id), ['sms:1']);
      final own = l.liveEvidenceFor('manual:1')!.txnId;
      expect(liveOf(l, own), ['manual:1']);
      // Re-reads and reconcile-all keep them apart.
      expect(rec(l, 'sms:1', reading()), const Skip());
      expect(rec(l, 'sms:1', reading(parser: 'ai:g')), KeepAndRefresh(id));
      expect(rec(l, 'manual:1', entry()), const Skip());
      expect(l.posted, hasLength(2));
      // Undo: the entry is decided again and asks (an SMS payment is there).
      expect(l.settle('manual:1', null, entry(), reader: manualReader), Detach(own, Review([id], reviewLooksRecorded)));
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
