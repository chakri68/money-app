// All observations in this file are synthetic test data, not real messages.
import 'dart:math';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:test/test.dart' hide Skip;

import 'decide_test.dart' show reading, rec, t0;

/// A ledger with two posted SMS payments of the same amount 10 min apart and
/// an email between them that matches both: `email:1` is in review.
({MemoryLedger l, String a, String b}) twoCandidates() {
  final l = MemoryLedger();
  rec(l, 'sms:1', reading(counterparty: 'A'));
  rec(l, 'sms:2', reading(counterparty: 'B', at: t0.add(const Duration(minutes: 10))));
  final [a, b] = l.posted.map((t) => t.id).toList();
  final d = rec(l, 'email:1', email());
  expect(d, Review([a, b], reviewSeveralCandidates));
  return (l: l, a: a, b: b);
}

Observation email({String parser = 'ai:g', int? amount = 50000, Direction? direction = Direction.debit}) => reading(
  source: MessageSource.email,
  parser: parser,
  amount: amount,
  direction: direction,
  counterparty: 'C',
  at: t0.add(const Duration(minutes: 5)),
);

Decision settle(MemoryLedger l, String id, UserDecision? u, Observation o) => l.settle(id, u, o, reader: o.parser);

List<String> liveOf(MemoryLedger l, String txnId) => [for (final e in l.liveEvidenceOf(txnId)) e.messageId];

