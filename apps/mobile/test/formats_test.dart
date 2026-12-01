import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_ingestion/money_ingestion.dart';

import 'process_queue_test.dart' show FakeCaptureApi;

const upiA =
    'Rs.450.00 debited from your HDFC Bank Credit Card XX1234 to '
    'zomato.payu@hdfcbank on 01-12-26. UPI Ref 612345678901. Not you? Call 18002586161';
const upiB =
    'Rs.1,299.50 debited from your HDFC Bank Credit Card XX9876 to '
    'swiggy@icici on 02-12-26. UPI Ref 698765432109. Not you? Call 18002586161';
const otherFormat = 'Received Rs.75.00 in your A/c XX1234 from Rahul on 01-12-26';
const single = 'Rs.20.00 deducted towards SMS charges from A/c XX1234 on 01-12-26';

/// Fake native side for jobs: stored events reflect `complete` calls, rules
/// can be saved and deleted, and the "model" reads the amount and direction.
class JobApi extends FakeCaptureApi {
  JobApi(this.base, {this.cancelAfter, this.wrongOn = const {}}) : super(const []);
  final List<StoredEvent> base;
  final int? cancelAfter;

  /// Bodies the fake model misreads (amount off by one rupee).
  final Set<String> wrongOn;
  final store = <String, String>{};
  var proposeCalls = 0;
  final progress = <(int, int)>[];

  @override
  Future<List<StoredEvent>> events({int limit = 5000}) async => [
    for (final e in base)
      StoredEvent.fromMap({
        'id': e.id,
        'source': e.source,
        'receivedAt': 0,
        'sender': e.sender,
        'body': e.body,
        'result': completed[e.id] ?? e.resultJson,
      }),
  ];

  @override
  Future<void> deleteRule(String id) async {
    savedRules.remove(id);
  }

  @override
  Future<List<LlmModel>> llmModels() async => [
    LlmModel.fromMap({'name': 'm.litertlm', 'bytes': 1, 'active': true, 'loaded': true}),
  ];

  @override
  Future<({String raw, int ms})> llmPropose(String system, String message) async {
    proposeCalls++;
    final body = message.substring('SMS: '.length);
    var amount = RegExp(r'Rs\.([0-9,]+\.[0-9]{2})').firstMatch(body)!.group(1)!;
    if (wrongOn.contains(body)) amount = '1.00';
    final dir = body.contains('Received') ? 'credit' : 'debit';
    return (raw: '{"amount":"$amount","direction":"$dir"}', ms: 5);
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
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in store.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  Future<List<SmsObservation>> observations() async => [
    for (final e in await events()) SmsObservation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>),
  ];
}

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
    expect(
      File('assets/llm_selftest.jsonl').readAsStringSync(),
      File('../../fixtures/sms/synthetic_llm_eval.jsonl').readAsStringSync(),
    );
  });

  test('formatId is stable', () {
    expect(formatId('abc'), formatId('abc'));
    expect(formatId('abc'), isNot(formatId('abd')));
    expect(formatId('abc'), matches(RegExp(r'^f[0-9a-f]{8}$')));
  });

  test('formats job reads each format, verifies on a second message, and resumes', () async {
    final events = [stored(1, upiA), stored(2, upiB), stored(3, otherFormat)];
    final first = JobApi(events, cancelAfter: 1);
    await runFormatsJob(first);
    expect(first.proposeCalls, 1, reason: 'stopped after one model call');

    // A new run (e.g. after process death) continues from what was saved.
    final second = JobApi(events)..store.addAll(first.store);
    await runFormatsJob(second);
    // UPI format: check read (sample already saved). Other format: one read, no second message.
    expect(second.proposeCalls, 2);
    expect(second.progress.last, (2, 2));

    final formats = unconfirmedFormats(events, RuleBook());
    final p = await loadProposals(second, formats);
    final upi = p[formats.firstWhere((f) => f.events.length == 2).signature]!;
    expect(upi.check, FormatCheck.verified);
    expect(upi.preview.single.$2!.amountMinor, isNot(upi.validated.observation.amountMinor));
    final other = p[formats.firstWhere((f) => f.events.length == 1).signature]!;
    expect(other.check, FormatCheck.single);
    expect(other.verified, isFalse);

    // Nothing left to do.
    final third = JobApi(events)..store.addAll(second.store);
    await runFormatsJob(third);
    expect(third.proposeCalls, 0);
  });

  test('a second reading that differs is not verified', () async {
    final events = [stored(1, upiA), stored(2, upiB)];
    final api = JobApi(events, wrongOn: {upiB});
    await runFormatsJob(api);
    final f = unconfirmedFormats(events, RuleBook()).single;
    final p = (await loadProposals(api, [f]))[f.signature]!;
    expect(p.check, FormatCheck.disagrees);
    expect(p.verified, isFalse);
  });

  test('apply verified confirms only verified formats and re-parses their messages', () async {
    final events = [stored(1, upiA), stored(2, upiB), stored(3, otherFormat), stored(4, single)];
    final api = JobApi(events);
    await runFormatsJob(api);
    await runApplyJob(api, verifiedOnly: true);

    expect(api.savedRules, hasLength(1), reason: 'single-message format is not verified');
    final obs = await api.observations();
    expect(ruleIdOf(obs[0]), isNotNull);
    expect(ruleIdOf(obs[1]), isNotNull);
    expect(obs[1].amountMinor, 129950);
    expect(ruleIdOf(obs[3]), isNull);
    expect(
      api.store.keys.where((k) => k.startsWith('proposal:')),
      hasLength(2),
      reason: 'applied proposal removed, others kept',
    );
  });

  test('manual confirm then apply; undo then apply restores generic parsing', () async {
    final events = [stored(1, upiA), stored(2, upiB)];
    final api = JobApi(events);
    await runFormatsJob(api);
    final f = unconfirmedFormats(events, RuleBook()).single;
    final p = (await loadProposals(api, [f]))[f.signature]!;

    await confirmFormat(api, f, p);
    await runApplyJob(api);
    expect((await api.observations()).every((o) => ruleIdOf(o) != null), isTrue);
    expect(api.store, isEmpty);

    // Confirmed formats are listed with their messages.
    final items = [
      for (final e in await api.events())
        (e, SmsObservation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>)),
    ];
    final summaries = ruleSummaries(items, await loadRuleBook(api));
    expect(summaries.single.messages, hasLength(2));

    await api.deleteRule(summaries.single.id);
    await runApplyJob(api);
    expect((await api.observations()).every((o) => ruleIdOf(o) == null), isTrue);
    expect(unconfirmedFormats(await api.events(), await loadRuleBook(api)), hasLength(1));
  });
}
