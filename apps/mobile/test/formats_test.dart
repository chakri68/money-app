import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_ingestion/money_ingestion.dart';

import 'process_queue_test.dart' show FakeCaptureApi;

const upiA = 'Rs.450.00 debited from your HDFC Bank Credit Card XX1234 to '
    'zomato.payu@hdfcbank on 01-12-26. UPI Ref 612345678901. Not you? Call 18002586161';
const upiB = 'Rs.1,299.50 debited from your HDFC Bank Credit Card XX9876 to '
    'swiggy@icici on 02-12-26. UPI Ref 698765432109. Not you? Call 18002586161';

StoredEvent stored(int id, String body) => StoredEvent.fromMap({
      'id': id,
      'source': 'sms-history',
      'receivedAt': 0,
      'sender': 'VM-HDFCBK',
      'body': body,
      'result': observationJson(parseGenericSms(body), body),
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('self-test asset is bundled', () async {
    final s = await rootBundle.loadString('assets/llm_selftest.jsonl');
    expect(s.trim().split('\n'), hasLength(12));
  });

  test('self-test asset matches the fixture eval set', () {
    expect(File('assets/llm_selftest.jsonl').readAsStringSync(),
        File('../../fixtures/sms/synthetic_llm_eval.jsonl').readAsStringSync());
  });

  test('formatId is stable', () {
    expect(formatId('abc'), formatId('abc'));
    expect(formatId('abc'), isNot(formatId('abd')));
    expect(formatId('abc'), matches(RegExp(r'^f[0-9a-f]{8}$')));
  });

  test('confirming one format re-parses every message in it', () async {
    final events = [stored(1, upiA), stored(2, upiB)];
    final formats = unconfirmedFormats(events, RuleBook());
    expect(formats, hasLength(1));
    expect(formats.single.events, hasLength(2));

    final v = validateProposal(
        upiA,
        const FieldProposal(
            amount: '450.00',
            direction: 'debit',
            account: 'XX1234',
            reference: '612345678901',
            counterparty: 'zomato.payu@hdfcbank'),
        parserId: 'llm:t');
    final api = FakeCaptureApi(const []);
    final n = await confirmFormat(api, formats.single, FormatProposal(v, 10));
    expect(n, 2);
    expect(api.savedRules, hasLength(1));
    final b = jsonDecode(api.completed[2]!) as Map<String, Object?>;
    expect(b['amountMinor'], 129950);
    expect(b['counterparty'], 'swiggy@icici');
    expect((b['parser']! as String), startsWith('rule:'));

    // With the rule saved, the format is no longer listed.
    final book = await loadRuleBook(api);
    expect(unconfirmedFormats(events, book), isEmpty);
  });
}
