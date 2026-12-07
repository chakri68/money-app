// All message bodies in this file are synthetic test data, not real SMS.
import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

Observation validate(String body, FieldProposal p) => validateProposal(body, p, parserId: 'llm:test').observation;

void main() {
  group('via a mandate (read by code from the text)', () {
    SourceMessage msg(String body) => SourceMessage(
      id: 'sms:1',
      source: MessageSource.sms,
      sender: 'XX-TESTBK',
      senderKey: 'TESTBK',
      sentAt: DateTime(2026, 12, 5, 6),
      receivedAt: DateTime(2026, 12, 5, 6),
      body: body,
    );
    const reading = Observation(status: ObservationStatus.parsed, parser: 'rule:r1', amountMinor: 19900);

    test('mandate and AutoPay debits are marked; a set-up footer is not', () {
      for (final body in [
        'UPI Mandate: Sent Rs.199.00 from A/c XX1234 To Acme Music on 05-12-26 (sample)',
        'AutoPay (E-mandate) Successful! Txn Amt: INR199.00 for Acme Music (sample)',
        'Rs 199.00 debited via E-Mandate to Acme Music (sample)',
        'Rs.199.00 debited towards Standing Instruction for Acme Insurance (sample)',
        'Rs.1500.00 debited from A/c XX1234 for NACH DR ACME FINANCE (sample)',
        'ACH D- ACME MUTUAL FUND-ACMEMF00012345678',
        'Rs 1500 debited via e-NACH to Acme Finance (sample)',
        'ECS/ACME INSURANCE/000123 (sample)',
        'Rs 1500 debited via eNACH to Acme Finance (sample)',
        'ENACH DR ACME FINANCE LTD (sample)',
        'NACH_DR_ACME FINANCE_UMRN0001 (sample)',
        'NACHDR ACME FINANCE (sample)',
        'ACH DR ACME INSURANCE (sample)',
        'ECS DEBIT ACME INSURANCE (sample)',
        'Rs 800 debited from A/c XX1234 towards ECS for Acme Insurance (sample)',
      ]) {
        expect(reading.withMessage(msg(body)).viaMandate, isTrue, reason: body);
      }
      for (final body in [
        'Rs.199.00 spent on Card XX2391 at Acme Store (sample)',
        'Card bill paid. Set up AutoPay to never miss a due date (sample)',
        'Rs 500 paid. Register e-mandate for easy payments (sample)',
        'Your AutoPay reminder: Rs 199 will be debited tomorrow (sample)',
        // Words that only contain the letters.
        'Rs 199 spent at Each Day Mart, Beach Road; reach us at Tech Specs (sample)',
        'Rs 199 spent at NACHO HUT and ACHIEVERS ACADEMY (sample)',
        'Rs 199 paid to Nachiket for Ganache cake (sample)',
        // Shops called ECS or ACH.
        'Rs 4999 spent on Card XX2391 at ECS COMPUTERS (sample)',
        'Rs 250 paid to ACH Store via UPI (sample)',
        // A bounced mandate debit and its charge.
        'NACH RTN CHGS ACME FINANCE (sample)',
        'Rs 590 debited for ACH debit return charges (sample)',
        'Your ECS of Rs 1500 to Acme Finance bounced: insufficient funds (sample)',
        'NACH debit of Rs 1500 dishonoured (sample)',
      ]) {
        expect(reading.withMessage(msg(body)).viaMandate, isFalse, reason: body);
      }
    });

    test('stored only when true; older readings encode the same; kept by withContext', () {
      expect(reading.toJson().containsKey('mandate'), isFalse);
      final marked = reading.withMessage(msg('UPI Mandate: Sent Rs.199.00 (sample)'));
      expect(marked.toJson()['mandate'], isTrue);
      expect(Observation.fromJson(marked.toJson()).viaMandate, isTrue);
      expect(Observation.fromJson(reading.toJson()).toJson(), reading.toJson());
      expect(marked.withContext(occurredAt: DateTime(2026)).viaMandate, isTrue);
    });

    test('the rail the text names (T20): read by code, stored only when set, kept by withContext', () {
      expect(
        reading.withMessage(msg('Sent Rs.140.00 From Bank A/C *1234 To REKHA Ref 512345678901 (sample)')).rail,
        PayRail.account,
      );
      expect(reading.withMessage(msg('Rs.140 paid to VPA rekha@okexample (sample)')).rail, PayRail.upi);
      expect(reading.withMessage(msg('Rs.2000 withdrawn at ATM from A/c *1234 (sample)')).rail, PayRail.other);
      expect(reading.withMessage(msg('Hello (sample)')).rail, isNull);
      expect(reading.toJson().containsKey('rail'), isFalse);
      final marked = reading.withMessage(msg('Rs.140 sent by UPI (sample)'));
      expect(marked.toJson()['rail'], 'upi');
      expect(Observation.fromJson(marked.toJson()).rail, PayRail.upi);
      expect(Observation.fromJson({...marked.toJson(), 'rail': 'newer'}).rail, isNull);
      expect(marked.withContext(occurredAt: DateTime(2026)).rail, PayRail.upi);
    });
  });

  group('legacy json', () {
    test('amountChecked absent: derived from status (parsed only)', () {
      expect(Observation.fromJson({'status': 'parsed', 'parser': 'ai:g', 'amountMinor': 1}).amountChecked, isTrue);
      expect(
        Observation.fromJson({'status': 'needsReview', 'parser': 'ai:g', 'amountMinor': 1}).amountChecked,
        isFalse,
      );
    });

    test('a held reading from before kinds loads as upcoming and is not parsed', () {
      final o = Observation.fromJson({
        'status': 'needsReview',
        'parser': 'ai:g',
        'amountMinor': 600000,
        'currency': 'INR',
        'direction': 'debit',
        'reason': 'not a completed transaction (upcoming)',
      });
      expect(o.kind, ObservationKind.upcoming);
      expect(o.status, ObservationStatus.needsReview);
      expect(o.occurredAt, isNull);
      expect(o.institutionId, isNull);
      expect(o.source, isNull);
    });

    test('a legacy parsed debit is a transaction; a legacy ignored one is other', () {
      final debit = Observation.fromJson({
        'status': 'parsed',
        'parser': 'generic-v0',
        'amountMinor': 4200,
        'direction': 'debit',
      });
      expect(debit.kind, ObservationKind.transaction);
      expect(debit.status, ObservationStatus.parsed);
      final otp = Observation.fromJson({'status': 'ignored', 'parser': 'generic-v0', 'reason': 'otp'});
      expect(otp.kind, ObservationKind.other);
    });

    test('a legacy direction hold stays a transaction', () {
      final o = Observation.fromJson({
        'status': 'needsReview',
        'parser': 'ai:g',
        'amountMinor': 4200,
        'reason': 'model direction not supported by text',
      });
      expect(o.kind, ObservationKind.transaction);
    });
  });

  test('json round trip with all new fields', () {
    final o = Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:g',
      kind: ObservationKind.failed,
      amountMinor: 30000,
      direction: Direction.debit,
      accountLast4: '5678',
      reference: '612345678901',
      counterparty: 'swiggy@icici',
      merchantSuggestion: 'Swiggy',
      occurredAt: DateTime(2026, 12, 1, 9, 30, 15),
      institutionId: 'hdfc',
      source: MessageSource.sms,
    );
    final back = Observation.fromJson(o.toJson());
    expect(back.toJson(), o.toJson());
    expect(back.kind, ObservationKind.failed);
    expect(back.occurredAt, DateTime(2026, 12, 1, 9, 30, 15));
    expect(back.institutionId, 'hdfc');
    expect(back.source, MessageSource.sms);
  });

  test('json from a newer build: unknown kind is other, unknown source is none', () {
    final o = Observation.fromJson({
      'status': 'parsed',
      'parser': 'ai:g',
      'kind': 'refund',
      'amountMinor': 100,
      'direction': 'debit',
      'source': 'chat',
    });
    expect(o.kind, ObservationKind.other);
    expect(o.source, isNull);
    expect(o.movesMoney, isFalse);
  });

  test('SourceMessage.sms keys the sender and finds the institution', () {
    final m = SourceMessage.sms(
      eventId: 7,
      sender: 'VM-HDFCBK-S',
      sentAt: DateTime(2026, 12, 1, 9, 30),
      receivedAt: DateTime(2026, 12, 1, 9, 31),
      body: 'Rs 42 spent on card 4321 at CAFE',
    );
    expect(m.id, 'sms:7');
    expect(m.source, MessageSource.sms);
    expect(m.senderKey, 'HDFCBK');
    expect(m.institutionId, 'hdfc');
    expect(m.subject, isNull);
    final unknown = SourceMessage.sms(
      eventId: 8,
      sender: 'XX-NOBANK-S',
      sentAt: DateTime(2026),
      receivedAt: DateTime(2026),
      body: 'x',
    );
    expect(unknown.institutionId, isNull);
  });

  test('withMessage copies sentAt, institution and source', () {
    final m = SourceMessage.sms(
      eventId: 7,
      sender: 'VM-HDFCBK-S',
      sentAt: DateTime(2026, 12, 1, 9, 30),
      receivedAt: DateTime(2026, 12, 1, 9, 45),
      body: 'Rs 42 spent on card 4321 at CAFE',
    );
    final o = parseGenericSms(m.body).withMessage(m);
    expect(o.occurredAt, DateTime(2026, 12, 1, 9, 30));
    expect(o.institutionId, 'hdfc');
    expect(o.source, MessageSource.sms);
    expect(o.amountMinor, 4200);
    expect(o.kind, ObservationKind.transaction);
  });

  group('validator kind', () {
    test('will-be-deducted mandate is an upcoming item', () {
      final o = validate(
        'E-Mandate! Rs.5000.00 will be deducted on 07/03/26 For Acme Invest SIP',
        const FieldProposal(amount: '5000.00', direction: 'debit', kind: 'transaction'),
      );
      expect(o.kind, ObservationKind.upcoming);
      expect(o.status, ObservationStatus.parsed);
      expect(o.amountMinor, 500000);
    });

    test('model failed plus failed text is a failed payment', () {
      final o = validate(
        'Your UPI txn of Rs.300.00 to swiggy@icici from A/c XX5678 failed on 01-12-26.',
        const FieldProposal(amount: '300.00', direction: 'debit', kind: 'failed'),
      );
      expect(o.kind, ObservationKind.failed);
      expect(o.status, ObservationStatus.parsed);
      expect(o.amountMinor, 30000);
    });

    test('reversal wording is a reversal', () {
      final o = validate(
        'Rs.300.00 debited from A/c XX5678 on 01-12-26 has been reversed.',
        const FieldProposal(amount: '300.00', direction: 'credit', kind: 'transaction'),
      );
      expect(o.kind, ObservationKind.reversal);
      expect(o.status, ObservationStatus.parsed);
    });

    test('promo the model calls other is ignored', () {
      final o = validate(
        'Get flat Rs.100 off on your next movie booking with code FLAT100. T&C apply.',
        const FieldProposal(amount: '100', kind: 'other'),
      );
      expect(o.kind, ObservationKind.other);
      expect(o.status, ObservationStatus.ignored);
    });

    test('balance the model calls balance is ignored', () {
      final o = validate(
        'Avl bal in A/c XX5678 is Rs.12,000.00 as of 01-12-26.',
        const FieldProposal(amount: '12,000.00', kind: 'balance'),
      );
      expect(o.kind, ObservationKind.balance);
      expect(o.status, ObservationStatus.ignored);
    });

    test('model failed on plainly completed text stays in review as a transaction', () {
      final o = validate(
        'Rs.450.00 debited from your Bank A/c XX1234 to zomato.payu@hdfcbank on 01-12-26.',
        const FieldProposal(amount: '450.00', direction: 'debit', kind: 'failed'),
      );
      expect(o.kind, ObservationKind.transaction);
      expect(o.status, ObservationStatus.needsReview);
      expect(o.reason, 'model says failed, text does not');
    });

    // SYNTHETIC: "charged" is not direction evidence, so nothing else in the
    // text holds the model's kind back.
    const charged = 'INR 500.00 charged on Axis Bank Credit Card XX1234 at AMAZON on 01-12-26';

    for (final k in ['failed', 'reversal']) {
      test('model alone saying $k on a real payment goes to review', () {
        final o = validate(charged, FieldProposal(amount: '500.00', direction: 'debit', kind: k));
        expect(o.status, ObservationStatus.needsReview);
        expect(o.kind, ObservationKind.transaction);
        expect(o.reason, 'model says $k, text does not');
        expect(o.movesMoney, isFalse);
      });
    }

    test('model reversal plus reversal text is a reversal', () {
      final o = validate(
        'Rs.300.00 debited from A/c XX5678 on 01-12-26 has been reversed.',
        const FieldProposal(amount: '300.00', direction: 'credit', kind: 'reversal'),
      );
      expect(o.kind, ObservationKind.reversal);
      expect(o.status, ObservationStatus.parsed);
    });

    const due = 'Rs.5000.00 is due on 07/03/26 for Acme Invest SIP. Please keep funds ready.';

    test('due reminder the model calls a transaction: upcoming, but in review (weak signal only)', () {
      final o = validate(due, const FieldProposal(amount: '5000.00', direction: 'debit', kind: 'transaction'));
      expect(o.kind, ObservationKind.upcoming);
      expect(o.status, ObservationStatus.needsReview);
      expect(o.amountMinor, 500000);
      expect(o.reason, startsWith('not a completed transaction'));
      final noKind = validate(due, const FieldProposal(amount: '5000.00', direction: 'debit'));
      expect(noKind.kind, ObservationKind.upcoming);
      expect(noKind.status, ObservationStatus.needsReview);
    });

    test('due reminder the model calls upcoming leaves review', () {
      final o = validate(due, const FieldProposal(amount: '5000.00', direction: 'debit', kind: 'upcoming'));
      expect(o.kind, ObservationKind.upcoming);
      expect(o.status, ObservationStatus.parsed);
      expect(o.amountMinor, 500000);
    });

    test('a processed payment with no known verb is never silently upcoming', () {
      final o = validate(
        'Your payment of Rs.2,000 for Card XX1234 has been processed. Total due Rs.0',
        const FieldProposal(amount: '2,000', direction: 'debit', kind: 'transaction'),
      );
      expect(o.kind, ObservationKind.upcoming);
      expect(o.status, ObservationStatus.needsReview);
      expect(o.reason, startsWith('not a completed transaction'));
    });

    test('a promo the model calls other stays ignored even with future words', () {
      final o = validate(
        'You will get Rs.100 cashback on your next movie booking. T&C apply.',
        const FieldProposal(amount: '100', kind: 'other'),
      );
      expect(o.status, ObservationStatus.ignored);
      expect(o.kind, ObservationKind.other);
    });

    test('completed debit with a collect-request phrase and a wrong model direction', () {
      final o = validate(
        'Rs.250.00 debited from A/c XX5678 for collect request from shop@ybl on 01-12-26.',
        const FieldProposal(amount: '250.00', direction: 'credit', kind: 'transaction'),
      );
      expect(o.kind, ObservationKind.transaction);
      expect(o.status, ObservationStatus.needsReview);
      expect(o.reason, 'model direction not supported by text');
    });

    test('a parsed non-transaction never looks like money moved', () {
      final o = validate(
        'Your HDFC Bank Card 9876 will be debited Rs.649.00 on 05-12-26 towards NETFLIX.',
        const FieldProposal(amount: '649.00', direction: 'debit', kind: 'upcoming'),
      );
      expect(o.kind, ObservationKind.upcoming);
      expect(o.status, ObservationStatus.parsed);
      expect(o.movesMoney, isFalse);
    });
  });

  test('generic parser: a due reminder with no payment verb is upcoming, held', () {
    final o = parseGenericSms('Rs.5000.00 is due on 07/03/26 for Acme Invest SIP. Please keep funds ready.');
    expect(o.kind, ObservationKind.upcoming);
    expect(o.status, ObservationStatus.needsReview);
    expect(o.reason, 'not a completed transaction');
    expect(textKind('Rs.250.00 debited from A/c XX5678 for collect request from shop@ybl'), isNull);
  });

  test('generic parser sets kind from text and still holds', () {
    final o = parseGenericSms('Your UPI txn of Rs.300.00 to swiggy@icici failed on 01-12-26.');
    expect(o.kind, ObservationKind.failed);
    expect(o.status, ObservationStatus.needsReview);
    expect(parseGenericSms('Rs 42 spent on card 4321 at CAFE').kind, ObservationKind.transaction);
  });

  test('an ignore rule reads as other', () {
    const b = 'Get flat Rs.100 off on your next movie booking with code FLAT100. T&C apply.';
    final o = TemplateRule.ignore(id: 'i', body: b).apply(b)!;
    expect(o.status, ObservationStatus.ignored);
    expect(o.kind, ObservationKind.other);
  });

  test('categorySuggestion round-trips and is written only when set', () {
    const o = Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:t',
      amountMinor: 100,
      categorySuggestion: 'food',
    );
    expect(Observation.fromJson(o.toJson()).categorySuggestion, 'food');
    expect(o.withContext(institutionId: 'hdfc').categorySuggestion, 'food');
    const old = Observation(status: ObservationStatus.parsed, parser: 'ai:t', amountMinor: 100);
    expect(old.toJson().containsKey('categorySuggestion'), isFalse);
    // JSON stored before the field existed still loads.
    final legacy = Observation.fromJson({
      'status': 'parsed',
      'parser': 'ai:t',
      'amountMinor': 100,
      'merchantSuggestion': 'Acme',
    });
    expect(legacy.categorySuggestion, isNull);
    expect(legacy.merchantSuggestion, 'Acme');
  });
}
