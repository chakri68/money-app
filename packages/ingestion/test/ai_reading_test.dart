import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

const sent =
    'UPI Mandate:\nSent Rs.299.00\nfrom HDFC Bank A/c 4455\nTo Streamly Media\n02/12/26\n'
    'Ref 523498761234\nNot You? Call 18002586161';

FieldProposal ai({String kind = 'transaction', String payee = 'Streamly Media'}) => FieldProposal(
  amount: '299.00',
  direction: 'debit',
  kind: kind,
  account: '4455',
  reference: '523498761234',
  counterparty: payee,
);

TemplateRule ruleFor(String body, {String payee = 'Streamly Media'}) {
  final a = body.indexOf('299.00');
  final p = body.indexOf(payee);
  return TemplateRule.compile(
    id: 'r',
    body: body,
    spans: {SmsField.amount: FieldSpan(a, a + 6), SmsField.counterparty: FieldSpan(p, p + payee.length)},
    direction: Direction.debit,
  );
}

void main() {
  test('only messages with an amount are read', () {
    expect(needsAiReading(sent), isTrue);
    expect(needsAiReading('Your statement is ready. Login to NetBanking.'), isFalse);
  });

  test('without a model reading: rule, else generic parser', () {
    expect(resolveReading(sent, RuleBook()).parser, genericParserId);
    expect(resolveReading(sent, RuleBook([ruleFor(sent)])).parser, 'rule:r');
  });

  test('a validated model reading is the answer', () {
    final o = resolveReading(sent, RuleBook(), ai: ai(), model: 'g');
    expect(o.status, ObservationStatus.parsed);
    expect(o.parser, 'ai:g');
    expect(o.amountMinor, 29900);
    expect(o.counterparty, 'Streamly Media');
    expect(o.reference, '523498761234');
  });

  test('model and confirmed rule disagreeing goes to review', () {
    final o = resolveReading(sent, RuleBook([ruleFor(sent)]), ai: ai(payee: 'Media'));
    expect(o.status, ObservationStatus.needsReview);
    expect(o.reason, contains('disagree'));
    expect(resolveReading(sent, RuleBook([ruleFor(sent)]), ai: ai()).status, ObservationStatus.parsed);
  });

  test('a reading that fails validation falls back to a confirmed rule', () {
    expect(resolveReading(sent, RuleBook(), ai: ai(kind: 'upcoming')).status, ObservationStatus.needsReview);
    final o = resolveReading(sent, RuleBook([ruleFor(sent)]), ai: ai(kind: 'upcoming'));
    expect(o.parser, 'rule:r');
    expect(o.status, ObservationStatus.parsed);
  });

  test('formats marked "not a payment" stay ignored', () {
    final book = RuleBook([TemplateRule.ignore(id: 'i', body: sent)]);
    expect(resolveReading(sent, book, ai: ai()).status, ObservationStatus.ignored);
  });
}
