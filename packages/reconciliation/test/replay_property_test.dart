// All observations in this file are synthetic test data, not real messages.
import 'dart:math';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:test/test.dart' hide Skip;

typedef Msg = ({String id, Observation o});

List<Msg> randomSms(Random r) {
  const amounts = [10000, 25000, 50000];
  const refs = ['R1', 'R2', 'R3', 'R4'];
  final base = DateTime.utc(2026, 11, 1);
  final n = 1 + r.nextInt(12);
  return [
    for (var i = 0; i < n; i++)
      (
        id: 'sms:$i',
        o: Observation(
          status: ObservationStatus.parsed,
          parser: r.nextBool() ? 'ai:g' : genericParserId,
          amountMinor: amounts[r.nextInt(amounts.length)],
          direction: r.nextInt(4) == 0 ? Direction.credit : Direction.debit,
          accountLast4: r.nextBool() ? '1234' : null,
          reference: r.nextBool() ? refs[r.nextInt(refs.length)] : null,
          occurredAt: base.add(Duration(minutes: r.nextInt(240))),
          institutionId: 'hdfc',
          source: MessageSource.sms,
        ),
      ),
  ];
}

MemoryLedger replay(List<Msg> msgs) {
  final l = MemoryLedger();
  for (final m in msgs) {
    l.record(m.id, m.o, reader: m.o.parser);
  }
  return l;
}

void expectOneLiveEvidencePerMessage(MemoryLedger l) {
  final live = l.evidence.where((e) => e.removedAt == null).map((e) => e.messageId).toList();
  expect(live.toSet(), hasLength(live.length), reason: 'a message is linked twice');
}

void main() {
  test('replay in any order gives the same number of posted txns', () {
    final r = Random(20261203);
    for (var run = 0; run < 200; run++) {
      final msgs = randomSms(r);
      final a = replay(msgs);
      final shuffled = [...msgs]..shuffle(r);
      final b = replay(shuffled);
      expect(b.posted, hasLength(a.posted.length), reason: 'run $run');
      expectOneLiveEvidencePerMessage(a);
      expectOneLiveEvidencePerMessage(b);

      // Replaying everything again changes nothing.
      for (final m in shuffled) {
        final d = b.record(m.id, m.o, reader: m.o.parser);
        expect(d, anyOf(isA<Skip>(), isA<Review>()), reason: 'run $run');
      }
      expect(b.posted, hasLength(a.posted.length));
      expectOneLiveEvidencePerMessage(b);
    }
  });
}
