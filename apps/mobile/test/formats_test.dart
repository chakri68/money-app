import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/capture/ai_read.dart';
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
  final senders = <String>[];
  final progress = <(int, int)>[];

  @override
  Future<List<StoredEvent>> events({int limit = 5000}) async => [
    for (final e in base)
      StoredEvent.fromMap({
        'id': e.id,
        'source': e.source,
        'receivedAt': e.receivedAt.millisecondsSinceEpoch,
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

  /// Bodies the fake model fails on (throws), every time.
  Set<String> failOn = {};

  /// Bodies the fake model answers with this raw text (synthetic).
  Map<String, String> rawOn = {};

  @override
  Future<({String raw, int ms})> llmPropose(String system, String message) async {
    proposeCalls++;
    if (failOn.any(message.endsWith)) throw StateError('model failed');
    // The model input is "Sender: <sender>\nSMS: <body>" (modelInput).
    final input = RegExp(r'^Sender: (\S+)\nSMS: ([\s\S]*)$').firstMatch(message)!;
    senders.add(input.group(1)!);
    final body = input.group(2)!;
    if (rawOn[body] case final raw?) return (raw: raw, ms: 5);
    var amount = RegExp(r'Rs\.([0-9,]+\.[0-9]{2})').firstMatch(body)!.group(1)!;
    if (wrongOn.contains(body)) amount = '1.00';
    final dir = body.contains('Received') ? 'credit' : 'debit';
    return (raw: '{"amount":"$amount","direction":"$dir"}', ms: 5);
  }

  @override
  Future<bool> jobCancelled() async => cancelAfter != null && proposeCalls >= cancelAfter!;

  @override
  Future<void> jobProgress(int done, int total) async => progress.add((done, total));

  /// The phone's state as the job sees it, asked before each backlog message
  /// (by default: in use, on battery, the worst case for a backlog).
  DeviceState Function() device = () => const DeviceState(screenOn: true, charging: false);
  var deviceChecks = 0;
  var defers = 0;

  @override
  Future<DeviceState> deviceState() async {
    deviceChecks++;
    return device();
  }

  @override
  Future<void> jobDefer() async => defers++;

  /// Called after each reading is saved.
  void Function()? onRead;

  @override
  Future<void> aiPut(String key, String json) async {
    store[key] = json;
    if (key.startsWith('read:')) onRead?.call();
  }

  @override
  Future<void> aiDelete(String key) async {
    store.remove(key);
  }

  /// The "track from" setting the jobs see while none is saved in [store]:
  /// by default every message counts (these tests date messages at the
  /// epoch). Null: no setting, as on a fresh install.
  String? defaultTrackFrom = Prefs.trackFrom.encode(DateTime.fromMillisecondsSinceEpoch(0));

  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in store.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
    if (Prefs.trackFrom.key.startsWith(prefix) && !store.containsKey(Prefs.trackFrom.key) && defaultTrackFrom != null)
      Prefs.trackFrom.key: defaultTrackFrom!,
  };

  Future<List<Observation>> observations() async => [
    for (final e in await events()) Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>),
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
    expect(s.trim().split('\n'), hasLength(29));
  });

  test('the model reads known institutions first, then unlabelled senders, each newest first', () {
    StoredEvent at(int id, String sender, int minute) => StoredEvent.fromMap({
      'id': id,
      'source': 'sms-history',
      'receivedAt': DateTime(2026, 12, 1, 12, minute).millisecondsSinceEpoch,
      'sender': sender,
      'body': upiA,
      'result': observationJson(parseGenericSms(upiA), upiA),
    });
    final events = [
      at(1, 'VK-ACMESH-P', 50),
      at(2, 'AX-HDFCBK-S', 10),
      at(3, 'JD-SBICRD-T', 30),
      at(4, 'VM-UNKNWN', 20),
      at(5, 'AX-ICICIB-S', 5),
    ];
    expect(toRead(events, const {}, RuleBook(), 'm', from: DateTime.fromMillisecondsSinceEpoch(0)).map((e) => e.id), [3, 2, 5, 1, 4]);
  });

  test('the read job gives the model each message\'s sender', () async {
    final api = JobApi([stored(1, upiA)]);
    await runReadJob(api);
    expect(api.senders, ['VM-HDFCBK']);
  });

  test('self-test asset matches the fixture eval set', () {
    expect(
      File('assets/llm_selftest.jsonl').readAsStringSync(),
      File('../../fixtures/sms/synthetic_llm_eval.jsonl').readAsStringSync(),
    );
  });

  test('an upcoming reading never becomes a rule (and needs no direction)', () {
    const body = 'Your HDFC Bank Card 9876 will be debited Rs.649.00 on 05-12-26 towards NETFLIX.';
    final f = FormatCluster(templateSignature(body), [stored(1, body)]);
    final p = proposalFrom(f, {'eventId': 1, 'model': 'g', 'raw': '{"amount": "649.00", "kind": "upcoming"}', 'ms': 1})!;
    expect(p.validated.observation.kind, ObservationKind.upcoming);
    expect(p.validated.observation.status, ObservationStatus.parsed);
    expect(p.rule, isNull);
  });

  test('a legacy reading from the old future-word hold is recomputed by the apply job', () async {
    // Completed debit; the model read it as a credit. Stored before kinds as
    // a "not completed" hold, so it would load as upcoming.
    const body = 'Rs.250.00 debited from A/c XX5678 for collect request from shop@ybl on 01-12-26.';
    final legacy = StoredEvent.fromMap({
      'id': 1,
      'source': 'sms-history',
      'receivedAt': 0,
      'sender': 'VM-HDFCBK',
      'body': body,
      'result': jsonEncode({
        'status': 'needsReview',
        'parser': 'ai:m.litertlm',
        'amountMinor': 25000,
        'currency': 'INR',
        'reason': 'not a completed transaction (transaction)',
        'signature': templateSignature(body),
      }),
    });
    final api = JobApi([legacy, stored(2, upiA)]);
    expect((await api.events()).any((e) => isLegacyReading(e.resultJson)), isTrue);
    expect(Observation.fromJson(jsonDecode(legacy.resultJson) as Map<String, Object?>).kind,
        ObservationKind.upcoming);
    api.store[readKey(1)] = jsonEncode(const AiRead(
      raw: '{"amount": "250.00", "direction": "credit", "kind": "transaction"}',
      model: 'm.litertlm',
      prompt: '',
      ms: 1,
    ).toJson());

    await runApplyJob(api);

    final o = (await api.observations()).first;
    expect(o.kind, ObservationKind.transaction);
    expect(o.status, ObservationStatus.needsReview);
    expect(o.reason, 'model direction not supported by text');
    expect((await api.events()).any((e) => isLegacyReading(e.resultJson)), isFalse);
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
        (e, Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>)),
    ];
    final summaries = ruleSummaries(items, await loadRuleBook(api));
    expect(summaries.single.messages, hasLength(2));

    await api.deleteRule(summaries.single.id);
    await runApplyJob(api);
    expect((await api.observations()).every((o) => ruleIdOf(o) == null), isTrue);
    expect(unconfirmedFormats(await api.events(), await loadRuleBook(api)), hasLength(1));
  });

  test('ignoring a format hides it, and undo brings it back', () async {
    const promo =
        'Welcome Bonus\nGet 10% cashback up to Rs.50 on HDFC Bank Digital Rupee app. '
        'Load: https://1.hdfc.bank.in/HDFCBK/s/smpl0001 T&C';
    const promo2 =
        'Welcome Bonus\nGet 10% cashback up to Rs.50 on HDFC Bank Digital Rupee app. '
        'Load: https://1.hdfc.bank.in/HDFCBK/s/smpl0002 T&C';
    final events = [stored(1, promo), stored(2, promo2), stored(3, upiA)];
    final api = JobApi(events);
    final formats = unconfirmedFormats(events, RuleBook());
    final notPay = formats.where(hasNoTransactionWording).toList();
    expect(notPay.single.events, hasLength(2), reason: 'links no longer split the format');

    await ignoreFormat(api, notPay.single);
    await runApplyJob(api);
    final obs = await api.observations();
    expect(obs[0].status, ObservationStatus.ignored);
    expect(obs[1].status, ObservationStatus.ignored);
    expect(unconfirmedFormats(await api.events(), await loadRuleBook(api)), hasLength(1));

    final items = [
      for (final e in await api.events())
        (e, Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>)),
    ];
    final r = ruleSummaries(items, await loadRuleBook(api)).single;
    expect(r.kind, RuleKind.ignore);
    await api.deleteRule(r.id);
    await runApplyJob(api);
    expect(unconfirmedFormats(await api.events(), await loadRuleBook(api)), hasLength(2));
  });

  test('a rule from the user\'s own choices parses the whole format', () async {
    const m1 =
        'UPI Mandate:\nSent Rs.130.00\nfrom HDFC Bank A/c 7709\nTo Google Play\n29/11/26\n'
        'Ref 612300004403\nNot You? Call 18002586161/SMS BLOCK UPI to 7308080808';
    const m2 =
        'UPI Mandate:\nSent Rs.499.00\nfrom HDFC Bank A/c 7709\nTo NETFLIX COM\n21/11/26\n'
        'Ref 612300004404\nNot You? Call 18002586161/SMS BLOCK UPI to 7308080808';
    final events = [stored(1, m1), stored(2, m2)];
    final api = JobApi(events);
    final f = unconfirmedFormats(events, RuleBook()).single;
    final c = fieldCandidates(m1);
    final rule = ruleFromChoices(
      format: f,
      body: m1,
      direction: Direction.debit,
      amount: c.amounts.single,
      account: c.accounts.single,
      reference: c.references.firstWhere((x) => x.text == '612300004403'),
      payee: c.payees.firstWhere((x) => x.text == 'Google Play'),
    );
    await saveRule(api, f, rule);
    await runApplyJob(api);
    final o = (await api.observations())[1];
    expect(o.amountMinor, 49900);
    expect(o.counterparty, 'NETFLIX COM');
    expect(o.reference, '612300004404');
  });

  test('legacy rules are re-keyed by the apply job', () async {
    final events = [stored(1, upiA), stored(2, upiB)];
    final api = JobApi(events);
    await runFormatsJob(api);
    final f = unconfirmedFormats(events, RuleBook()).single;
    final p = (await loadProposals(api, [f]))[f.signature]!;
    final old = {...p.rule!.toJson(), 'signature': 'old-style', 'version': 1};
    api.savedRules[p.rule!.id] = jsonEncode(old);

    await runApplyJob(api);
    final upgraded = TemplateRule.fromJson(jsonDecode(api.savedRules[p.rule!.id]!) as Map<String, Object?>);
    expect(upgraded.legacy, isFalse);
    expect(upgraded.signature, f.signature);
    expect((await api.observations()).every((o) => ruleIdOf(o) == p.rule!.id), isTrue);
  });

  test('saved readings are found again after format ids change', () async {
    final events = [stored(1, upiA), stored(2, upiB)];
    final api = JobApi(events);
    await runFormatsJob(api);
    final f = unconfirmedFormats(events, RuleBook()).single;
    final key = api.store.keys.single;
    api.store['proposal:fOLDID00'] = api.store.remove(key)!;
    final p = await loadProposals(api, [f]);
    expect(p[f.signature], isNotNull);

    final again = JobApi(events)..store.addAll(api.store);
    await runFormatsJob(again);
    expect(again.proposeCalls, 0, reason: 'nothing re-read');
  });
}
