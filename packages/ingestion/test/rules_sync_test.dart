import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

String sent(String amt, String to, String ref) =>
    'Sent Rs.$amt\nFrom HDFC Bank A/C *7709\nTo $to\nOn 30/11/26\nRef $ref\n'
    'Not You?\nCall 18002586161/SMS BLOCK UPI to 7308080808';

final a = sent('140.00', 'REKHA MANOHAR', '612345678901');
final b = sent('99.50', 'Zomato Ltd', '698765432109');

ValidatedProposal read(String body, FieldProposal p) => validateProposal(body, p, parserId: 'llm:t');

TemplateRule ruleFromA() {
  final v = read(
      a,
      const FieldProposal(
          amount: '140.00',
          direction: 'debit',
          account: '7709',
          reference: '612345678901',
          counterparty: 'REKHA MANOHAR'));
  return TemplateRule.compile(id: 'r1', body: a, spans: v.spans, direction: Direction.debit);
}

void main() {
  group('checkRule', () {
    test('agrees when the model reads the second message the same way', () {
      final m = read(
          b,
          const FieldProposal(
              amount: '99.50',
              direction: 'debit',
              account: '7709',
              reference: '698765432109',
              counterparty: 'Zomato Ltd'));
      expect(checkRule(ruleFromA(), b, m), RuleCheck.agrees);
    });

    test('disagrees on a different amount or payee', () {
      final wrongPayee = read(
          b, const FieldProposal(amount: '99.50', direction: 'debit', counterparty: 'REKHA MANOHAR'));
      expect(checkRule(ruleFromA(), b, wrongPayee), RuleCheck.disagrees);
    });

    test('disagrees when the model could not read the second message', () {
      final held = read(b, const FieldProposal(amount: '99.50', direction: 'credit'));
      expect(checkRule(ruleFromA(), b, held), RuleCheck.disagrees);
    });

    test('a dropped display-only field (name, category) does not count against the rule', () {
      final m = read(
          b,
          const FieldProposal(
              amount: '99.50',
              direction: 'debit',
              account: '7709',
              reference: '698765432109',
              counterparty: 'Zomato Ltd',
              merchantName: 'Swiggy',
              category: 'entertainment'));
      expect(m.dropped, unorderedEquals(['merchant_name', 'category']));
      expect(checkRule(ruleFromA(), b, m), RuleCheck.agrees);
      // An evidence field that fails validation still does.
      final badRef = read(b, const FieldProposal(amount: '99.50', direction: 'debit', reference: '111111111111'));
      expect(checkRule(ruleFromA(), b, badRef), RuleCheck.disagrees);
    });

    test('fields the model left out do not count against the rule', () {
      final partial = read(b, const FieldProposal(amount: '99.50', direction: 'debit'));
      expect(checkRule(ruleFromA(), b, partial), RuleCheck.agrees);
    });
  });

  group('reparseIfStale', () {
    test('applies a new rule to a generically parsed message', () {
      final book = RuleBook([ruleFromA()]);
      final next = reparseIfStale(b, parseGenericSms(b), book);
      expect(next, isNotNull);
      expect(ruleIdOf(next!), 'r1');
      expect(next.counterparty, 'Zomato Ltd');
    });

    test('leaves a message alone when its rule still exists', () {
      final book = RuleBook([ruleFromA()]);
      expect(reparseIfStale(b, book.parse(b), book), isNull);
    });

    test('falls back to the generic parser after undo', () {
      final withRule = RuleBook([ruleFromA()]).parse(b);
      final next = reparseIfStale(b, withRule, RuleBook());
      expect(next, isNotNull);
      expect(ruleIdOf(next!), isNull);
    });

    test('a stored mandate mark is not taken as out of date', () {
      const body = 'UPI Mandate: Sent Rs 199.00 from a/c 1234 to Acme Music (sample)';
      final stored = parseGenericSms(body).withContext(viaMandate: mandateIn(body));
      expect(stored.viaMandate, isTrue);
      expect(reparseIfStale(body, stored, RuleBook()), isNull);
    });

    test('leaves formats without a rule alone', () {
      const other = 'Rs 10.00 debited from a/c 1234 on 01-12-26';
      expect(reparseIfStale(other, parseGenericSms(other), RuleBook([ruleFromA()])), isNull);
    });

    test('re-parses messages whose generic reading is out of date', () {
      const upcoming = 'E-Mandate!\nRs.6000.00 will be deducted on 01/12/26, 00:00:00\nFor X mandate';
      const old = Observation(
          status: ObservationStatus.parsed,
          parser: 'generic-v0',
          amountMinor: 600000,
          direction: Direction.debit);
      final next = reparseIfStale(upcoming, old, RuleBook());
      expect(next?.status, ObservationStatus.needsReview);
    });
  });
}
