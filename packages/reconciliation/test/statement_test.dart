// F4c: statement rows in the matcher (plan D3, D5, D6). All observations,
// narrations, accounts and amounts here are synthetic test data.
import 'dart:math';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:test/test.dart' hide Skip;

const bank = 'acme';

/// Local noon of 2026-12-[d] (2026-[m]-[d]): a statement row's time.
DateTime noon(int d, {int m = 12}) => DateTime(2026, m, d, 12);

/// A statement row as `packages/statements` builds it (D1): a parsed,
/// checked-amount transaction read by code, dated local noon of its day,
/// with the message context applied (`withMessage`).
({String id, Observation o}) row(
  String key, {
  required int day,
  int month = 12,
  int amount = 50000,
  Direction direction = Direction.debit,
  String account = '2222',
  String? institution = bank,
  String? reference,
  String narration = 'UPI-ACME STORE-acmestore@okbank',
  bool checked = true,
  String format = 'f1',
}) {
  final at = noon(day, m: month);
  final id = 'stmt:$key';
  final m = SourceMessage(
    id: id,
    source: MessageSource.statement,
    sender: 'Acme savings',
    senderKey: 'statement',
    institutionId: institution,
    sentAt: at,
    receivedAt: at,
    body: narration,
  );
  final o = Observation(
    status: ObservationStatus.parsed,
    parser: checked ? 'statement:$format' : 'statement-unchecked:$format',
    amountMinor: amount,
    direction: direction,
    accountLast4: account,
    reference: reference,
    counterparty: narration,
    amountChecked: true,
  ).withMessage(m);
  return (id: id, o: o);
}

/// An SMS (or email) reading at [at].
Observation sms({
  required DateTime at,
  int amount = 50000,
  Direction direction = Direction.debit,
  String? account = '2222',
  String? institution = bank,
  String? reference,
  String? counterparty = 'acmestore@okbank',
  String parser = 'ai:g',
  MessageSource source = MessageSource.sms,
  String body = '',
}) {
  final o = Observation(
    status: ObservationStatus.parsed,
    parser: parser,
    amountMinor: amount,
    direction: direction,
    accountLast4: account,
    reference: reference,
    counterparty: counterparty,
  );
  return o.withMessage(
    SourceMessage(
      id: 'x',
      source: source,
      sender: 'AX-ACMEBK',
      senderKey: 'acmebk',
      institutionId: institution,
      sentAt: at,
      receivedAt: at,
      body: body,
    ),
  );
}

Decision rec(MemoryLedger l, String id, Observation o) => l.record(id, o, reader: o.parser);
Decision recRow(MemoryLedger l, ({String id, Observation o}) r) => rec(l, r.id, r.o);

String txnOf(MemoryLedger l, String messageId) => l.liveEvidenceFor(messageId)!.txnId;

