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

/// Fake for the job's view of the native side.
class JobApi extends FakeCaptureApi {
  JobApi(this.stored, {this.cancelAfter}) : super(const []);
  final List<StoredEvent> stored;
  final int? cancelAfter;
  final store = <String, String>{};
  var proposeCalls = 0;
  final progress = <(int, int)>[];

  @override
  Future<List<StoredEvent>> events({int limit = 5000}) async => stored;

  @override
  Future<List<LlmModel>> llmModels() async =>
      [LlmModel.fromMap({'name': 'm.litertlm', 'bytes': 1, 'active': true, 'loaded': true})];

  @override
  Future<({String raw, int ms})> llmPropose(String system, String message) async {
    proposeCalls++;
    final body = message.substring('SMS: '.length);
    final amount = RegExp(r'Rs\.([0-9,.]+?)\.? ').firstMatch(body)!.group(1)!;
    return (raw: '{"amount":"$amount","direction":"debit"}', ms: 5);
  }

  @override
  Future<bool> jobCancelled() async => cancelAfter != null && proposeCalls >= cancelAfter!;

  @override
  Future<void> jobProgress(int done, int total) async => progress.add((done, total));

  @override
  Future<void> aiPut(String key, String json) async => store[key] = json;

  @override
  Future<void> aiDelete(String key) async {
    store.remove(key);
  }

  @override
  Future<Map<String, String>> aiGet(String prefix) async =>
      {for (final e in store.entries) if (e.key.startsWith(prefix)) e.key: e.value};
}

const otherFormat = 'Received Rs.75.00 in your A/c XX1234 from Rahul on 01-12-26';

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
    final n = await confirmFormat(api, formats.single, FormatProposal(v, 10, body: upiA));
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

  test('formats job saves each reading and resumes after a stop', () async {
    final events = [stored(1, upiA), stored(2, upiB), stored(3, otherFormat)];
    final first = JobApi(events, cancelAfter: 1);
    await runFormatsJob(first);
    expect(first.proposeCalls, 1, reason: 'stopped after one item');
    expect(first.store, hasLength(1));

    // A new run (e.g. after process death) skips what was already read.
    final second = JobApi(events)..store.addAll(first.store);
    await runFormatsJob(second);
    expect(second.proposeCalls, 1);
    expect(second.store, hasLength(2));
    expect(second.progress.first, (1, 2), reason: 'counts work already done');
    expect(second.progress.last, (2, 2));

    final formats = unconfirmedFormats(events, RuleBook());
    final proposals = await loadProposals(second, formats);
    expect(proposals, hasLength(2));
    expect(proposals.values.every((p) => p.model == 'm.litertlm'), isTrue);
  });

  test('confirming a format clears its saved reading', () async {
    final events = [stored(1, upiA), stored(2, upiB)];
    final api = JobApi(events);
    await runFormatsJob(api);
    final f = unconfirmedFormats(events, RuleBook()).single;
    final p = (await loadProposals(api, [f]))[f.signature]!;
    expect(p.confirmable, isTrue);
    await confirmFormat(api, f, p);
    expect(api.store, isEmpty);
  });
}
