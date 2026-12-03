import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/ai_read.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_ingestion/money_ingestion.dart';

import 'formats_test.dart' show JobApi, stored, upiA, upiB, otherFormat;

Future<List<Observation>> observations(JobApi api) async => [
      for (final e in await api.events())
        Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>),
    ];

void main() {
  const notice = 'Your HDFC Bank statement is ready. Login to NetBanking to view it.';

  test('the model reads every money message, and the reading is what is stored', () async {
    final api = JobApi([stored(1, upiA), stored(2, upiB), stored(3, otherFormat), stored(4, notice)]);
    await runReadJob(api);
    expect(api.proposeCalls, 3, reason: 'no amount, no reading');
    final model = (await activeModelName(api))!;
    final obs = await observations(api);
    for (final o in obs.take(3)) {
      expect(o.status, ObservationStatus.parsed);
      expect(o.parser, 'ai:$model');
    }
    expect(obs[2].direction, Direction.credit);

    // Nothing left to read; nothing left to confirm.
    await runReadJob(api);
    expect(api.proposeCalls, 3);
    expect(unconfirmedFormats(await api.events(), await loadRuleBook(api)), isEmpty);
    expect(readStats(await api.events(), await loadReads(api), await loadRuleBook(api), model, from: DateTime.fromMillisecondsSinceEpoch(0)).left, 0);
  });

  test('the reading job resumes where it stopped', () async {
    final events = [stored(1, upiA), stored(2, upiB), stored(3, otherFormat)];
    final api = JobApi(events, cancelAfter: 1);
    await runReadJob(api);
    expect(api.proposeCalls, 1);
    final again = JobApi(events)..store.addAll(api.store);
    await runReadJob(again);
    expect(again.proposeCalls, 2);
  });

  test('a model amount that is not in the message keeps the basic reading, unverified, on the formats list',
      () async {
    final api = JobApi([stored(1, upiA), stored(2, upiB)], wrongOn: {upiA});
    await runReadJob(api);
    final obs = await observations(api);
    // A wrong model answer never withdraws the payment the basic parser read.
    expect(obs[0].status, ObservationStatus.parsed);
    expect(obs[0].parser, genericParserId);
    expect(obs[1].status, ObservationStatus.parsed);
    expect(obs[1].parser, startsWith('ai:'));
    expect(unconfirmedFormats(await api.events(), await loadRuleBook(api)).single.events.single.id, 1);
  });

  test('unusable answers (unparseable, absurd amount) never stall the jobs and are counted', () async {
    final api = JobApi([stored(1, upiA), stored(2, upiB), stored(3, otherFormat)])
      ..rawOn = {
        upiA: '{"amount": 99999999999999999999, "direction": "debit", "kind": "transaction"}',
        upiB: '```json\n{"amount": "1,299.50", "direction": "deb',
      };
    await runReadJob(api);
    await runApplyJob(api);
    final obs = await observations(api);
    // The basic parser's readings stand; the clean answer is the model's.
    expect([for (final o in obs) (o.status, o.parser.startsWith('ai:'))], [
      (ObservationStatus.parsed, false),
      (ObservationStatus.parsed, false),
      (ObservationStatus.parsed, true),
    ]);
    final s = readStats(await api.events(), await loadReads(api), await loadRuleBook(api), (await activeModelName(api))!,
        from: DateTime.fromMillisecondsSinceEpoch(0), countUnusable: true);
    expect((s.read, s.total, s.unusable), (3, 3, 2));
  });

  test('the startup job keeps model readings instead of re-parsing them', () async {
    final api = JobApi([stored(1, upiA), stored(2, upiB)]);
    await runReadJob(api);
    final before = (await api.events()).map((e) => e.resultJson).toList();
    await runApplyJob(api);
    expect((await api.events()).map((e) => e.resultJson).toList(), before);
  });

  test('a new prompt or model means messages are read again', () async {
    final api = JobApi([stored(1, upiA)]);
    await runReadJob(api);
    final k = readKey(1);
    final j = jsonDecode(api.store[k]!) as Map<String, Object?>;
    api.store[k] = jsonEncode({...j, 'prompt': 'old'});
    await runReadJob(api);
    expect(api.proposeCalls, 2);
  });
}
