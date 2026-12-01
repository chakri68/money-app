// Synthetic, HDFC-style messages invented for tests. Not real bank formats.
import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

const upiA = 'Rs.450.00 debited from your HDFC Bank Credit Card XX1234 to '
    'zomato.payu@hdfcbank on 01-12-26. UPI Ref 612345678901. Not you? Call 18002586161';
const upiB = 'Rs.1,299.50 debited from your HDFC Bank Credit Card XX9876 to '
    'swiggy@icici on 02-12-26. UPI Ref 698765432109. Not you? Call 18002586161';
const cardC = 'Spent Rs.250 On HDFC Bank Card 5678 At ZOMATO LIMITED On '
    '2026-12-01:14:49:45. Not You? Call 18002586161';
const cardD = 'Spent Rs.1,020.40 On HDFC Bank Card 5678 At UBER INDIA SYSTEMS On '
    '2026-12-02:09:01:02. Not You? Call 18002586161';

const goodA = FieldProposal(
  amount: '450.00',
  direction: 'debit',
  account: 'XX1234',
  reference: '612345678901',
  counterparty: 'zomato.payu@hdfcbank',
  merchantName: 'Zomato',
);

void main() {
  group('templateSignature', () {
    test('same format, different values -> same signature', () {
      expect(templateSignature(upiA), templateSignature(upiB));
      expect(templateSignature(cardC), templateSignature(cardD));
    });
    test('different formats -> different signatures', () {
      expect(templateSignature(upiA), isNot(templateSignature(cardC)));
    });
  });

  group('validateProposal', () {
    test('accepts a verbatim, consistent proposal', () {
      final v = validateProposal(upiA, goodA, parserId: 'llm:test');
      final o = v.observation;
      expect(o.status, ObservationStatus.parsed);
      expect(o.amountMinor, 45000);
      expect(o.direction, Direction.debit);
      expect(o.accountLast4, '1234');
      expect(o.reference, '612345678901');
      expect(o.counterparty, 'zomato.payu@hdfcbank');
      expect(o.merchantSuggestion, 'Zomato');
      expect(v.dropped, isEmpty);
      expect(upiA.substring(v.spans[SmsField.amount]!.start, v.spans[SmsField.amount]!.end),
          '450.00');
    });

    test('"450" is located on the Rs.450.00 token, not elsewhere', () {
      final v = validateProposal(upiA, const FieldProposal(amount: 'Rs 450', direction: 'debit'),
          parserId: 'llm:test');
      expect(v.observation.amountMinor, 45000);
      expect(v.spans[SmsField.amount]!.start, 3);
    });

    test('hallucinated amount goes to review', () {
      final v = validateProposal(upiA, const FieldProposal(amount: '500.00', direction: 'debit'),
          parserId: 'llm:test');
      expect(v.observation.status, ObservationStatus.needsReview);
      expect(v.observation.amountMinor, isNull);
    });

    test('amount found in text but not an Rs amount goes to review', () {
      // "1234" is in the message (card digits) but is not a money amount.
      final v = validateProposal(upiA, const FieldProposal(amount: '1234', direction: 'debit'),
          parserId: 'llm:test');
      expect(v.observation.status, ObservationStatus.needsReview);
      expect(v.observation.reason, 'model amount disagrees with text');
    });

    test('direction must be backed by a keyword', () {
      final v = validateProposal(upiA, const FieldProposal(amount: '450.00', direction: 'credit'),
          parserId: 'llm:test');
      expect(v.observation.status, ObservationStatus.needsReview);
      expect(v.dropped, contains('direction'));
    });

    test('non-verbatim optional fields are dropped, not trusted', () {
      final v = validateProposal(
          upiA,
          const FieldProposal(
            amount: '450.00',
            direction: 'debit',
            reference: '999999999999',
            counterparty: 'Zomato Ltd',
            merchantName: 'Zomato <script>',
          ),
          parserId: 'llm:test');
      expect(v.observation.status, ObservationStatus.parsed);
      expect(v.observation.reference, isNull);
      expect(v.observation.counterparty, isNull);
      expect(v.observation.merchantSuggestion, isNull);
      expect(v.dropped, containsAll(['reference', 'counterparty']));
    });

    test('OTP messages stay ignored whatever the model says', () {
      final v = validateProposal('Rs 999.00 txn OTP is 123456. Do not share.',
          const FieldProposal(amount: '999.00', direction: 'debit'),
          parserId: 'llm:test');
      expect(v.observation.status, ObservationStatus.ignored);
    });

    test('merchant name must come from the counterparty text', () {
      final v = validateProposal(
          upiA,
          const FieldProposal(
              amount: '450.00',
              direction: 'debit',
              counterparty: 'zomato.payu@hdfcbank',
              merchantName: 'Swiggy'),
          parserId: 'llm:test');
      expect(v.observation.status, ObservationStatus.parsed);
      expect(v.observation.merchantSuggestion, isNull);
      expect(v.dropped, contains('merchant_name'));
    });

    test('model saying upcoming/failed only downgrades to review', () {
      final v = validateProposal(
          upiA, const FieldProposal(amount: '450.00', direction: 'debit', kind: 'failed'),
          parserId: 'llm:test');
      expect(v.observation.status, ObservationStatus.needsReview);
    });

    test('text saying failed/will be debited is never posted, whatever the model says', () {
      for (final body in [
        'Your UPI txn of Rs.300.00 to swiggy@icici from A/c XX5678 failed on 01-12-26.',
        'Your HDFC Bank Card 9876 will be debited Rs.649.00 on 05-12-26 towards NETFLIX.',
      ]) {
        final amt = body.contains('300') ? '300.00' : '649.00';
        final v = validateProposal(
            body, FieldProposal(amount: amt, direction: 'debit', kind: 'transaction'),
            parserId: 'llm:test');
        expect(v.observation.status, ObservationStatus.needsReview, reason: body);
      }
    });

    test('parses model JSON leniently', () {
      final p = FieldProposal.fromJson({
        'amount': ' 450.00 ',
        'direction': 'DEBIT',
        'account': 'null',
        'merchant_name': 'Zomato',
        'reference': 42,
      });
      expect(p.amount, '450.00');
      expect(p.direction, 'debit');
      expect(p.account, isNull);
      expect(p.reference, isNull);
      expect(p.merchantName, 'Zomato');
    });
  });

  group('TemplateRule', () {
    TemplateRule ruleFrom(String body, FieldProposal p, String id) {
      final v = validateProposal(body, p, parserId: 'llm:test');
      expect(v.observation.status, ObservationStatus.parsed);
      return TemplateRule.compile(
          id: id, body: body, spans: v.spans, direction: v.observation.direction!);
    }

    test('one confirmed UPI message parses the whole format', () {
      final rule = ruleFrom(upiA, goodA, 'hdfc-cc-upi');
      final o = rule.apply(upiB)!;
      expect(o.status, ObservationStatus.parsed);
      expect(o.parser, 'rule:hdfc-cc-upi');
      expect(o.amountMinor, 129950);
      expect(o.direction, Direction.debit);
      expect(o.accountLast4, '9876');
      expect(o.reference, '698765432109');
      expect(o.counterparty, 'swiggy@icici');
      expect(rule.apply(cardC), isNull);
    });

    test('upper-case merchant names of any length', () {
      final rule = ruleFrom(
          cardC,
          const FieldProposal(
              amount: '250', direction: 'debit', account: '5678', counterparty: 'ZOMATO LIMITED'),
          'hdfc-card');
      final o = rule.apply(cardD)!;
      expect(o.amountMinor, 102040);
      expect(o.counterparty, 'UBER INDIA SYSTEMS');
      expect(o.accountLast4, '5678');
    });

    test('json round trip keeps behaviour', () {
      final rule = ruleFrom(upiA, goodA, 'r1');
      final back = TemplateRule.fromJson(rule.toJson());
      expect(back.apply(upiB)!.toJson(), rule.apply(upiB)!.toJson());
    });

    test('misaligned span is refused rather than guessed', () {
      expect(
        () => TemplateRule.compile(
          id: 'bad',
          body: cardC,
          // "ZOMATO" is only part of the "ZOMATO LIMITED" token.
          spans: {
            SmsField.amount: const FieldSpan(9, 12),
            SmsField.counterparty: FieldSpan(cardC.indexOf('ZOMATO'), cardC.indexOf('ZOMATO') + 6),
          },
          direction: Direction.debit,
        ),
        throwsA(isA<RuleCompileError>()),
      );
    });
  });
}