void main() {
  group('readers', () {
    test('a checked import is trusted; a match-only import is not (D3)', () {
      expect(isTrustedReader('statement:f1'), isTrue);
      expect(isTrustedReader('statement-unchecked:f1'), isFalse);
      expect(isStatementReader('statement:f1'), isTrue);
      expect(isStatementReader('statement-unchecked:f1'), isTrue);
      expect(isStatementReader('rule:r1'), isFalse);
      expect(isUncheckedStatementReader('statement:f1'), isFalse);
    });

    test('a stmt: id is a statement row even without a source on the reading', () {
      const o = Observation(status: ObservationStatus.parsed, parser: 'statement:f1');
      expect(sourceOf('stmt:abc', o), MessageSource.statement);
      expect(sourceOf('sms:1', o), MessageSource.sms);
    });
  });

  group('the table in plan section 5', () {
    test('nothing within 3 days: a new payment (checked), Review (match-only)', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 1, 9)));
      expect(recRow(l, row('a', day: 5)), const NewTxn());
      expect(l.posted, hasLength(2));
      expect(l.posted.last.verified, isTrue, reason: 'a checked row is trusted evidence');

      expect(recRow(l, row('b', day: 20, checked: false)), const Review([], reviewNotOnAnyMessage));
      expect(l.posted, hasLength(2));
      expect(l.reviews.keys, contains('stmt:b'));
    });

    test('one SMS-backed payment on the nearest day: attached; it keeps its fields and becomes verified', () {
      final l = MemoryLedger();
      final at = DateTime(2026, 12, 5, 21, 40);
      rec(l, 'sms:1', sms(at: at, parser: genericParserId, counterparty: 'acmestore@okbank'));
      final id = l.posted.single.id;
      expect(l.posted.single.verified, isFalse);

      final r = row('a', day: 5, reference: '612345678901', narration: 'UPI-ACME STORE-OTHER NAME');
      expect(recRow(l, r), Attach(id));
      final t = l.posted.single;
      expect(t.amountMinor, 50000);
      expect(t.direction, Direction.debit);
      expect(t.occurredAt, at, reason: 'the SMS time, not the row noon (D5)');
      expect(t.counterparty, 'acmestore@okbank', reason: 'the SMS payee, not the narration (D5)');
      expect(t.reference, '612345678901', reason: 'a row fills what the SMS left empty');
      expect(t.verified, isTrue);
    });

    test('a row also fills the payee when the SMS had none, and never overrides a trusted SMS', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 10), counterparty: null));
      recRow(l, row('a', day: 5, narration: 'NEFT DR-ACME LANDLORD'));
      expect(l.posted.single.counterparty, 'NEFT DR-ACME LANDLORD');

      // Statement evidence first, the SMS later: the SMS still wins.
      final m = MemoryLedger();
      recRow(m, row('a', day: 5, narration: 'POS 512345XXXXXX2222 ACME MART'));
      final at = DateTime(2026, 12, 6, 8, 15);
      expect(rec(m, 'sms:1', sms(at: at, counterparty: 'ACME MART')), isA<Attach>());
      expect(m.posted.single.occurredAt, at);
      expect(m.posted.single.counterparty, 'ACME MART');
    });

    test('same reference, same amount and direction, evidence within 6 days: attached before the window', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 1, 10), reference: '612345678901'));
      // Five days later: outside the 3-day window, inside the reference's 6.
      expect(recRow(l, row('a', day: 6, reference: '612345678901')), Attach(l.posted.single.id));
      // Seven days: the reference no longer ties them, and no window does.
      final m = MemoryLedger();
      rec(m, 'sms:1', sms(at: DateTime(2026, 12, 1, 10), reference: '612345678901'));
      expect(recRow(m, row('a', day: 8, reference: '612345678901')), const NewTxn());
    });

    test('same reference, same direction, another amount: Review', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 10), reference: '612345678901'));
      expect(
        recRow(l, row('a', day: 5, amount: 60000, reference: '612345678901')),
        Review([l.posted.single.id], reviewSameReferenceConflict),
      );
    });

    test('same reference, opposite direction: a reversal is its own movement (D6b)', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 10), reference: '612345678901'));
      final debit = l.posted.single.id;
      final reversal = row('rev', day: 5, direction: Direction.credit, reference: '612345678901');
      expect(recRow(l, reversal), const NewTxn());
      expect(l.posted, hasLength(2));
      // The debit's own row still attaches to the SMS by the reference.
      expect(recRow(l, row('deb', day: 5, reference: '612345678901')), Attach(debit));
      expect(l.reviews, isEmpty);
    });

    test('several on the nearest day, interchangeable: the earliest, then the next (D6c, D6d)', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
      rec(l, 'sms:2', sms(at: DateTime(2026, 12, 5, 18)));
      final first = txnOf(l, 'sms:1');
      final second = txnOf(l, 'sms:2');
      expect(recRow(l, row('a', day: 5)), Attach(first));
      expect(recRow(l, row('b', day: 5)), Attach(second));
      expect(l.posted, hasLength(2));
      expect(l.reviews, isEmpty);
    });

    test('the nearest day wins over a candidate further away (D6c)', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 3, 9)));
      rec(l, 'sms:2', sms(at: DateTime(2026, 12, 5, 18)));
      expect(recRow(l, row('a', day: 5)), Attach(txnOf(l, 'sms:2')));
    });

    test('several on the nearest day, not interchangeable: Review', () {
      final l = MemoryLedger();
      // One names the account, the other names none: not one as good as the other.
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
      rec(l, 'sms:2', sms(at: DateTime(2026, 12, 5, 18), account: null));
      final d = recRow(l, row('a', day: 5));
      expect(d, isA<Review>());
      expect((d as Review).reason, reviewSeveralCandidates);
      expect(d.candidateTxnIds, hasLength(2));
    });

    test('a payment that already has a statement row is no candidate: two identical rows are two payments', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
      expect(recRow(l, row('a', day: 5)), isA<Attach>());
      expect(recRow(l, row('b', day: 5)), const NewTxn());
      expect(l.posted, hasLength(2));
    });

    test('hand entries: same account attaches, no account goes to Review, cash never', () {
      final l = MemoryLedger();
      rec(
        l,
        'manual:1',
        manualReading(
          amountMinor: 50000,
          direction: Direction.debit,
          at: DateTime(2026, 12, 5, 20),
          accountLast4: '2222',
          institutionId: bank,
        ),
      );
      expect(recRow(l, row('a', day: 5)), Attach(txnOf(l, 'manual:1')));

      final m = MemoryLedger();
      rec(m, 'manual:1', manualReading(amountMinor: 50000, direction: Direction.debit, at: DateTime(2026, 12, 5, 20)));
      expect(recRow(m, row('a', day: 5)), Review([txnOf(m, 'manual:1')], reviewMaybeEnteredByHand));

      final c = MemoryLedger();
      rec(
        c,
        'manual:1',
        manualReading(
          amountMinor: 50000,
          direction: Direction.debit,
          at: DateTime(2026, 12, 5, 20),
          institutionId: cashInstitutionId,
        ),
      );
      expect(recRow(c, row('a', day: 5)), const NewTxn());
    });

    test('a hand entry made after a statement-only payment goes to Review, as today', () {
      final l = MemoryLedger();
      recRow(l, row('a', day: 5));
      final d = rec(
        l,
        'manual:1',
        manualReading(
          amountMinor: 50000,
          direction: Direction.debit,
          at: DateTime(2026, 12, 5, 13),
          accountLast4: '2222',
          institutionId: bank,
        ),
      );
      expect(d, Review([l.posted.single.id], reviewLooksRecorded));
    });

    test('its own earlier import: Skip; a better reading: KeepAndRefresh, same payment', () {
      final l = MemoryLedger();
      final r = row('a', day: 5, narration: 'UPI-ACME');
      recRow(l, r);
      final id = l.posted.single.id;
      expect(recRow(l, r), const Skip());
      // The same row from another export of the file (another format).
      final again = row('a', day: 5, narration: 'UPI-ACME STORE-acmestore@okbank', format: 'f2');
      expect(recRow(l, again), KeepAndRefresh(id));
      expect(l.posted.single.counterparty, 'UPI-ACME STORE-acmestore@okbank');
      expect(l.posted, hasLength(1));
    });

    test('its import undone: unlinked first; voided unless a message backs it; re-import brings it back (D6f)', () {
      final l = MemoryLedger();
      final alone = row('a', day: 5, amount: 12300);
      final matched = row('b', day: 6);
      recRow(l, alone);
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 6, 9)));
      recRow(l, matched);
      final aloneTxn = txnOf(l, alone.id);
      final smsTxn = txnOf(l, 'sms:1');
      expect(l.txn(smsTxn)!.verified, isTrue);

      expect(rec(l, alone.id, withdrawnStatementReading(alone.o)), Detach(aloneTxn, const Skip()));
      expect(rec(l, matched.id, withdrawnStatementReading(matched.o)), Detach(smsTxn, const Skip()));
      expect(l.txn(aloneTxn)!.state, TxnState.void_);
      expect(l.txn(smsTxn)!.state, TxnState.posted, reason: 'the SMS still backs it');
      expect(l.txn(smsTxn)!.verified, isTrue, reason: 'the model reading is trusted on its own');
      expect(l.posted.map((t) => t.id), [smsTxn]);
      expect(recRow(l, alone), isA<NewTxn>(), reason: 're-import: the row is decided again');
    });
  });

  test('undo: the SMS payment keeps its own trust; a re-import attaches again', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', sms(at: DateTime(2026, 12, 6, 9), parser: genericParserId));
    final r = row('b', day: 6);
    recRow(l, r);
    final id = txnOf(l, 'sms:1');
    expect(l.txn(id)!.verified, isTrue);
    rec(l, r.id, withdrawnStatementReading(r.o));
    expect(l.txn(id)!.verified, isFalse);
    expect(l.txn(id)!.state, TxnState.posted);
    expect(recRow(l, r), Attach(id));
    expect(l.txn(id)!.verified, isTrue);
  });

  test('undo wins over the owner\'s decision about the row; the decision is back on re-import', () {
    final l = MemoryLedger();
    final r = row('a', day: 5, checked: false);
    expect(recRow(l, r), const Review([], reviewNotOnAnyMessage));
    expect(l.settle(r.id, const ItsPayment(), r.o, reader: r.o.parser), const NewTxn());
    final id = txnOf(l, r.id);
    expect(rec(l, r.id, withdrawnStatementReading(r.o)), Detach(id, const Skip()));
    expect(l.posted, isEmpty);
    expect(recRow(l, r), const NewTxn(), reason: '"Add all" stands for the same row');
    expect(l.posted, hasLength(1));
  });

  group('another account of the same bank (D6e)', () {
    test('a debit card SMS against the account\'s row: Review, then a remembered link attaches', () {
      final l = MemoryLedger();
      // The debit card's SMS names the card ••1111; the statement names the account ••2222.
      rec(l, 'sms:1', sms(at: DateTime(2026, 11, 5, 19), account: '1111'));
      final card = txnOf(l, 'sms:1');
      final r = row('a', day: 5, month: 11);
      expect(recRow(l, r), Review([card], reviewOtherAccount));
      expect(l.posted, hasLength(1), reason: 'never a second payment');

      // The owner settles Same as, and is offered the link.
      expect(l.settle(r.id, SameAs(card), r.o, reader: r.o.parser), Attach(card));
      final link = proposedAccountLink(r.id, r.o, l, card)!;
      expect(link, (alias: accountIdFor(bank, '1111'), account: accountIdFor(bank, '2222')));
      l.linkAccounts(link);

      // Next month's row on the same card attaches without a question.
      rec(l, 'sms:2', sms(at: DateTime(2026, 12, 5, 19), account: '1111'));
      expect(recRow(l, row('b', day: 5)), Attach(txnOf(l, 'sms:2')));
      expect(l.txn(txnOf(l, 'sms:2'))!.accountId, accountIdFor(bank, '1111'), reason: 'the SMS account (D5)');
      expect(l.accountsLinked(accountIdFor(bank, '2222'), accountIdFor(bank, '1111')), isTrue);

      l.unlinkAccounts(link);
      rec(l, 'sms:3', sms(at: DateTime(2026, 12, 20, 19), account: '1111'));
      expect(recRow(l, row('c', day: 20)), Review([txnOf(l, 'sms:3')], reviewOtherAccount));
    });

    test('another bank, or a payment the other account\'s statement already has: a new payment', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 19), account: '1111', institution: 'otherbank'));
      expect(recRow(l, row('a', day: 5)), const NewTxn());

      final m = MemoryLedger();
      recRow(m, row('a', day: 5, account: '3333'));
      expect(recRow(m, row('b', day: 5)), const NewTxn());
    });

    test('an unknown institution on either side may be the same bank', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 19), account: '1111', institution: null));
      expect(recRow(l, row('a', day: 5)), isA<Review>());
    });

    test('no link offered for anything but a statement row on another account', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 19)));
      final id = txnOf(l, 'sms:1');
      expect(proposedAccountLink('stmt:a', row('a', day: 5).o, l, id), isNull, reason: 'same account');
      expect(proposedAccountLink('sms:2', sms(at: DateTime(2026, 12, 5), account: '9999'), l, id), isNull);
    });

    test('links change nothing for messages until one exists', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 19), account: '1111'));
      // An email naming the account, not the card: two payments, as before F4c.
      expect(
        rec(l, 'email:1', sms(at: DateTime(2026, 12, 5, 19, 5), source: MessageSource.email)),
        const NewTxn(),
      );
    });
  });

  group('match-only imports (owner answer 3)', () {
    test('matched rows attach without verifying; unmatched rows wait in Review; "Add all" posts them', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9), parser: genericParserId));
      final matched = row('a', day: 5, checked: false);
      final unmatched = row('b', day: 9, amount: 70000, checked: false);
      expect(recRow(l, matched), Attach(txnOf(l, 'sms:1')));
      expect(l.posted.single.verified, isFalse);
      expect(recRow(l, unmatched), const Review([], reviewNotOnAnyMessage));
      expect(l.posted, hasLength(1));
      expect(l.settle(unmatched.id, const ItsPayment(), unmatched.o, reader: unmatched.o.parser), const NewTxn());
      expect(l.posted, hasLength(2));
    });

    test('a match-only row left alone on its payment is unlinked and asked about', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
      final r = row('a', day: 5, checked: false);
      recRow(l, r);
      final id = txnOf(l, 'sms:1');
      // The SMS turns out not to be a payment (a re-read): the row, left
      // alone, is decided again at once (review I4) and waits in Review.
      rec(l, 'sms:1', const Observation(status: ObservationStatus.ignored, parser: 'ai:g', kind: ObservationKind.other));
      expect(l.txn(id)!.state, TxnState.void_);
      expect(l.posted, isEmpty);
      expect(l.reviews[r.id], const Review([], reviewNotOnAnyMessage));
      expect(recRow(l, r), const Review([], reviewNotOnAnyMessage));
    });

    test('a checked row left alone stays its payment', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
      final r = row('a', day: 5);
      recRow(l, r);
      rec(l, 'sms:1', const Observation(status: ObservationStatus.ignored, parser: 'ai:g', kind: ObservationKind.other));
      expect(recRow(l, r), const Skip());
      expect(l.posted, hasLength(1));
    });
  });

  test('a monthly NACH debit with a repeated mandate id never merges months (D6a)', () {
    final l = MemoryLedger();
    const umrn = 'ACMEMF00012345678';
    const narration = 'ACH D- ACME MUTUAL FUND-ACMEMF00012345678';
    for (final month in [9, 10, 11]) {
      final r = row('n$month', day: 7, month: month, amount: 150000, reference: umrn, narration: narration);
      expect(recRow(l, r), const NewTxn(), reason: 'month $month');
    }
    // A changed amount the next month is no conflict with an earlier month.
    final dec = row('n12', day: 7, month: 12, amount: 160000, reference: umrn, narration: narration);
    expect(recRow(l, dec), const NewTxn());
    expect(l.posted, hasLength(4));
    expect(l.reviews, isEmpty);
    // Re-recording each month keeps it on its own payment.
    for (final month in [9, 10, 11]) {
      final r = row('n$month', day: 7, month: month, amount: 150000, reference: umrn, narration: narration);
      expect(recRow(l, r), const Skip());
    }
    // The same month's SMS naming the mandate id still meets its row.
    expect(rec(l, 'sms:1', sms(at: DateTime(2026, 11, 7, 6), amount: 150000, reference: umrn)), Attach(txnOf(l, 'stmt:n11')));
  });

  test('a reversal pair in one file, and the SMS of the debit, give two payments and no question', () {
    final l = MemoryLedger();
    const rrn = '612345678901';
    recRow(l, row('d', day: 5, reference: rrn, narration: 'UPI-ACME-acme@okbank-$rrn'));
    recRow(l, row('r', day: 5, direction: Direction.credit, reference: rrn, narration: 'REV-UPI-$rrn'));
    expect(l.posted, hasLength(2));
    expect(rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 11), reference: rrn)), Attach(txnOf(l, 'stmt:d')));
    expect(l.reviews, isEmpty);
    expect(l.posted.map((t) => t.direction), unorderedEquals([Direction.debit, Direction.credit]));
  });

  test('SMS, email and a statement row of one payment are counted once', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9, 0)));
    rec(l, 'email:1', sms(at: DateTime(2026, 12, 5, 9, 4), source: MessageSource.email));
    recRow(l, row('a', day: 5));
    expect(l.posted, hasLength(1));
    expect(l.liveEvidenceOf(l.posted.single.id), hasLength(3));
  });

  test('identical same-day rows against two SMS pair in order, whichever arrives first', () {
    for (final order in [
      ['sms:1', 'sms:2', 'a', 'b'],
      ['a', 'b', 'sms:1', 'sms:2'],
      ['sms:1', 'a', 'b', 'sms:2'],
      ['a', 'sms:2', 'b', 'sms:1'],
    ]) {
      final l = MemoryLedger();
      final all = {
        'sms:1': sms(at: DateTime(2026, 12, 5, 9)),
        'sms:2': sms(at: DateTime(2026, 12, 5, 18)),
        'a': row('a', day: 5).o,
        'b': row('b', day: 5).o,
      };
      for (final k in order) {
        rec(l, k.startsWith('sms') ? k : 'stmt:$k', all[k]!);
      }
      expect(l.posted, hasLength(2), reason: '$order');
      expect(l.reviews, isEmpty, reason: '$order');
      for (final t in l.posted) {
        expect(l.liveEvidenceOf(t.id).map((e) => e.source), unorderedEquals([MessageSource.sms, MessageSource.statement]));
      }
    }
  });

  group('card statements and card bills (T11)', () {
    test('a purchase row matches the card SMS; the payment-received credit matches the card\'s SMS', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 3, 20), account: '2391', amount: 99900));
      expect(recRow(l, row('p', day: 3, account: '2391', amount: 99900, narration: 'ACME ONLINE STORE')), isA<Attach>());

      // The card's own "payment received" SMS, a credit on the card.
      rec(
        l,
        'sms:2',
        sms(
          at: DateTime(2026, 12, 10, 11),
          account: '2391',
          amount: 845000,
          direction: Direction.credit,
          body: 'Payment of Rs.8450.00 received towards your Acme Credit Card XX2391',
        ),
      );
      final paid = row(
        'c',
        day: 10,
        account: '2391',
        amount: 845000,
        direction: Direction.credit,
        narration: 'PAYMENT RECEIVED TOWARDS CARD 2391 THANK YOU',
      );
      expect(paid.o.cardPayment, isNotNull, reason: 'the same phrases as the SMS (cardPaymentIn)');
      expect(recRow(l, paid), Attach(txnOf(l, 'sms:2')));
      expect(l.posted, hasLength(2));
    });

    test('a refund credit on the card is no bill payment, and a bare credit line is not either', () {
      final refund = row(
        'r',
        day: 12,
        account: '2391',
        amount: 99900,
        direction: Direction.credit,
        narration: 'REFUND ACME ONLINE STORE',
      );
      expect(refund.o.cardPayment, isNull);
      // A credit line that does not say "card" is read like an SMS that does
      // not: income unless the owner says otherwise (T11 M5, consistent).
      final bare = row('b', day: 12, account: '2391', direction: Direction.credit, narration: 'PAYMENT RECEIVED THANK YOU');
      expect(bare.o.cardPayment, isNull);

      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 3, 20), account: '2391', amount: 99900));
      expect(recRow(l, refund), const NewTxn(), reason: 'a refund is its own movement, not the purchase');
      expect(l.posted, hasLength(2));
    });

    test('the bank leg and the card leg of a bill payment never merge (left for F4h)', () {
      final l = MemoryLedger();
      final bankLeg = row('bank', day: 10, amount: 845000, narration: 'CREDIT CARD BILL PAYMENT TO ACME CARD XX2391');
      final cardLeg = row(
        'card',
        day: 10,
        account: '2391',
        amount: 845000,
        direction: Direction.credit,
        narration: 'PAYMENT RECEIVED TOWARDS CARD 2391',
      );
      expect(recRow(l, bankLeg), const NewTxn());
      expect(recRow(l, cardLeg), const NewTxn());
      expect(bankLeg.o.cardPayment?.card, '2391');
      expect(l.posted, hasLength(2));
      expect(l.reviews, isEmpty);
    });
  });

  test('own-account legs (debit on one account, credit on another) stay two payments (F4h pairs them)', () {
    final l = MemoryLedger();
    recRow(l, row('out', day: 8, amount: 2000000, narration: 'IMPS-TO OWN AC'));
    recRow(l, row('in', day: 8, account: '3333', amount: 2000000, direction: Direction.credit, narration: 'IMPS-FROM OWN AC'));
    expect(l.posted, hasLength(2));
    expect(l.reviews, isEmpty);
  });

  test('re-matching is idempotent: every row recorded again is a Skip', () {
    final l = MemoryLedger();
    rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
    rec(l, 'sms:2', sms(at: DateTime(2026, 12, 5, 18)));
    final rows = [
      row('a', day: 5),
      row('b', day: 5),
      row('c', day: 6, amount: 1200),
      row('d', day: 7, amount: 300, checked: false),
      row('e', day: 7, reference: '612345678901', amount: 4500),
      row('f', day: 7, reference: '612345678901', amount: 4500, direction: Direction.credit),
    ];
    for (final r in rows) {
      recRow(l, r);
    }
    final posted = [for (final t in l.posted) (t.id, t.amountMinor, t.direction, t.verified)];
    final reviews = Map.of(l.reviews);
    for (var pass = 0; pass < 2; pass++) {
      for (final r in rows) {
        final d = recRow(l, r);
        expect(d, anyOf(const Skip(), isA<Review>()), reason: r.id);
      }
    }
    expect([for (final t in l.posted) (t.id, t.amountMinor, t.direction, t.verified)], posted);
    expect(l.reviews, reviews);
  });

  test('property: any arrival order of SMS, hand entries and two overlapping imports gives the same payments', () {
    final r = Random(7);
    for (var round = 0; round < 300; round++) {
      final c = _corpus(r);
      final msgs = [...c.messages]..shuffle(r);
      final l = MemoryLedger();
      for (final (id, o) in msgs) {
        rec(l, id, o);
      }
      final got = [for (final t in l.posted) (t.amountMinor, t.direction)]..sort(_cmp);
      expect(got, c.expected, reason: 'round $round');
      // Recording everything again changes nothing.
      for (final (id, o) in msgs) {
        rec(l, id, o);
      }
      expect([for (final t in l.posted) (t.amountMinor, t.direction)]..sort(_cmp), c.expected);
    }
  });
}

