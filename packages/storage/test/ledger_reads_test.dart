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

    test("a transaction's merchant: the most trusted live reader's suggestion", () async {
      Observation named(Observation o, String? merchant) =>
          Observation.fromJson({...o.toJson(), 'merchantSuggestion': merchant});
      await rec('sms:1', named(reading(parser: genericParserId, reference: 'R1', at: h(0)), 'Parser Shop'));
      await rec('sms:2', named(reading(parser: 'ai:g', reference: 'R1', at: h(0)), 'Model Shop'));
      await rec('sms:3', named(reading(amount: 700, at: h(2)), null));
      final all = await store.postedBetween();
      expect([for (final p in all) p.merchant], [null, 'Model Shop']);
    });

    test("a transaction's category: the model's suggestion, when one gave it", () async {
      Observation cat(Observation o, String? category) =>
          Observation.fromJson({...o.toJson(), 'categorySuggestion': category});
      await rec('sms:1', reading(parser: genericParserId, reference: 'R1', at: h(0)));
      await rec('sms:2', cat(reading(parser: 'ai:g', reference: 'R1', at: h(0)), 'shopping'));
      await rec('sms:3', cat(reading(amount: 700, at: h(2)), null));
      final all = await store.postedBetween();
      expect([for (final p in all) p.category], [null, 'shopping']);
    });

    test('a transaction came through a mandate when a live reading\'s message says so', () async {
      final o = reading(amount: 19900, at: h(1));
      final m = message('sms:1', o);
      await store.record(
        SourceMessage(
          id: m.id,
          source: m.source,
          sender: m.sender,
          senderKey: m.senderKey,
          sentAt: m.sentAt,
          receivedAt: m.receivedAt,
          body: 'Synthetic UPI Mandate: Sent Rs 199.00 to Acme Music',
        ),
        o,
      );
      await rec('sms:2', reading(amount: 700, at: h(2)));
      final all = await store.postedBetween();
      expect([for (final p in all) (p.txn.amountMinor, p.mandate)], [(700, false), (19900, true)]);
    });

    test("a transaction's rail: UPI over another rail, from any live reading (one decode each, PERF-1)", () async {
      Observation on(Observation o, PayRail? rail) => Observation.fromJson({...o.toJson(), 'rail': ?rail?.name});
      await rec('sms:1', on(reading(parser: genericParserId, reference: 'R1', at: h(0)), PayRail.other));
      await rec('sms:2', on(reading(parser: 'ai:g', reference: 'R1', at: h(0)), PayRail.upi));
      await rec('sms:3', on(reading(amount: 700, at: h(2)), PayRail.other));
      await rec('sms:4', on(reading(amount: 800, at: h(3)), null));
      final all = await store.postedBetween();
      expect([for (final p in all) (p.txn.amountMinor, p.rail, p.mandate, p.cardPayment)], [
        (800, null, false, null),
        (700, PayRail.other, false, null),
        (50000, PayRail.upi, false, null),
      ]);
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

  test("merchantSuggestions: each message's stored suggestion, if any", () async {
    final o = Observation.fromJson({
      ...reading(kind: ObservationKind.upcoming, counterparty: 'UMN 0123456789ab', at: h(0)).toJson(),
      'merchantSuggestion': 'StreamCo',
    });
    await rec('sms:1', o);
    await rec('sms:2', reading(kind: ObservationKind.upcoming, amount: 200, at: h(3)));
    expect(await store.merchantSuggestions(['sms:1', 'sms:2', 'sms:9']), {'sms:1': 'StreamCo'});
    expect(await store.merchantSuggestions([]), isEmpty);
  });

  test('upcoming since a date, newest first', () async {
    await rec('sms:1', reading(kind: ObservationKind.upcoming, amount: 100, at: h(0)));
    await rec('sms:2', reading(kind: ObservationKind.upcoming, amount: 200, at: h(3)));
    expect([for (final u in await store.upcoming()) u.amountMinor], unorderedEquals([100, 200]));
    expect([for (final u in await store.upcoming(since: h(1))) u.amountMinor], [200]);
    expect([for (final u in await store.upcoming(since: h(-1))) u.amountMinor], [200, 100]);
  });

  group('evidenceOf', () {
    test("a transaction's live evidence, oldest message first", () async {
      // Recorded out of time order: the email (later) first, then the SMS.
      await rec('email:1', reading(source: MessageSource.email, reference: 'R1', parser: 'ai:g', at: h(1)));
      await rec('sms:1', reading(reference: 'R1', at: h(0)));
      await rec('sms:2', reading(amount: 700, at: h(3)));
      final txn = (await store.postedBetween()).firstWhere((p) => p.txn.amountMinor == 50000).txn;

      final e = await store.evidenceOf(txn.id);
      expect([for (final x in e) x.messageId], ['sms:1', 'email:1']);
      expect([for (final x in e) x.source], [MessageSource.sms, MessageSource.email]);
      expect([for (final x in e) x.reader], ['rule:r1', 'ai:g']);
      expect(e.first.observation.occurredAt?.isAtSameMomentAs(h(0)), isTrue);
      expect(e.every((x) => x.isLive), isTrue);
    });

    test('a message detached from the transaction is not listed', () async {
      await rec('sms:1', reading(reference: 'R1', at: h(0)));
      await rec('email:1', reading(source: MessageSource.email, at: h(0).add(const Duration(minutes: 2))));
      // Re-read with another amount: detached (it becomes its own payment);
      // the SMS keeps the transaction.
      await rec('email:1', reading(source: MessageSource.email, amount: 1, at: h(0).add(const Duration(minutes: 2))));
      final txn = (await store.postedBetween()).firstWhere((p) => p.txn.amountMinor == 50000).txn;
      expect((await store.evidence()).where((x) => x.txnId == txn.id), hasLength(2));
      expect([for (final x in await store.evidenceOf(txn.id)) x.messageId], ['sms:1']);
    });

    test('an unknown transaction has none', () async {
      expect(await store.evidenceOf('nope'), isEmpty);
    });
  });

  group('heldForReview', () {
    Observation held(
      String reason, {
      int? amount = 50000,
      Direction? direction = Direction.debit,
      required DateTime at,
      bool? checked,
      String parser = 'ai:g',
      ObservationKind kind = ObservationKind.transaction,
    }) => Observation(
      status: ObservationStatus.needsReview,
      parser: parser,
      kind: kind,
      amountMinor: amount,
      direction: direction,
      reason: reason,
      amountChecked: checked,
      occurredAt: at,
      institutionId: 'hdfc',
      source: MessageSource.sms,
    );

    test('needsReview readings the ledger skipped, newest first, tracked range, not decided', () async {
      await rec('sms:1', held('model amount disagrees with text', amount: 990000, at: h(0)));
      await rec('sms:2', held('model says failed, text does not', checked: true, at: h(2)));
      await rec('sms:3', held('direction unclear', direction: null, checked: true, parser: genericParserId, at: h(4)));
      // Not held: posted, ignored, a review decision.
      await rec('sms:4', reading(at: h(1)));
      await rec('sms:5', reading(status: ObservationStatus.ignored, kind: ObservationKind.other, at: h(1)));
      await rec('sms:6', reading(reference: 'R1', at: h(1)));
      await rec('sms:7', reading(reference: 'R1', amount: 7, at: h(1)));
      final all = await store.heldForReview();
      expect([for (final r in all) r.messageId], ['sms:3', 'sms:2', 'sms:1']);
      expect(all.first.reader, genericParserId);
      expect(all.first.observation.amountChecked, isTrue);
      expect(all.first.observation.direction, isNull);
      expect(all.last.observation.amountChecked, isFalse);
      expect(all.last.observation.reason, 'model amount disagrees with text');
      expect([for (final r in await store.heldForReview(since: h(1))) r.messageId], ['sms:3', 'sms:2']);

      // Settled by the user: no longer held (Not a payment is listed by `decided`).
      await store.settle('sms:2', const NotPayment());
      expect([for (final r in await store.heldForReview()) r.messageId], ['sms:3', 'sms:1']);
      // A later reading that posts: no longer held.
      await rec('sms:1', reading(at: h(0)));
      expect([for (final r in await store.heldForReview()) r.messageId], ['sms:3']);
    });

    test('postedMatching: same amount and direction, posted, within the window, oldest first', () async {
      await rec('sms:1', reading(amount: 500, at: h(0), counterparty: 'A'));
      await rec('sms:2', reading(amount: 500, at: h(30), counterparty: 'B'));
      await rec('sms:3', reading(amount: 500, at: h(100), counterparty: 'far'));
      await rec('sms:4', reading(amount: 501, at: h(1)));
      await rec('sms:5', reading(amount: 500, direction: Direction.credit, at: h(1)));
      final near = await store.postedMatching(amountMinor: 500, direction: Direction.debit, from: h(-72), to: h(72));
      expect([for (final t in near) t.counterparty], ['A', 'B']);
    });
  });

  group('card bills (T11)', () {
    Observation billReading(String card, int total, DateTime due, {required DateTime at}) => Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:g',
      kind: ObservationKind.upcoming,
      amountMinor: total,
      accountLast4: card,
      occurredAt: at,
      institutionId: 'hdfc',
      source: MessageSource.sms,
      bill: CardBill(card: card, totalMinor: total, minimumMinor: total ~/ 20, dueOn: due),
    );

    test('cardBills: readings with a bill, newest first, from [since]; still an upcoming item', () async {
      await rec('sms:1', billReading('2391', 1234000, DateTime(2026, 12, 15), at: h(0)));
      await rec('sms:2', billReading('9876', 500000, DateTime(2026, 12, 20), at: h(30)));
      await rec('sms:3', reading(kind: ObservationKind.upcoming, at: h(40)));
      await rec('sms:4', reading(at: h(50)));
      final all = await store.cardBills();
      expect([for (final b in all) (b.messageId, b.bill.card, b.bill.totalMinor)], [
        ('sms:2', '9876', 500000),
        ('sms:1', '2391', 1234000),
      ]);
      expect(all.last.bill.dueOn, DateTime(2026, 12, 15));
      expect(all.last.bill.minimumMinor, 61700);
      expect(all.last.institutionId, 'hdfc');
      expect(all.last.occurredAt, h(0));
      expect([for (final b in await store.cardBills(since: h(1))) b.messageId], ['sms:2']);
      expect((await store.upcoming()).map((u) => u.messageId), containsAll(['sms:1', 'sms:2', 'sms:3']));
    });

    test('a bill the user said is not a payment is left out', () async {
      await rec('sms:1', billReading('2391', 1234000, DateTime(2026, 12, 15), at: h(0)));
      await store.settle('sms:1', const NotPayment());
      expect(await store.cardBills(), isEmpty);
      await store.settle('sms:1', null);
      expect(await store.cardBills(), hasLength(1));
    });

    test("a payment's card-payment mark comes from a live reading's message", () async {
      final o = reading(amount: 1234000, account: '1111', at: h(1));
      final m = message('sms:1', o);
      await store.record(
        SourceMessage(
          id: m.id,
          source: m.source,
          sender: m.sender,
          senderKey: m.senderKey,
          sentAt: m.sentAt,
          receivedAt: m.receivedAt,
          body: 'Synthetic Rs.12,340.00 debited from A/c XX1111 towards Credit Card XX2391 payment',
        ),
        o,
      );
      await rec('sms:2', reading(amount: 700, at: h(2)));
      final all = await store.postedBetween();
      expect([for (final p in all) (p.txn.amountMinor, p.cardPayment?.card)], [(700, null), (1234000, '2391')]);
      expect(all.last.cardPayment, isNotNull);
      expect(all.first.cardPayment, isNull);
    });
  });
}
