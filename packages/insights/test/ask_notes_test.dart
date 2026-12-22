// All payees, notes and amounts in this file are synthetic test data.
import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 12, 4, 18, 30);
  const vocab = AskVocabulary(
    payees: [AskName('acme foods', 'Acme Foods')],
    categories: [AskName('food', 'Food')],
    notes: ['Hill trip with cousins', 'Office lunch'],
  );
  Payment pay(String id, int rupees, {String? note}) => Payment(
    id: id,
    at: DateTime(2026, 12, 2, 12),
    amountMinor: rupees * 100,
    flow: MoneyFlow.spend,
    category: 'food',
    note: note,
  );

  test('noteHas: every word, whole or as a start; short words whole', () {
    expect(noteHas('Hill trip with cousins', 'hill trip'), isTrue);
    expect(noteHas('Hill trips', 'TRIP'), isTrue);
    expect(noteHas('Hill trip', 'trip beach'), isFalse);
    expect(noteHas('Hill trip', 'hi'), isFalse);
    expect(noteHas(null, 'trip'), isFalse);
    expect(noteHas('Hill trip', '  '), isFalse);
  });

  test('a spec reads and writes its note', () {
    final s = QuerySpec.read({'note': ' hill  trip '}, strict: true).spec!;
    expect(s.note, 'hill trip');
    expect(QuerySpec.read(s.toJson(), strict: true).spec, s);
    expect(QuerySpec.read({'note': 3}).spec, isNull);
  });

  test('a note filters the answer to the payments noted so, with a chip', () {
    final q = resolveAsk(const QuerySpec(note: 'hill trip'), vocab, now: now) as AskQuery;
    expect(q.chips, contains(const AskChip(AskPart.note, 'Note: hill trip')));
    final a = answerAsk(q, [
      pay('a', 300, note: 'Hill trip with cousins'),
      pay('b', 200, note: 'Office lunch'),
      pay('c', 100),
    ]);
    expect(a.value, 30000);
    expect([for (final p in a.payments) p.id], ['a']);
  });

  test('words no note has are asked back, with notes sharing a word', () {
    final r = resolveAsk(const QuerySpec(note: 'beach trip'), vocab, now: now) as AskUnresolved;
    expect(r.unknowns.single.term, AskTerm.note);
    expect(r.unknowns.single.suggestions, ['Hill trip with cousins']);
  });

  test('the rule reader finds words of a note, and still reads payees', () {
    expect(askByRules('how much on the hill trip', vocab)?.note, 'hill trip');
    final s = askByRules('acme foods last month', vocab)!;
    expect(s.note, isNull);
    expect(s.payees, ['Acme Foods']);
  });
}
