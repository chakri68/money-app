// Prompt shape and the self-test set. Every message here, in the prompt's
// examples and in fixtures/sms/synthetic_llm_eval.jsonl is SYNTHETIC
// (fictional names, fake numbers); none is real SMS content.
import 'dart:convert';
import 'dart:io';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

/// Example blocks of the prompt: (sender, sms, model answer).
List<(String, String, String)> promptExamples() {
  final ex = smsExtractSystemPrompt.split('\nExamples:\n')[1].split('\nReply with')[0];
  final block = RegExp(r'^Sender: (.*)\nSMS: ([\s\S]*?)\n(\{.*\})$', multiLine: true);
  return [for (final m in block.allMatches(ex)) (m.group(1)!, m.group(2)!, m.group(3)!)];
}

/// A correct model answer for every self-test case, written by hand.
const correctAnswers = <String, Map<String, Object?>>{
  'cc-upi': {'amount': '450.00', 'direction': 'debit', 'kind': 'transaction', 'account': 'XX1234', 'reference': '612345678901', 'counterparty': 'zomato.payu@hdfcbank', 'merchant_name': 'Zomato'},
  'sb-upi-debit': {'amount': '120.00', 'direction': 'debit', 'kind': 'transaction', 'account': '5678', 'reference': '634512345678', 'counterparty': 'RAPIDO'},
  'sb-upi-credit': {'amount': '500.00', 'direction': 'credit', 'kind': 'transaction', 'account': 'XX5678', 'reference': '633398765432', 'counterparty': 'person1@okaxis'},
  'debit-card-pos': {'amount': '1,020.40', 'direction': 'debit', 'kind': 'transaction', 'account': '4321', 'counterparty': 'UBER INDIA SYSTEMS'},
  'cc-visa-online': {'amount': '2,499.00', 'direction': 'debit', 'kind': 'transaction', 'account': '9876', 'counterparty': 'AMAZON PAY INDIA'},
  'neft-credit': {'amount': '85,000.00', 'direction': 'credit', 'kind': 'transaction', 'account': 'XX5678', 'counterparty': 'ACME TECHNOLOGIES PVT LTD'},
  'cc-bill-payment': {'amount': '18,450.00', 'direction': 'credit', 'kind': 'transaction', 'account': 'XX9876'},
  'refund': {'amount': '199.00', 'direction': 'credit', 'kind': 'transaction', 'account': '4321', 'reference': '701234567890', 'counterparty': 'SWIGGY'},
  'atm': {'amount': '2000.00', 'direction': 'debit', 'kind': 'transaction', 'account': 'XX5678'},
  'mandate-notice': {'amount': '649.00', 'direction': 'debit', 'kind': 'upcoming', 'account': '9876', 'counterparty': 'NETFLIX'},
  'otp': {'amount': null, 'direction': null, 'kind': 'other'},
  'failed-upi': {'amount': '300.00', 'direction': 'debit', 'kind': 'failed', 'account': 'XX5678', 'reference': '612398765411', 'counterparty': 'swiggy@icici'},
  'upi-mandate-sent': {'amount': '299.00', 'direction': 'debit', 'kind': 'transaction', 'account': '4455', 'reference': '523498761234', 'counterparty': 'Streamly Media'},
  'emandate-reminder': {'amount': '2500.00', 'direction': 'debit', 'kind': 'upcoming', 'counterparty': 'Brightfund Securities Private Limited'},
  'neft-credit-hyphen': {'amount': '18,250.00', 'direction': 'credit', 'kind': 'transaction', 'account': 'XX4455', 'reference': 'WXYZN98765432101', 'counterparty': 'NORTHWIND SYSTEMS LIMITED'},
  'card-txn-vpa-digits': {'amount': '412.75', 'direction': 'debit', 'kind': 'transaction', 'account': 'XX7788', 'reference': '634567890123', 'counterparty': 'cafe2041pay@hdfcbank'},
  'icici-upi-debit': {'amount': '350.00', 'direction': 'debit', 'kind': 'transaction', 'account': 'XX2468', 'reference': '634598761234', 'counterparty': 'acme.cafe@okicici', 'merchant_name': 'Acme Cafe'},
  'sbi-card-spend': {'amount': '1,249.00', 'direction': 'debit', 'kind': 'transaction', 'account': '1357', 'counterparty': 'ACME BOOKS', 'merchant_name': 'Acme Books'},
  'axis-neft-credit': {'amount': '25,000.00', 'direction': 'credit', 'kind': 'transaction', 'account': 'XX9753', 'reference': 'AXISN12345678901', 'counterparty': 'ACME SOFTWARE LTD'},
  'paytm-wallet-debit': {'amount': '60.00', 'direction': 'debit', 'kind': 'transaction', 'reference': '41234567890', 'counterparty': 'Acme Tea Stall', 'merchant_name': 'Acme Tea Stall'},
  'promo-unknown-sender': {'amount': null, 'direction': null, 'kind': 'other'},
  'upi-store-id-vpa': {'amount': '2,340.00', 'direction': 'debit', 'kind': 'transaction', 'account': '8642', 'reference': '534512349876', 'counterparty': 'trendwear.40961234@hdfcbank', 'merchant_name': 'Trendwear', 'category': 'shopping'},
  'hdfc-cc-bill': {'amount': '12,340.00', 'direction': null, 'kind': 'upcoming', 'account': 'XX2391', 'category': 'bills'},
  'icici-cc-statement': {'amount': '8,456.50', 'direction': null, 'kind': 'upcoming', 'account': 'XX2468', 'category': 'bills'},
  'sbicard-bill-reminder': {'amount': '23,999.00', 'direction': null, 'kind': 'upcoming', 'account': '1357', 'category': 'bills'},
  'axis-cc-bill': {'amount': '4,560.00', 'direction': null, 'kind': 'upcoming', 'account': 'XX9753', 'category': 'bills'},
  'card-statement-5digit': {'amount': '31,200.00', 'direction': null, 'kind': 'upcoming', 'account': '51005', 'category': 'bills'},
  'cc-bill-paid-from-bank': {'amount': '12,340.00', 'direction': 'debit', 'kind': 'transaction', 'account': 'XX1111', 'reference': '612300001111', 'category': 'bills'},
  'card-descriptor-category': {'amount': '385.00', 'direction': 'debit', 'kind': 'transaction', 'account': '2468', 'counterparty': 'RSP*GREENLEAF CAFE', 'merchant_name': 'Greenleaf Cafe', 'category': 'food'},
};

