import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

import 'golden_signatures_test.dart' show golden;

const sent =
    'UPI Mandate:\nSent Rs.299.00\nfrom HDFC Bank A/c 4455\nTo Streamly Media\n02/12/26\n'
    'Ref 523498761234\nNot You? Call 18002586161';

FieldProposal ai({String kind = 'transaction', String payee = 'Streamly Media', String? category}) => FieldProposal(
  amount: '299.00',
  direction: 'debit',
  kind: kind,
  account: '4455',
  reference: '523498761234',
  counterparty: payee,
  merchantName: payee,
  category: category,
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
    // They agree on amount and direction: the amount counts as checked.
    expect(o.amountChecked, isTrue);
    // The model's display fields stay on the held reading.
    final named = resolveReading(sent, RuleBook([ruleFor(sent)]), ai: ai(payee: 'Media', category: 'subscriptions'));
    expect(named.merchantSuggestion, 'Media');
    expect(named.categorySuggestion, 'subscriptions');
  });

  test('a reading that fails validation falls back to a confirmed rule', () {
    expect(resolveReading(sent, RuleBook(), ai: ai(kind: 'other')).status, ObservationStatus.needsReview);
    final o = resolveReading(sent, RuleBook([ruleFor(sent)]), ai: ai(kind: 'other'));
    expect(o.parser, 'rule:r');
    expect(o.status, ObservationStatus.parsed);
  });

  group('a model reading with no usable amount never withdraws a reading that had one', () {
    // Unparseable model text reaches resolveReading as an empty proposal.
    final cases = {
      'bad JSON': FieldProposal.fromJson(parseModelJson('```json\n{"amount": "299.00", "direction": "deb') ?? const {}),
      'amount not in the message': const FieldProposal(amount: '2990000', direction: 'debit', kind: 'transaction'),
      'amount disagrees with the text': const FieldProposal(amount: '4455', direction: 'debit', kind: 'transaction'),
      // Digits doubled past any real amount: must not throw.
      '20-digit number': FieldProposal.fromJson(
          parseModelJson('{"amount": 99999999999999999999, "direction": "debit", "kind": "transaction"}')!),
      '20-digit string': const FieldProposal(amount: '99999999999999999999', direction: 'debit', kind: 'transaction'),
      '16-digit string': const FieldProposal(amount: '9999999999999999', direction: 'debit', kind: 'transaction'),
      // Same amount, no direction: nothing against the basic reading.
      'no direction': const FieldProposal(amount: '299.00', kind: 'transaction'),
      'direction neither debit nor credit': const FieldProposal(amount: '299.00', direction: 'sent', kind: 'transaction'),
      // The validator overrules "upcoming" when the text has no future wording.
      'upcoming without future wording': const FieldProposal(amount: '9999.0.0', direction: 'debit', kind: 'upcoming'),
    };
    for (final MapEntry(key: name, value: p) in cases.entries) {
      test('$name: the basic parser\'s reading stands, unverified', () {
        final before = resolveReading(sent, RuleBook());
        expect(before.status, ObservationStatus.parsed);
        final o = resolveReading(sent, RuleBook(), ai: p, model: 'g');
        expect(o.status, ObservationStatus.parsed);
        expect(o.parser, genericParserId);
        expect(o.amountMinor, before.amountMinor);
        expect(o.direction, before.direction);
      });
      test('$name: a confirmed rule\'s reading stands', () {
        final o = resolveReading(sent, RuleBook([ruleFor(sent)]), ai: p, model: 'g');
        expect(o.parser, 'rule:r');
        expect(o.status, ObservationStatus.parsed);
      });
    }

    test('the model saying "not a payment" still holds it for a person, with or without an amount', () {
      expect(resolveReading(sent, RuleBook(), ai: ai(kind: 'other')).status, ObservationStatus.needsReview);
      for (final k in ['other', 'balance', 'failed', 'reversal']) {
        final o = resolveReading(sent, RuleBook(), ai: FieldProposal(kind: k), model: 'g');
        expect(o.status, ObservationStatus.needsReview, reason: k);
        expect(o.parser, 'ai:g', reason: k);
      }
    });

    test('a direction the text does not back is a disagreement: review', () {
      final o = resolveReading(sent, RuleBook(),
          ai: const FieldProposal(amount: '299.00', direction: 'credit', kind: 'transaction'), model: 'g');
      expect(o.status, ObservationStatus.needsReview);
      expect(o.parser, 'ai:g');
    });

    test('"upcoming" with future wording and a garbled amount stays out of the total', () {
      const later = 'Rs.299.00 will be debited from A/c 4455 on 05-12-26 towards Streamly Media';
      final o = resolveReading(later, RuleBook(),
          ai: const FieldProposal(amount: '99999999999999999999', direction: 'debit', kind: 'upcoming'), model: 'g');
      expect(o.movesMoney, isFalse);
      expect(o.parser, 'ai:g');
    });

    test('a long amount in the message itself never throws', () {
      const long = 'Rs.299.00 debited from A/c 4455 to Streamly Media. Ref Rs.99999999999999999999';
      expect(() => validateProposal(long, const FieldProposal(amount: '299.00', direction: 'debit'), parserId: 'x'),
          returnsNormally);
      for (final n in ['9999999999999999', '99999999999999999999']) {
        final huge = 'Rs.$n debited from A/c 4455 to Streamly Media';
        expect(parseGenericSms(huge).status, ObservationStatus.needsReview, reason: n);
        expect(() => resolveReading(huge, RuleBook([ruleFor(sent)]), ai: FieldProposal(amount: n, direction: 'debit')),
            returnsNormally, reason: n);
      }
    });

    test('with no reading to keep, the validator\'s reason stays', () {
      const two = 'Rs.299.00 and Rs.100.00 debited from A/c 4455';
      expect(resolveReading(two, RuleBook()).status, ObservationStatus.needsReview);
      final o = resolveReading(two, RuleBook(), ai: const FieldProposal(), model: 'g');
      expect(o.status, ObservationStatus.needsReview);
      expect(o.parser, 'ai:g');
    });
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

  group('a confirmed rule never posts a message the text says is not completed', () {
    // SYNTHETIC: a format confirmed from an executed e-mandate; "executed" and
    // "registered" are both free words, so the same rule reads both.
    const executed = 'e-mandate of Rs.199.00 towards ACME MUSIC is successfully executed';
    const registered = 'e-mandate of Rs.199.00 towards ACME MUSIC is successfully registered';
    TemplateRule mandateRule() {
      final a = executed.indexOf('199.00');
      return TemplateRule.compile(
        id: 'm',
        body: executed,
        spans: {Field.amount: FieldSpan(a, a + 6)},
        direction: Direction.debit,
      );
    }

    test('the rule reads both messages', () {
      expect(mandateRule().apply(registered), isNotNull);
    });

    test('no model reading: needs review as upcoming', () {
      final o = resolveReading(registered, RuleBook([mandateRule()]));
      expect(o.status, ObservationStatus.needsReview);
      expect(o.kind, ObservationKind.upcoming);
      expect(o.reason, startsWith('not a completed transaction'));
      expect(o.movesMoney, isFalse);
    });

    test('model reading that fails validation: needs review as upcoming', () {
      final o = resolveReading(registered, RuleBook([mandateRule()]),
          ai: const FieldProposal(amount: '42.00', direction: 'debit', kind: 'transaction'));
      expect(o.status, ObservationStatus.needsReview);
      expect(o.kind, ObservationKind.upcoming);
      expect(o.reason, startsWith('not a completed transaction'));
    });

    test('every rule reading path holds it: RuleBook.parse, match, reparseIfStale', () {
      final book = RuleBook([mandateRule()]);
      for (final o in [
        book.parse(registered),
        book.match(registered)!.$2,
        reparseIfStale(registered, parseGenericSms(executed), book)!,
      ]) {
        expect(o.status, ObservationStatus.needsReview);
        expect(o.kind, ObservationKind.upcoming);
        expect(o.reason, startsWith('not a completed transaction'));
        expect(o.parser, 'rule:m');
      }
      expect(book.parse(executed).movesMoney, isTrue);
    });

    test('ignore rules are unaffected', () {
      final book = RuleBook([TemplateRule.ignore(id: 'i', body: executed)]);
      expect(book.parse(registered).status, ObservationStatus.ignored);
      expect(book.parse(registered).reason, 'ignored format');
    });

    test('the executed message itself still reads as a payment', () {
      final o = resolveReading(executed, RuleBook([mandateRule()]));
      expect(o.status, ObservationStatus.parsed);
      expect(o.kind, ObservationKind.transaction);
    });
  });

  test('golden messages under a rule built from themselves: completed ones unaffected', () {
    var compiled = 0, stillParsed = 0;
    for (final body in golden.keys) {
      final amt = tokenize(body).where((t) => t.kind == TokenKind.amount).firstOrNull;
      if (amt == null) continue;
      final number = RegExp(amountNumber).firstMatch(amt.text);
      if (number == null) continue;
      final TemplateRule rule;
      try {
        rule = TemplateRule.compile(
          id: 'g',
          body: body,
          spans: {Field.amount: FieldSpan(amt.start + number.start, amt.start + number.end)},
          direction: creditEvidence.hasMatch(body) && !debitEvidence.hasMatch(body)
              ? Direction.credit
              : Direction.debit,
        );
      } on RuleCompileError {
        continue;
      }
      compiled++;
      final own = rule.apply(body)!;
      final o = resolveReading(body, RuleBook([rule]));
      final kind = textKind(body);
      if (kind == null) {
        // Exactly the rule's own reading, as before this fix.
        expect(o.status, ObservationStatus.parsed, reason: body);
        expect(o.kind, ObservationKind.transaction, reason: body);
        expect(o.toJson(), own.toJson(), reason: body);
        stillParsed++;
      } else {
        expect(o.status, ObservationStatus.needsReview, reason: body);
        expect(o.kind, kind, reason: body);
        // The generic parser holds the same messages back.
        expect(parseGenericSms(body).reason, startsWith('not a completed transaction'), reason: body);
      }
    }
    expect(compiled, greaterThan(60));
    expect(stillParsed, greaterThan(50));
  });
}
