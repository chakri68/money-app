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
    spans: {Field.amount: FieldSpan(a, a + 6), Field.counterparty: FieldSpan(p, p + payee.length)},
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
    expect(resolveReading(sent, RuleBook(), ai: ai(kind: 'other')).status, ObservationStatus.needsReview);
    final o = resolveReading(sent, RuleBook([ruleFor(sent)]), ai: ai(kind: 'other'));
    expect(o.parser, 'rule:r');
    expect(o.status, ObservationStatus.parsed);
  });

  test('a confirmed rule never makes the model\'s upcoming a transaction', () {
    const later = 'Rs.299.00 will be deducted from HDFC Bank A/c 4455 for Streamly Media';
    final o = resolveReading(later, RuleBook([ruleFor(later)]), ai: ai());
    expect(o.status, ObservationStatus.needsReview);
    expect(o.kind, ObservationKind.upcoming);
    expect(o.reason, contains('disagree'));
  });

  test('formats marked "not a payment" stay ignored', () {
    final book = RuleBook([TemplateRule.ignore(id: 'i', body: sent)]);
    expect(resolveReading(sent, book, ai: ai()).status, ObservationStatus.ignored);
  });

  test('"upcoming" from the model is overruled only by plainly completed text', () {
    // Past tense, no future wording: a payment.
    expect(resolveReading(sent, RuleBook(), ai: ai(kind: 'upcoming')).status, ObservationStatus.parsed);
    // Any future or reminder wording keeps it held.
    const due = 'Sent Rs.299.00 from HDFC Bank A/c 4455 To Streamly Media. Next payment due on 02/01/27';
    // With payment wording too ("Sent"), a person settles it.
    final d = resolveReading(due, RuleBook(), ai: ai(kind: 'upcoming'));
    expect(d.status, ObservationStatus.needsReview);
    expect(d.kind, ObservationKind.upcoming);
    // "Will be deducted" is upcoming whatever the model says; never posted.
    const later = 'Rs.299.00 will be deducted from HDFC Bank A/c 4455 for Streamly Media';
    final l = resolveReading(later, RuleBook(), ai: ai(kind: 'transaction'));
    expect(l.kind, ObservationKind.upcoming);
    expect(l.status, ObservationStatus.parsed);
    expect(l.movesMoney, isFalse);
  });

  test('references: letter-digit codes kept, copied chains cut to the code', () {
    const neft =
        'Update! INR 18,250.00 deposited in HDFC Bank A/c XX4455 on 02-DEC-26 for NEFT '
        'Cr-WXYZ0009876-NORTHWIND SYSTEMS LIMITED-RAO-WXYZN98765432101 Avl bal INR 52,000.00';
    FieldProposal p(String ref) => FieldProposal(
      amount: '18,250.00',
      direction: 'credit',
      kind: 'transaction',
      account: 'XX4455',
      reference: ref,
    );
    expect(resolveReading(neft, RuleBook(), ai: p('WXYZN98765432101')).reference, 'WXYZN98765432101');
    expect(
      resolveReading(
        neft,
        RuleBook(),
        ai: p('WXYZ0009876-NORTHWIND SYSTEMS LIMITED-RAO-WXYZN98765432101'),
      ).reference,
      'WXYZN98765432101',
    );
    expect(resolveReading(neft, RuleBook(), ai: p('NORTHWIND SYSTEMS LIMITED')).reference, isNull);
    expect(resolveReading(neft, RuleBook(), ai: p('WXYZ0009876')).reference, isNull, reason: 'IFSC');
  });
}