void main() {
  test('modelInput puts the sender line before the SMS', () {
    final m = SourceMessage.sms(
        eventId: 1,
        sender: 'AX-ICICIB-S',
        sentAt: DateTime(2026, 12, 1),
        receivedAt: DateTime(2026, 12, 1),
        body: 'Rs 10.00 debited\nfrom Acct XX1234');
    expect(modelInput(m), 'Sender: AX-ICICIB-S\nSMS: Rs 10.00 debited\nfrom Acct XX1234');
  });

  test('the prompt stays short enough for the phone model (longer ones garble its answers)', () {
    expect(smsExtractSystemPrompt.length, lessThanOrEqualTo(smsExtractPromptMaxChars));
  });

  test('the instructions name no bank; only the examples do', () {
    final rules = smsExtractSystemPrompt.split('\nExamples:\n')[0];
    for (final name in ['HDFC', 'ICICI', 'SBI', 'State Bank', 'Axis', 'Kotak', 'Paytm']) {
      expect(RegExp('\\b$name\\b', caseSensitive: false).hasMatch(rules), isFalse, reason: name);
    }
    expect(rules, contains('Sender:'));
  });

  test('examples come from three or more institutions, HDFC one of them', () {
    final ex = promptExamples();
    expect(ex.length, greaterThanOrEqualTo(7));
    final ids = {for (final e in ex) institutionForSender(e.$1)?.id};
    expect(ids.whereType<String>().length, greaterThanOrEqualTo(3));
    expect(ids, contains('hdfc'));
    // A non-HDFC credit and a non-HDFC card spend, and a promo.
    bool has(bool Function(String id, Map<String, Object?> j) f) => ex.any((e) {
          final id = institutionForSender(e.$1)?.id;
          return id != null && f(id, jsonDecode(e.$3) as Map<String, Object?>);
        });
    expect(has((id, j) => id != 'hdfc' && j['direction'] == 'credit' && j['kind'] == 'transaction'), isTrue);
    expect(has((id, j) => id == 'sbicard' && j['direction'] == 'debit' && j['kind'] == 'transaction'), isTrue);
    expect(ex.any((e) => (jsonDecode(e.$3) as Map)['kind'] == 'other'), isTrue);
  });

  test('examples are synthetic', () {
    final text = smsExtractSystemPrompt.split('\nExamples:\n')[1].toLowerCase();
    for (final real in ['swiggy', 'zomato', 'amazon', 'netflix', 'uber', 'flipkart', 'rapido', '18002586161']) {
      expect(text, isNot(contains(real)), reason: real);
    }
  });

  test('every example answer passes validation with nothing dropped', () {
    for (final (sender, sms, answer) in promptExamples()) {
      final j = jsonDecode(answer) as Map<String, Object?>;
      expect(j.keys, ['amount', 'direction', 'kind', 'account', 'reference', 'counterparty', 'merchant_name', 'category']);
      final v = validateProposal(sms, FieldProposal.fromJson(j), parserId: 'llm:t');
      final o = v.observation;
      expect(o.movesMoney, j['kind'] == 'transaction', reason: '$sender: ${o.reason}');
      expect(o.kind.name, j['kind'], reason: sender);
      if (j['kind'] == 'other') continue;
      expect(v.dropped, isEmpty, reason: '$sender: ${v.dropped}');
    }
  });

  test('the prompt lists every category and the schema allows exactly them', () {
    final rules = smsExtractSystemPrompt.split('\nExamples:\n')[0];
    for (final c in readingCategories) {
      expect(rules, contains('"$c"'), reason: c);
    }
    final schema = jsonDecode(File('tool/sms_extract_schema.json').readAsStringSync()) as Map<String, Object?>;
    final props = schema['properties']! as Map<String, Object?>;
    expect((props['category']! as Map)['enum'], [...readingCategories, null]);
    expect(schema['required'], contains('category'));
  });

  test('merchant_name is asked for every business, from UPI ids and card descriptors', () {
    final rules = smsExtractSystemPrompt.split('\nExamples:\n')[0];
    expect(rules, isNot(contains('when unsure')));
    // "Copy exactly" covers the money fields only; the display fields are inferred.
    expect(rules, isNot(contains('Copy every value')));
    expect(rules, contains('merchant_name and category are your own short judgement'));
    final ex = promptExamples().map((e) => jsonDecode(e.$3) as Map<String, Object?>).toList();
    // A store-id UPI id and a card descriptor, each named.
    expect(ex.any((j) => '${j['counterparty']}'.contains(RegExp(r'\.\d{6,}@')) && j['merchant_name'] != null), isTrue);
    expect(ex.any((j) => '${j['counterparty']}'.contains('*') && j['merchant_name'] != null), isTrue);
    // A person stays unnamed; every money example has a category.
    expect(ex.any((j) => '${j['counterparty']}'.contains('@') && j['merchant_name'] == null), isTrue);
    for (final j in ex) {
      if (j['kind'] != 'other') expect(readingCategories, contains(j['category']), reason: '$j');
    }
  });

  group('self-test set', () {
    final raw = File('../../fixtures/sms/synthetic_llm_eval.jsonl')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, Object?>)
        .toList();
    final cases = raw.map(EvalCase.fromJson).toList();

    test('every case has a sender; HDFC wording comes from an HDFC header', () {
      for (final j in raw) {
        expect(j['sender'], isA<String>(), reason: '${j['id']}');
      }
      for (final c in cases) {
        expect(c.sender, isNotEmpty);
        expect(c.message.sender, c.sender);
        expect(c.message.body, c.body);
        if (c.body.contains('HDFC')) expect(institutionForSender(c.sender)?.id, 'hdfc', reason: c.id);
      }
    });

    test('at least four non-HDFC cases, and a promo from an unknown sender', () {
      final ids = {for (final c in cases) c.id: institutionForSender(c.sender)?.id};
      expect(ids.values.where((i) => i != null && i != 'hdfc').length, greaterThanOrEqualTo(4));
      final promo = cases.where((c) => ids[c.id] == null && c.expect['kind'] == 'other');
      expect(promo, isNotEmpty);
      expect(promo.first.body, contains('Rs.'));
    });

    test('a correct model answer scores correct on every case', () {
      expect(correctAnswers.keys, unorderedEquals(cases.map((c) => c.id)));
      for (final c in cases) {
        final r = scoreOutput(c, jsonEncode(correctAnswers[c.id]));
        expect(r.outcome, c.notPosted ? EvalOutcome.correctlyHeld : EvalOutcome.correct,
            reason: '${c.id}: ${r.validated?.observation.reason}');
        expect(r.fieldMisses, isEmpty, reason: c.id);
        expect(r.validated!.observation.kind.name, c.expect['kind'], reason: c.id);
      }
    });
  });
}