void main() {
  group("It's a payment", () {
    test('posts the message as its own transaction, with the reading\'s amount', () {
      final (:l, :a, :b) = twoCandidates();
      final d = settle(l, 'email:1', const ItsPayment(), email());
      expect(d, const NewTxn());
      expect(l.reviews, isEmpty);
      expect(l.posted, hasLength(3));
      final own = l.liveEvidenceFor('email:1')!;
      expect(own.txnId, isNot(anyOf(a, b)));
      expect(own.createdBy, EvidenceBy.user);
      expect(liveOf(l, own.txnId), ['email:1']);
      expect(l.txn(own.txnId)!.amountMinor, 50000);
      expect(l.userDecisions['email:1'], const ItsPayment());
    });

    test('a re-read keeps it (stable id); a new amount comes from the reading', () {
      final (:l, a: _, b: _) = twoCandidates();
      settle(l, 'email:1', const ItsPayment(), email());
      final id = l.liveEvidenceFor('email:1')!.txnId;
      // The same reading again, as reconcile-all re-records it.
      expect(rec(l, 'email:1', email()), const Skip());
      // Another reader: the window would normally send it to review again.
      expect(rec(l, 'email:1', email(parser: 'rule:r9')), KeepAndRefresh(id));
      expect(l.reviews, isEmpty);
      expect(rec(l, 'email:1', email(parser: 'rule:r9', amount: 51000)), KeepAndRefresh(id));
      expect(l.txn(id)!.amountMinor, 51000);
      expect(l.posted, hasLength(3));
    });

    test('a re-read that says "not a transaction" does not override it', () {
      final (:l, a: _, b: _) = twoCandidates();
      settle(l, 'email:1', const ItsPayment(), email());
      final id = l.liveEvidenceFor('email:1')!.txnId;
      // "model says other, text reads as a payment": the amount passed the
      // text check, only the kind is disputed.
      final other = Observation(
        status: ObservationStatus.needsReview,
        parser: 'ai:g',
        kind: ObservationKind.other,
        amountChecked: true,
        amountMinor: 50000,
        direction: Direction.debit,
        occurredAt: t0.add(const Duration(minutes: 5)),
        institutionId: 'hdfc',
        source: MessageSource.email,
      );
      expect(rec(l, 'email:1', other), KeepAndRefresh(id));
      expect(l.txn(id)!.state, TxnState.posted);
      expect(l.txn(id)!.verified, isFalse);
    });

    test('no amount or direction in the reading: never posted, back to review', () {
      final l = MemoryLedger();
      final none = email(amount: null);
      expect(settle(l, 'email:1', const ItsPayment(), none), const Review([], reviewNoCheckedAmount));
      expect(l.posted, isEmpty);
      expect(l.reviews['email:1'], const Review([], reviewNoCheckedAmount));
      expect(settle(l, 'email:2', const ItsPayment(), email(direction: null)), isA<Review>());
      expect(l.posted, isEmpty);

      // Posted, then a re-read loses the amount: the txn voids (no wrong
      // amount stays), and comes back when a reading has one again.
      final (l: l2, a: _, b: _) = twoCandidates();
      settle(l2, 'email:1', const ItsPayment(), email());
      final id = l2.liveEvidenceFor('email:1')!.txnId;
      expect(rec(l2, 'email:1', none), Detach(id, const Review([], reviewNoCheckedAmount)));
      expect(l2.txn(id)!.state, TxnState.void_);
      expect(l2.posted, hasLength(2));
      expect(rec(l2, 'email:1', email()), const NewTxn());
      expect(l2.posted, hasLength(3));
      expect(l2.txns.where((t) => t.id == id), hasLength(1), reason: 'voided, never deleted');
    });
  });

  group('only a checked amount is posted under a decision', () {
    // The model re-reads the email with an amount the text does not have.
    final disputed = Observation(
      status: ObservationStatus.needsReview,
      parser: 'ai:g',
      amountMinor: 990000,
      direction: Direction.debit,
      accountLast4: '1234',
      counterparty: 'C',
      reason: 'model amount disagrees with text',
      occurredAt: t0.add(const Duration(minutes: 5)),
      institutionId: 'hdfc',
      source: MessageSource.email,
    );

    test("It's a payment, then a disputed re-read: voided and back in review, never ₹9,900", () {
      final (:l, a: _, b: _) = twoCandidates();
      settle(l, 'email:1', const ItsPayment(), email());
      final id = l.liveEvidenceFor('email:1')!.txnId;
      expect(rec(l, 'email:1', disputed), Detach(id, const Review([], reviewNoCheckedAmount)));
      expect(l.txn(id)!.state, TxnState.void_);
      expect(l.posted.map((t) => t.amountMinor), everyElement(50000));
      expect(l.reviews['email:1'], const Review([], reviewNoCheckedAmount));
      // Settled again on the disputed reading: still nothing posted.
      expect(settle(l, 'email:1', const ItsPayment(), disputed), const Review([], reviewNoCheckedAmount));
      expect(l.posted.map((t) => t.amountMinor), everyElement(50000));
    });

    test('Same as, then the same disputed re-read: detached, asked again', () {
      final (:l, a: _, :b) = twoCandidates();
      settle(l, 'email:1', SameAs(b), email());
      expect(rec(l, 'email:1', disputed), Detach(b, Review([b], reviewNoCheckedAmount)));
      expect(liveOf(l, b), ['sms:2']);
      expect(l.txn(b)!.amountMinor, 50000);
    });

    test('a needsReview reading whose amount passed the check (kind disputed) still posts, unverified', () {
      final (:l, a: _, b: _) = twoCandidates();
      final kindDisputed = Observation(
        status: ObservationStatus.needsReview,
        parser: 'ai:g',
        amountMinor: 50000,
        direction: Direction.debit,
        reason: 'model says failed, text does not',
        amountChecked: true,
        occurredAt: t0.add(const Duration(minutes: 5)),
        institutionId: 'hdfc',
        source: MessageSource.email,
      );
      expect(settle(l, 'email:1', const ItsPayment(), kindDisputed), const NewTxn());
      final t = l.txn(l.liveEvidenceFor('email:1')!.txnId)!;
      expect(t.amountMinor, 50000);
      expect(t.verified, isFalse, reason: 'an ai: reader in needsReview is not a validated reading');
    });
  });

  group('held readings (needsReview, skipped by the ledger)', () {
    Observation heldReading({bool checked = true, Direction? direction = Direction.debit, String parser = 'ai:g'}) =>
        Observation(
          status: ObservationStatus.needsReview,
          parser: parser,
          amountMinor: 50000,
          direction: direction,
          reason: 'model says failed, text does not',
          amountChecked: checked,
          occurredAt: t0.add(const Duration(minutes: 5)),
          institutionId: 'hdfc',
          source: MessageSource.email,
        );

    test('held as usual without a decision', () {
      final (:l, a: _, b: _) = twoCandidates();
      expect(rec(l, 'email:1', heldReading()), const Skip());
      expect(l.reviews, isEmpty);
    });

    test("It's a payment posts only a checked amount with a direction", () {
      final (:l, a: _, b: _) = twoCandidates();
      expect(settle(l, 'email:1', const ItsPayment(), heldReading()), const NewTxn());
      expect(l.posted, hasLength(3));
      final l2 = MemoryLedger();
      expect(
        settle(l2, 'm:1', const ItsPayment(), heldReading(checked: false)),
        const Review([], reviewNoCheckedAmount),
      );
      expect(
        settle(l2, 'm:2', const ItsPayment(), heldReading(direction: null)),
        const Review([], reviewNoCheckedAmount),
      );
      expect(l2.posted, isEmpty);
    });

    test('Not a payment and Same as apply; a later re-read to parsed leaves the decision standing', () {
      final (:l, :a, :b) = twoCandidates();
      expect(settle(l, 'email:1', const NotPayment(), heldReading()), const Skip());
      // The model later reads it as a clean payment: still not a payment.
      expect(rec(l, 'email:1', email()), const Skip());
      expect(l.liveEvidenceFor('email:1'), isNull);

      expect(settle(l, 'email:1', SameAs(a), heldReading()), Attach(a));
      expect(rec(l, 'email:1', email()), KeepAndRefresh(a), reason: 'a parsed re-read keeps the chosen payment');
      expect(liveOf(l, a), ['sms:1', 'email:1']);
      expect(liveOf(l, b), ['sms:2']);

      expect(settle(l, 'email:1', const ItsPayment(), heldReading()), Detach(a, const NewTxn()));
      final own = l.liveEvidenceFor('email:1')!.txnId;
      // A parsed re-read would normally go to review (two candidates): it stays its own payment.
      expect(rec(l, 'email:1', email()), KeepAndRefresh(own));
      expect(l.reviews, isEmpty);
    });
  });

  group('Same as', () {
    test('attaches to the chosen transaction: one payment, one transaction', () {
      final (:l, :a, :b) = twoCandidates();
      expect(settle(l, 'email:1', SameAs(b), email()), Attach(b));
      expect(l.reviews, isEmpty);
      expect(l.posted, hasLength(2));
      expect(liveOf(l, b), ['sms:2', 'email:1']);
      expect(l.liveEvidenceFor('email:1')!.createdBy, EvidenceBy.user);
      expect(l.txn(b)!.verified, isTrue, reason: 'the email is a model reading');
    });

    test('even against the same-source rule (the user knows two SMS are one payment)', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', reading());
      final id = l.posted.single.id;
      expect(rec(l, 'sms:2', reading(at: t0.add(const Duration(minutes: 1)))), const NewTxn());
      final second = l.liveEvidenceFor('sms:2')!.txnId;
      expect(
        settle(l, 'sms:2', SameAs(id), reading(at: t0.add(const Duration(minutes: 1)))),
        Detach(second, Attach(id)),
      );
      expect(l.posted.map((t) => t.id), [id]);
      expect(l.txn(second)!.state, TxnState.void_);
    });

    test('a re-read keeps it; reconcile-all re-recording changes nothing', () {
      final (:l, :a, :b) = twoCandidates();
      settle(l, 'email:1', SameAs(b), email());
      expect(rec(l, 'email:1', email()), const Skip());
      expect(rec(l, 'email:1', email(parser: 'rule:r9')), KeepAndRefresh(b));
      expect(liveOf(l, b), ['sms:2', 'email:1']);
      expect(liveOf(l, a), ['sms:1']);
    });

    test('a chosen payment that no longer matches (amount, gone) is asked again, never forced', () {
      final (:l, :a, :b) = twoCandidates();
      // Different amount than the chosen payment: not attached.
      final other = email(amount: 1);
      expect(settle(l, 'email:1', SameAs(b), other), Review([b], reviewChosenPaymentDiffers));
      expect(liveOf(l, b), ['sms:2']);
      expect(settle(l, 'email:1', const SameAs('txn:404'), email()), const Review([], reviewChosenPaymentDiffers));

      // Attached; then a re-read changes the amount: detached, asked again.
      settle(l, 'email:1', SameAs(b), email());
      expect(rec(l, 'email:1', other), Detach(b, Review([b], reviewChosenPaymentDiffers)));
      expect(liveOf(l, b), ['sms:2']);
      expect(l.txn(b)!.amountMinor, 50000);

      // The chosen payment's own message turns out not to be one: the user's
      // link alone does not keep it alive.
      settle(l, 'email:1', SameAs(a), email());
      rec(l, 'sms:1', reading(kind: ObservationKind.failed, counterparty: 'A'));
      expect(rec(l, 'email:1', email()), Detach(a, Review([a], reviewChosenPaymentDiffers)));
      expect(l.txn(a)!.state, TxnState.void_);
    });
  });

  group('Not a payment', () {
    test('never posted, not in review, whatever the reading', () {
      final (:l, a: _, b: _) = twoCandidates();
      expect(settle(l, 'email:1', const NotPayment(), email()), const Skip());
      expect(l.reviews, isEmpty);
      expect(l.posted, hasLength(2));
      expect(l.liveEvidenceFor('email:1'), isNull);
      expect(rec(l, 'email:1', email(parser: 'rule:r9', amount: 99)), const Skip());
      expect(l.reviews, isEmpty);
      // Not an upcoming item either: the user said to ignore it.
      expect(rec(l, 'email:1', reading(kind: ObservationKind.upcoming, source: MessageSource.email)), const Skip());
      expect(l.upcoming, isEmpty);
    });

    test('on a posted message: detached, its transaction voided', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', reading());
      final id = l.posted.single.id;
      expect(settle(l, 'sms:1', const NotPayment(), reading()), Detach(id, const Skip()));
      expect(l.posted, isEmpty);
      expect(l.txn(id)!.state, TxnState.void_);
      expect(rec(l, 'sms:1', reading(parser: 'ai:g')), const Skip());
      expect(l.posted, isEmpty);
    });

    test('other messages are still decided as usual (nothing attaches to an ignored message)', () {
      final l = MemoryLedger();
      settle(l, 'sms:1', const NotPayment(), reading());
      expect(rec(l, 'email:1', reading(source: MessageSource.email)), const NewTxn());
    });
  });

  group('undo', () {
    test("It's a payment: the transaction voids and the message is decided again", () {
      final (:l, :a, :b) = twoCandidates();
      settle(l, 'email:1', const ItsPayment(), email());
      final id = l.liveEvidenceFor('email:1')!.txnId;
      expect(settle(l, 'email:1', null, email()), Detach(id, Review([a, b], reviewSeveralCandidates)));
      expect(l.txn(id)!.state, TxnState.void_);
      expect(l.posted, hasLength(2));
      expect(l.reviews['email:1'], Review([a, b], reviewSeveralCandidates));
      expect(l.userDecisions, isEmpty);
      // Decided as usual from now on.
      expect(rec(l, 'email:1', email()), Review([a, b], reviewSeveralCandidates));
    });

    test('Same as: detached from the chosen payment, which keeps its own message', () {
      final (:l, :a, :b) = twoCandidates();
      settle(l, 'email:1', SameAs(a), email());
      expect(settle(l, 'email:1', null, email()), Detach(a, Review([a, b], reviewSeveralCandidates)));
      expect(liveOf(l, a), ['sms:1']);
      expect(l.txn(a)!.state, TxnState.posted);
      expect(l.posted, hasLength(2));
    });

    test('Not a payment: back to what the reading says', () {
      final l = MemoryLedger();
      settle(l, 'sms:1', const NotPayment(), reading());
      expect(settle(l, 'sms:1', null, reading()), const NewTxn());
      expect(l.posted, hasLength(1));
      expect(l.liveEvidenceFor('sms:1')!.createdBy, EvidenceBy.auto);
    });

    test('a user link without its decision (decision lost) is decided again as usual', () {
      final o = reading();
      final l = MemoryLedger()
        ..load(
          txns: [LedgerTxn(id: 'txn:7', amountMinor: 50000, direction: Direction.debit, occurredAt: t0)],
          evidence: [
            Evidence(
              messageId: 'sms:1',
              source: MessageSource.sms,
              txnId: 'txn:7',
              reader: o.parser,
              createdBy: EvidenceBy.user,
              observation: o,
            ),
          ],
        );
      expect(rec(l, 'sms:1', o), Detach('txn:7', const NewTxn()));
      expect(l.liveEvidenceFor('sms:1')!.createdBy, EvidenceBy.auto);
    });

    test('changing a decision moves the message', () {
      final (:l, :a, :b) = twoCandidates();
      settle(l, 'email:1', SameAs(a), email());
      expect(settle(l, 'email:1', SameAs(b), email()), Detach(a, Attach(b)));
      expect(settle(l, 'email:1', const ItsPayment(), email()), Detach(b, const NewTxn()));
      final own = l.liveEvidenceFor('email:1')!.txnId;
      expect(settle(l, 'email:1', const NotPayment(), email()), Detach(own, const Skip()));
      expect(l.posted.map((t) => t.id), [a, b]);
      expect(liveOf(l, a), ['sms:1']);
      expect(liveOf(l, b), ['sms:2']);
    });
  });

  test('random readings and decisions: one live link per message, a non-payment never posted', () {
    final r = Random(20261203);
    for (var run = 0; run < 200; run++) {
      final l = MemoryLedger();
      final ids = ['sms:1', 'sms:2', 'email:1', 'email:2'];
      Observation randomReading(String id) => reading(
        source: id.startsWith('sms') ? MessageSource.sms : MessageSource.email,
        parser: r.nextBool() ? 'ai:g' : genericParserId,
        amount: [50000, 50000, 1, null][r.nextInt(4)],
        status: r.nextInt(5) == 0 ? ObservationStatus.ignored : ObservationStatus.parsed,
        at: t0.add(Duration(minutes: r.nextInt(20))),
      );
      final last = <String, Observation>{};
      for (var step = 0; step < 25; step++) {
        final id = ids[r.nextInt(ids.length)];
        final o = last[id] = r.nextInt(3) == 0 && last[id] != null ? last[id]! : randomReading(id);
        if (r.nextInt(3) == 0) {
          final txns = l.txns.map((t) => t.id).toList();
          final UserDecision? u = switch (r.nextInt(4)) {
            0 => const ItsPayment(),
            1 => txns.isEmpty ? const NotPayment() : SameAs(txns[r.nextInt(txns.length)]),
            2 => const NotPayment(),
            _ => null,
          };
          settle(l, id, u, o);
        } else {
          rec(l, id, o);
        }
        final why = 'run $run step $step';
        final live = l.evidence.where((e) => e.isLive).map((e) => e.messageId).toList();
        expect(live.toSet(), hasLength(live.length), reason: '$why: a message linked twice');
        for (final m in ids) {
          final e = l.liveEvidenceFor(m);
          final u = l.userDecisions[m];
          if (u is NotPayment) expect(e, isNull, reason: '$why: $m is not a payment but is linked');
          if (e != null) {
            final t = l.txn(e.txnId)!;
            expect(t.state, TxnState.posted, reason: why);
            expect(e.observation.amountMinor, isNotNull, reason: why);
            if (u == null) expect(e.createdBy, EvidenceBy.auto, reason: '$why: a user link outlived its decision');
            if (u is SameAs) expect(e.txnId, u.txnId, reason: why);
          }
        }
        for (final t in l.posted) {
          expect(l.liveEvidenceOf(t.id), isNotEmpty, reason: why);
        }
        // Recording the same readings again (reconcile-all) settles in a
        // pass or two (a review may now attach) and then changes nothing.
        for (var pass = 0; ; pass++) {
          expect(pass, lessThan(4), reason: '$why: re-recording does not settle');
          final before = l.evidence.length;
          for (final MapEntry(key: m, value: o) in last.entries) {
            rec(l, m, o);
          }
          if (l.evidence.length == before) break;
        }
        for (final MapEntry(key: m, value: o) in last.entries) {
          expect(rec(l, m, o), anyOf(isA<Skip>(), isA<Review>(), isA<Upcoming>()), reason: '$why: $m re-record');
        }
      }
    }
  });
}
