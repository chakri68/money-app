// All observations in this file are synthetic test data, not real messages.
import 'dart:math';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:test/test.dart' hide Skip;

/// One SMS and its readings in arrival order: optionally the generic parser's
/// (without the reference), then the model's.
typedef Msg = ({String id, List<Observation> readings});

/// A random corpus whose correct ledger size is known: every message with a
/// reference belongs to a (reference, institution) group sharing amount and
/// direction (one payment, re-sent); messages without one are each their own
/// payment (all SMS, so no time window can merge them).
({List<Msg> msgs, int expectedPosted}) corpus(Random r) {
  const amounts = [10000, 25000, 50000];
  const refs = ['R1', 'R2', 'R3'];
  const banks = ['hdfc', 'icici'];
  final base = DateTime.utc(2026, 11, 1);
  final msgs = <Msg>[];
  var n = 0;

  Msg message({required int amount, required Direction dir, required String bank, String? ref}) {
    final at = base.add(Duration(minutes: r.nextInt(240)));
    final mask = r.nextBool() ? '1234' : null;
    Observation read(String parser, String? reference) => Observation(
      status: ObservationStatus.parsed,
      parser: parser,
      amountMinor: amount,
      direction: dir,
      accountLast4: mask,
      reference: reference,
      occurredAt: at,
      institutionId: bank,
      source: MessageSource.sms,
    );
    return (id: 'sms:${n++}', readings: [if (r.nextBool()) read(genericParserId, null), read('ai:g', ref)]);
  }

  final groups = <String>{};
  for (var g = r.nextInt(5); g > 0; g--) {
    final ref = refs[r.nextInt(refs.length)];
    final bank = banks[r.nextInt(banks.length)];
    if (!groups.add('$ref/$bank')) continue;
    final amount = amounts[r.nextInt(amounts.length)];
    final dir = r.nextInt(4) == 0 ? Direction.credit : Direction.debit;
    // Same reference written differently by the bank on a re-send.
    for (var k = 1 + r.nextInt(3); k > 0; k--) {
      msgs.add(message(amount: amount, dir: dir, bank: bank, ref: r.nextBool() ? ref : ' ${ref.toLowerCase()} '));
    }
  }
  final refless = r.nextInt(6);
  for (var i = 0; i < refless; i++) {
    msgs.add(
      message(
        amount: amounts[r.nextInt(amounts.length)],
        dir: r.nextInt(4) == 0 ? Direction.credit : Direction.debit,
        bank: banks[r.nextInt(banks.length)],
      ),
    );
  }
  return (msgs: msgs, expectedPosted: refless + groups.length);
}

/// Records every reading, messages interleaved at random, each message's
/// readings in their own order.
MemoryLedger replay(List<Msg> msgs, Random r) {
  final turns = [
    for (final m in msgs)
      for (var i = 0; i < m.readings.length; i++) m,
  ]..shuffle(r);
  final next = <String, int>{};
  final l = MemoryLedger();
  for (final m in turns) {
    final i = next[m.id] ?? 0;
    next[m.id] = i + 1;
    final o = m.readings[i];
    l.record(m.id, o, reader: o.parser);
  }
  return l;
}

void main() {
  test('replay in any order: one transaction per payment, every message accounted for', () {
    final r = Random(20261203);
    for (var run = 0; run < 200; run++) {
      final c = corpus(r);
      for (var order = 0; order < 2; order++) {
        final l = replay(c.msgs, r);
        final why = 'run $run order $order';
        expect(l.posted, hasLength(c.expectedPosted), reason: why);
        expect(l.reviews, isEmpty, reason: why);

        final live = l.evidence.where((e) => e.removedAt == null).map((e) => e.messageId).toList();
        expect(live.toSet(), hasLength(live.length), reason: '$why: a message is linked twice');
        for (final m in c.msgs) {
          final e = l.liveEvidenceFor(m.id);
          final linked = e != null && l.txn(e.txnId)!.state == TxnState.posted;
          expect(linked || l.reviews.containsKey(m.id), isTrue, reason: '$why: ${m.id} lost');
        }

        // Replaying the final readings changes nothing.
        for (final m in c.msgs) {
          final o = m.readings.last;
          expect(l.record(m.id, o, reader: o.parser), const Skip(), reason: why);
        }
        expect(l.posted, hasLength(c.expectedPosted), reason: why);
      }
    }
  });
}
