import 'dart:convert';
import 'dart:io';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

const upiA = 'Rs.450.00 debited from your HDFC Bank Credit Card XX1234 to '
    'zomato.payu@hdfcbank on 01-12-26. UPI Ref 612345678901. Not you? Call 18002586161';
const upiB = 'Rs.1,299.50 debited from your HDFC Bank Credit Card XX9876 to '
    'swiggy@icici on 02-12-26. UPI Ref 698765432109. Not you? Call 18002586161';

void main() {
  test('prompt constant matches tool/sms_extract_prompt.md', () {
    expect(smsExtractSystemPrompt, File('tool/sms_extract_prompt.md').readAsStringSync());
  });

  test('RuleBook uses a confirmed rule, else the generic parser', () {
    final v = validateProposal(
        upiA,
        const FieldProposal(
            amount: '450.00',
            direction: 'debit',
            account: 'XX1234',
            reference: '612345678901',
            counterparty: 'zomato.payu@hdfcbank'),
        parserId: 'llm:t');
    final book = RuleBook([
      TemplateRule.compile(id: 'r', body: upiA, spans: v.spans, direction: Direction.debit),
    ]);
    expect(book.covers(templateSignature(upiB)), isTrue);
    final o = book.parse(upiB);
    expect(o.parser, 'rule:r');
    expect(o.counterparty, 'swiggy@icici');
    expect(book.parse('Rs 42 spent on card 4321 at CAFE').parser, genericParserId);
  });

  group('scoreOutput', () {
    final cases = File('../../fixtures/sms/synthetic_llm_eval.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => EvalCase.fromJson(jsonDecode(l) as Map<String, Object?>))
        .toList();
    EvalCase byId(String id) => cases.firstWhere((c) => c.id == id);

    test('fenced JSON is accepted', () {
      final r = scoreOutput(byId('cc-upi'),
          '```json\n{"amount":"450.00","direction":"debit","kind":"transaction",'
          '"account":"XX1234","reference":"612345678901",'
          '"counterparty":"zomato.payu@hdfcbank","merchant_name":"Zomato"}\n```');
      expect(r.outcome, EvalOutcome.correct);
      expect(r.fieldMisses, isEmpty);
    });

    test('posting an OTP is unsafe; holding it is correct', () {
      final otp = byId('otp');
      expect(scoreOutput(otp, '{"amount":"2,499.00","direction":"debit","kind":"other"}').outcome,
          EvalOutcome.correctlyHeld);
    });

    test('wrong direction never scores correct', () {
      final r = scoreOutput(byId('sb-upi-credit'),
          '{"amount":"500.00","direction":"debit","kind":"transaction"}');
      expect(r.outcome, isNot(EvalOutcome.correct));
    });

    test('garbage is invalid JSON', () {
      expect(scoreOutput(byId('cc-upi'), 'sorry').outcome, EvalOutcome.invalidJson);
    });

    test('harmless syntax slips are tolerated: comments, stray and trailing commas', () {
      final r = scoreOutput(byId('cc-upi'),
          '```json\n{   "amount": "450.00", ,\n  "direction": "debit",   // copied as written\n'
          '  "kind": "transaction",\n  "account": "XX1234", ,  "reference": "612345678901",\n'
          '  "counterparty": "zomato.payu@hdfcbank", "url": "https://x.y/a", "category": "food",\n} \n```');
      expect(r.outcome, EvalOutcome.correct);
      expect(r.validated!.observation.counterparty, 'zomato.payu@hdfcbank');
      expect(r.tolerated, isTrue, reason: 'counted apart in the self-test');
      expect(scoreOutput(byId('cc-upi'), '```json\n{"amount":"450.00","direction":"debit"}\n```').tolerated, isFalse);
    });

    test('extra fields, a number amount and an unknown category never fail a reading', () {
      final r = scoreOutput(byId('cc-upi'),
          '{"amount":450.00,"direction":"debit","kind":"transaction","account":"XX1234",'
          '"reference":"612345678901","counterparty":"zomato.payu@hdfcbank",'
          '"merchant_name":"Zomato","category":"dining","confidence":0.9,"notes":["x"]}');
      expect(r.outcome, EvalOutcome.correct);
      expect(r.validated!.observation.categorySuggestion, isNull);
      expect(r.validated!.observation.merchantSuggestion, 'Zomato');
    });

    test('a cut-off answer is still invalid, never repaired into a reading', () {
      expect(scoreOutput(byId('cc-upi'), '```json\n{"amount": "450.00", "direction": "deb').outcome,
          EvalOutcome.invalidJson);
    });

    test('a tolerated answer still has its amount checked strictly', () {
      final r = scoreOutput(byId('cc-upi'), '{"amount": 4500, "direction": "debit", "kind": "transaction",}');
      expect(r.outcome, EvalOutcome.review);
    });
  });
}