int _cmp((int, Direction) a, (int, Direction) b) {
  final c = a.$1.compareTo(b.$1);
  return c != 0 ? c : a.$2.index.compareTo(b.$2.index);
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

/// A random month of payments on account ••2222, each told by some of: an
/// SMS, a hand entry, a row of import A (days 1–20) and a row of import B
/// (days 11–30; rows both cover have the same message id, as their keys
/// are equal). Amounts are distinct per payment except identical same-day
/// pairs (two SMS and two rows, no hand entry), so the right answer is
/// known: one posted payment each.
({List<(String, Observation)> messages, List<(int, Direction)> expected}) _corpus(Random r) {
  final messages = <(String, Observation)>[];
  final expected = <(int, Direction)>[];
  var n = 0;
  final used = <int>{};
  int amount() {
    while (true) {
      final a = (1 + r.nextInt(5000)) * 100;
      if (used.add(a)) return a;
    }
  }

  void payment({required int day, required int amount, required Direction dir, bool hand = true, int key = 0}) {
    final k = n++;
    expected.add((amount, dir));
    final told = r.nextInt(4);
    final hasSms = told != 0;
    if (hasSms) {
      messages.add(('sms:$k', sms(at: DateTime(2026, 12, day, 8 + r.nextInt(12), r.nextInt(60)), amount: amount, direction: dir)));
    }
    if (hand && r.nextInt(3) == 0) {
      messages.add((
        'manual:$k',
        manualReading(
          amountMinor: amount,
          direction: dir,
          at: DateTime(2026, 12, day, 12 + r.nextInt(6)),
          accountLast4: '2222',
          institutionId: bank,
        ),
      ));
    }
    final inA = day <= 20;
    final inB = day >= 11;
    final rowKey = 'k$day-${dir.name}-$amount-$key';
    if (inA) messages.add((row(rowKey, day: day, amount: amount, direction: dir, format: 'a').let((x) => (x.id, x.o))));
    if (inB) messages.add((row(rowKey, day: day, amount: amount, direction: dir, format: 'b').let((x) => (x.id, x.o))));
  }

  for (var i = 2 + r.nextInt(8); i > 0; i--) {
    payment(day: 1 + r.nextInt(30), amount: amount(), dir: r.nextInt(4) == 0 ? Direction.credit : Direction.debit);
  }
  // Identical same-day pairs: two real payments of one amount on one day.
  for (var i = r.nextInt(3); i > 0; i--) {
    final day = 1 + r.nextInt(30);
    final a = amount();
    for (var j = 0; j < 2; j++) {
      final k = n++;
      expected.add((a, Direction.debit));
      messages.add(('sms:$k', sms(at: DateTime(2026, 12, day, 9 + 6 * j), amount: a)));
      final rowKey = 'k$day-debit-$a-$j';
      if (day <= 20) messages.add((row(rowKey, day: day, amount: a, format: 'a').let((x) => (x.id, x.o))));
      if (day >= 11) messages.add((row(rowKey, day: day, amount: a, format: 'b').let((x) => (x.id, x.o))));
    }
  }
  expected.sort(_cmp);
  return (messages: messages, expected: expected);
}
