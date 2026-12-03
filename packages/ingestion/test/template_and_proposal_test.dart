// Synthetic, HDFC-style messages invented for tests. Not real bank formats.
import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

const upiA =
    'Rs.450.00 debited from your HDFC Bank Credit Card XX1234 to '
    'zomato.payu@hdfcbank on 01-12-26. UPI Ref 612345678901. Not you? Call 18002586161';
const upiB =
    'Rs.1,299.50 debited from your HDFC Bank Credit Card XX9876 to '
    'swiggy@icici on 02-12-26. UPI Ref 698765432109. Not you? Call 18002586161';
const cardC =
    'Spent Rs.250 On HDFC Bank Card 5678 At ZOMATO LIMITED On '
    '2026-12-01:14:49:45. Not You? Call 18002586161';
const cardD =
    'Spent Rs.1,020.40 On HDFC Bank Card 5678 At UBER INDIA SYSTEMS On '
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
      expect(upiA.substring(v.spans[Field.amount]!.start, v.spans[Field.amount]!.end), '450.00');
    });

    test('"450" is located on the Rs.450.00 token, not elsewhere', () {
      final v = validateProposal(
        upiA,
        const FieldProposal(amount: 'Rs 450', direction: 'debit'),
        parserId: 'llm:test',
      );
      expect(v.observation.amountMinor, 45000);
      expect(v.spans[Field.amount]!.start, 3);
    });

    test('hallucinated amount goes to review', () {
      final v = validateProposal(
        upiA,
        const FieldProposal(amount: '500.00', direction: 'debit'),
        parserId: 'llm:test',
      );
      expect(v.observation.status, ObservationStatus.needsReview);
      expect(v.observation.amountMinor, isNull);
    });

    test('amount found in text but not an Rs amount goes to review', () {
      // "1234" is in the message (card digits) but is not a money amount.
      final v = validateProposal(
        upiA,
        const FieldProposal(amount: '1234', direction: 'debit'),
        parserId: 'llm:test',
      );
      expect(v.observation.status, ObservationStatus.needsReview);
      expect(v.observation.reason, 'model amount disagrees with text');
      expect(v.observation.amountChecked, isFalse);
    });

    test('amountChecked: set only when the amount passed the text check', () {
      ValidatedProposal v(FieldProposal p) => validateProposal(upiA, p, parserId: 'llm:test');
      expect(v(goodA).observation.amountChecked, isTrue);
      // Kind or direction in doubt, amount checked: usable under a user decision.
      final failed = v(const FieldProposal(amount: '450.00', direction: 'debit', kind: 'failed')).observation;
      expect(failed.status, ObservationStatus.needsReview);
      expect(failed.amountChecked, isTrue);
      expect(v(const FieldProposal(amount: '450.00', direction: 'credit')).observation.amountChecked, isTrue);
      expect(v(const FieldProposal(amount: '9900', direction: 'debit')).observation.amountChecked, isFalse);
      expect(parseGenericSms(upiA).amountChecked, isTrue);
      // JSON keeps it only when it differs from status == parsed.
      expect(failed.toJson()['amountChecked'], isTrue);
      expect(v(goodA).observation.toJson().containsKey('amountChecked'), isFalse);
      expect(Observation.fromJson(failed.toJson()).amountChecked, isTrue);
    });

    test('direction must be backed by a keyword', () {
      final v = validateProposal(
        upiA,
        const FieldProposal(amount: '450.00', direction: 'credit'),
        parserId: 'llm:test',
      );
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
        parserId: 'llm:test',
      );
      expect(v.observation.status, ObservationStatus.parsed);
      expect(v.observation.reference, isNull);
      expect(v.observation.counterparty, isNull);
      expect(v.observation.merchantSuggestion, isNull);
      expect(v.dropped, containsAll(['reference', 'counterparty']));
    });

    test('OTP messages stay ignored whatever the model says', () {
      final v = validateProposal(
        'Rs 999.00 txn OTP is 123456. Do not share.',
        const FieldProposal(amount: '999.00', direction: 'debit'),
        parserId: 'llm:test',
      );
      expect(v.observation.status, ObservationStatus.ignored);
    });

    test('merchant name must come from the counterparty text', () {
      final v = validateProposal(
        upiA,
        const FieldProposal(
          amount: '450.00',
          direction: 'debit',
          counterparty: 'zomato.payu@hdfcbank',
          merchantName: 'Swiggy',
        ),
        parserId: 'llm:test',
      );
      expect(v.observation.status, ObservationStatus.parsed);
      expect(v.observation.merchantSuggestion, isNull);
      expect(v.dropped, contains('merchant_name'));
    });

    test('a store-id UPI id is named from its letters; the category is display only', () {
      const body =
          'Sent Rs.900.00\nFrom HDFC Bank A/C *1111\nTo trendwear.40961234@hdfcbank\nOn 02/12/26\nRef 534512349876';
      FieldProposal p({String? name, String? category}) => FieldProposal(
        amount: '900.00',
        direction: 'debit',
        kind: 'transaction',
        account: '1111',
        reference: '534512349876',
        counterparty: 'trendwear.40961234@hdfcbank',
        merchantName: name,
        category: category,
      );
      final v = validateProposal(
        body,
        p(name: 'Trendwear', category: 'shopping'),
        parserId: 'ai:t',
      );
      expect(v.observation.merchantSuggestion, 'Trendwear');
      expect(v.observation.categorySuggestion, 'shopping');
      expect(v.dropped, isEmpty);
      // FieldProposal lower-cases the category; an unknown one is dropped,
      // and neither changes what is posted.
      final upper = validateProposal(
        body,
        FieldProposal.fromJson({...?_json(p()), 'category': 'Shopping'}),
        parserId: 'ai:t',
      );
      expect(upper.observation.categorySuggestion, 'shopping');
      final odd = validateProposal(
        body,
        p(name: 'Trend Wear', category: 'fashion'),
        parserId: 'ai:t',
      );
      expect(odd.observation.categorySuggestion, isNull);
      expect(odd.observation.merchantSuggestion, 'Trend Wear');
      expect(odd.dropped, ['category']);
      expect(odd.observation.movesMoney, isTrue);
      expect(odd.observation.amountMinor, v.observation.amountMinor);
      // A name that is not in the counterparty is still dropped.
      expect(validateProposal(body, p(name: 'Westwear'), parserId: 'ai:t').observation.merchantSuggestion, isNull);
    });

    test('model alone saying failed on a completed payment goes to review', () {
      final v = validateProposal(
        upiA,
        const FieldProposal(amount: '450.00', direction: 'debit', kind: 'failed'),
        parserId: 'llm:test',
      );
      expect(v.observation.status, ObservationStatus.needsReview);
      expect(v.observation.kind, ObservationKind.transaction);
      expect(v.observation.reason, 'model says failed, text does not');
    });

    test('text saying failed/will be debited is never posted, whatever the model says', () {
      for (final body in [
        'Your UPI txn of Rs.300.00 to swiggy@icici from A/c XX5678 failed on 01-12-26.',
        'Your HDFC Bank Card 9876 will be debited Rs.649.00 on 05-12-26 towards NETFLIX.',
      ]) {
        final amt = body.contains('300') ? '300.00' : '649.00';
        final v = validateProposal(
          body,
          FieldProposal(amount: amt, direction: 'debit', kind: 'transaction'),
          parserId: 'llm:test',
        );
        expect(v.observation.movesMoney, isFalse, reason: body);
        expect(v.observation.kind,
            body.contains('failed') ? ObservationKind.failed : ObservationKind.upcoming, reason: body);
      }
    });

    test('will-be-deducted mandate is an upcoming item', () {
      final v = validateProposal(
        'E-Mandate! Rs.5000.00 will be deducted on 07/03/26 For Acme Invest SIP',
        const FieldProposal(amount: '5000.00', direction: 'debit', kind: 'transaction'),
        parserId: 'llm:test',
      );
      expect(v.observation.kind, ObservationKind.upcoming);
      expect(v.observation.status, ObservationStatus.parsed);
      expect(v.observation.amountMinor, 500000);
      expect(v.observation.movesMoney, isFalse);
    });

    test('a due reminder with no payment verb is upcoming; the model said transaction, so a person checks', () {
      final v = validateProposal(
        'Rs.5000.00 is due on 07/03/26 for Acme Invest SIP. Please keep funds ready.',
        const FieldProposal(amount: '5000.00', direction: 'debit', kind: 'transaction'),
        parserId: 'llm:test',
      );
      expect(v.observation.kind, ObservationKind.upcoming);
      expect(v.observation.status, ObservationStatus.needsReview);
      expect(v.observation.amountMinor, 500000);
      expect(v.observation.reason, startsWith('not a completed transaction'));
      expect(v.observation.movesMoney, isFalse);
    });

    test('upcoming overrule still posts a plainly completed mandate', () {
      final v = validateProposal(
        'UPI Mandate: Sent Rs.199.00 from HDFC Bank A/c 1111 To Acme Music 05/03/26 Ref 498765432109',
        const FieldProposal(amount: '199.00', direction: 'debit', kind: 'upcoming'),
        parserId: 'llm:test',
      );
      expect(v.observation.status, ObservationStatus.parsed);
      expect(v.observation.kind, ObservationKind.transaction);
      expect(v.observation.direction, Direction.debit);
      expect(v.observation.amountMinor, 19900);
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
      return TemplateRule.compile(id: id, body: body, spans: v.spans, direction: v.observation.direction!);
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
          amount: '250',
          direction: 'debit',
          account: '5678',
          counterparty: 'ZOMATO LIMITED',
        ),
        'hdfc-card',
      );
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
      final z = cardC.indexOf('ZOMATO');
      expect(
        () => TemplateRule.compile(
          id: 'bad',
          body: cardC,
          // "OMATO" starts inside the word "ZOMATO".
          spans: {Field.amount: const FieldSpan(9, 12), Field.counterparty: FieldSpan(z + 1, z + 6)},
          direction: Direction.debit,
        ),
        throwsA(isA<RuleCompileError>()),
      );
    });

    test('a debit rule never matches a credit with the same layout', () {
      const debit =
          'Sent Rs.140.00\nFrom HDFC Bank A/C *7709\nTo REKHA MANOHAR\nOn 30/11/26\n'
          'Ref 612345678901\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808';
      const credit =
          'Received Rs.140.00\nFrom HDFC Bank A/C *7709\nTo REKHA MANOHAR\nOn 30/11/26\n'
          'Ref 612345678901\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808';
      final rule = ruleFrom(
        debit,
        const FieldProposal(
          amount: '140.00',
          direction: 'debit',
          account: '7709',
          reference: '612345678901',
          counterparty: 'REKHA MANOHAR',
        ),
        'upi-sent',
      );
      expect(rule.apply(credit), isNull);
      expect(templateSignature(debit), isNot(templateSignature(credit)));
    });

    test('random link slugs and masked IDs do not split a format', () {
      String card(String slug, String acct) =>
          'A transaction of Rs. 766.00 was made using your HDFC Bank Card $acct at '
          'blinkit.rzp@hdfcbank via UPI 612300004402 on 21/11/26 at 12:26. Not you? '
          'Block your Card: https://1.hdfc.bank.in/HDFCBK/s/$slug or SMS BLOCK 9732';
      expect(templateSignature(card('smpl0003', 'XX1234')), templateSignature(card('smpl0004', 'XX9876')));
    });

    test('account digits inside an XX1234 token', () {
      const b = 'Rs 10.00 debited from A/c XX1234 on 01-12-26';
      final rule = ruleFrom(
        b,
        const FieldProposal(amount: '10.00', direction: 'debit', account: '1234'),
        'r',
      );
      expect(rule.apply('Rs 99.00 debited from A/c XX5678 on 02-12-26')!.accountLast4, '5678');
    });

    test('names of any shape share one format', () {
      String sent(String to) =>
          'Sent Rs.140.00\nFrom HDFC Bank A/C *7709\nTo $to\n'
          'On 30/11/26\nRef 612345678901\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808';
      final names = ['REKHA MANOHAR', 'Zomato Ltd', 'MR. RAHUL K', 'SWIGGY'];
      final sigs = names.map((n) => templateSignature(sent(n))).toSet();
      expect(sigs, hasLength(1));
      final rule = ruleFrom(
        sent('REKHA MANOHAR'),
        const FieldProposal(
          amount: '140.00',
          direction: 'debit',
          account: '7709',
          counterparty: 'REKHA MANOHAR',
        ),
        'upi-sent',
      );
      for (final n in names) {
        expect(rule.apply(sent(n))?.counterparty, n, reason: n);
      }
    });
  });

  group('card wording', () {
    const card =
        'A transaction of Rs. 766.00 was made using your HDFC Bank Acme Plus '
        'Credit Card at blinkit.rzp@hdfcbank via UPI 612300004402 on 21/11/26 at 12:26. '
        'Not you? Block your Card: https://1.hdfc.bank.in/HDFCBK/s/smpl0003 or SMS BLOCKPCC 9732';

    test('"transaction ... was made using your card" is debit evidence', () {
      final v = validateProposal(
        card,
        const FieldProposal(
          amount: '766.00',
          direction: 'debit',
          reference: '612300004402',
          counterparty: 'blinkit.rzp@hdfcbank',
        ),
        parserId: 't',
      );
      expect(v.observation.status, ObservationStatus.parsed, reason: v.observation.reason);
      expect(v.observation.direction, Direction.debit);
    });

    test('but not credit evidence', () {
      final v = validateProposal(
        card,
        const FieldProposal(amount: '766.00', direction: 'credit'),
        parserId: 't',
      );
      expect(v.observation.status, isNot(ObservationStatus.parsed));
    });

    test('the generic parser agrees', () {
      final o = parseGenericSms(card);
      expect(o.direction, Direction.debit);
      expect(o.amountMinor, 76600);
    });
  });

  group('account context', () {
    const upiCard =
        'A transaction of Rs. 270.00 was made using your HDFC Bank Acme Plus Credit '
        'Card at me10000001 mairtel via UPI 612300004401 on 06/11/26 at 23:25. Not you?';

    test('digits inside a UPI id are not an account number', () {
      final v = validateProposal(
        upiCard,
        const FieldProposal(amount: '270.00', direction: 'debit', account: 'me10000001'),
        parserId: 't',
      );
      expect(v.observation.accountLast4, isNull);
      expect(v.dropped, contains('account'));
    });

    for (final (body, acc) in [
      ('Sent Rs.10.00\nFrom HDFC Bank A/C *7709\nTo X', '*7709'),
      ('Sent Rs.10.00\nFrom HDFC Bank A/C *7709\nTo X', '7709'),
      ('Spent Rs.119 From HDFC Bank Card x1469 At SPOTIFY SI', 'x1469'),
      ('Rs 10.00 debited from A/c XX1234 on 01-12-26', 'XX1234'),
      ('INR 5.00 deposited in HDFC Bank A/c XX7709 on 30-NOV-26', 'XX7709'),
    ]) {
      test('accepts "$acc"', () {
        final v = validateProposal(
          body,
          FieldProposal(
            amount: RegExp(r'[0-9]+\.[0-9]+|(?<=Rs\.)[0-9]+').firstMatch(body)!.group(0),
            direction: body.contains('deposited') ? 'credit' : 'debit',
            account: acc,
          ),
          parserId: 't',
        );
        expect(v.observation.accountLast4, isNotNull, reason: v.dropped.join(','));
      });
    }
  });

  group('more card wording', () {
    test('"used on ... Card at" is a debit', () {
      const b = 'Rs 199.00 used on HDFC Bank ACME Card at AMAZON INDIA CYBS SI on 13/11/26 22:27.Not You?';
      expect(parseGenericSms(b).direction, Direction.debit);
    });
    test('"AutoPay (E-mandate) Successful!" is a debit', () {
      const b = 'AutoPay (E-mandate) Successful!\nFor Amazon\nCurrent Txn Amt: INR199.00\nDate:13/11/2026';
      expect(parseGenericSms(b).direction, Direction.debit);
    });
    test('an AutoPay reminder is still not posted', () {
      const b =
          'AutoPay (E-mandate) Reminder!\nYour Amazon Amt\nINR 199.00 will be deducted from '
          'HDFC Bank Credit Card xx1287\nON: 13/11/2026';
      final v = validateProposal(
        b,
        const FieldProposal(amount: '199.00', direction: 'debit'),
        parserId: 't',
      );
      expect(v.observation.movesMoney, isFalse);
      expect(v.observation.kind, ObservationKind.upcoming);
    });
  });
}

Map<String, Object?>? _json(FieldProposal p) => {
  'amount': p.amount,
  'direction': p.direction,
  'kind': p.kind,
  'account': p.account,
  'reference': p.reference,
  'counterparty': p.counterparty,
};
