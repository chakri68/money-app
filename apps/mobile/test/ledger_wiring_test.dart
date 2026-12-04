// All messages in this file are synthetic test data, not real messages.
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/ai_read.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_app/capture/ledger.dart';
import 'package:money_app/capture/process_queue.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'formats_test.dart' show JobApi, upiA;

/// A track-from date before every message.
final everything = DateTime.fromMillisecondsSinceEpoch(0);

const upcomingBody = 'Your HDFC Bank Card 9876 will be debited Rs.649.00 on 05-12-26 towards NETFLIX.';

/// Fake native side: messages arrive in the pending queue; once completed
/// they are stored events (with their reading) for the jobs.
class WiringApi extends JobApi {
  WiringApi() : super(const []);
  final inbox = <Map<String, Object>>[];
  String? ledgerKeyError;

  void arrive(int id, String body, DateTime at) => inbox.add({
    'id': id,
    'source': 'sms-live',
    'receivedAt': at.millisecondsSinceEpoch,
    'sentAt': at.millisecondsSinceEpoch,
    'sender': 'VM-HDFCBK',
    'body': body,
  });

  @override
  Future<List<PendingEvent>> pending({int limit = 50}) async => [
    for (final r in inbox)
      if (!completed.containsKey(r['id'])) PendingEvent.fromMap(r),
  ].take(limit).toList();

  @override
  Future<List<StoredEvent>> events({int limit = 5000}) async => [
    for (final r in inbox)
      if (completed[r['id']] case final result?) StoredEvent.fromMap({...r, 'result': result}),
  ];

  @override
  Future<LedgerTarget> ledgerTarget() async => throw PlatformException(code: ledgerKeyError ?? 'UNSUPPORTED');

  /// The model also reads the UPI reference when the message has one.
  @override
  Future<({String raw, int ms})> llmPropose(String system, String message) async {
    final r = await super.llmPropose(system, message);
    final ref = RegExp(r'Ref (\d{12})').firstMatch(message)?.group(1);
    if (ref == null) return r;
    return (raw: r.raw.replaceFirst('}', ',"reference":"$ref"}'), ms: r.ms);
  }

  /// Cancels a job once this many rows were completed (null: never).
  int? cancelAfterCompletes;
  var completes = 0;

  @override
  Future<void> complete(int id, {required String status, required String resultJson}) async {
    completes++;
    await super.complete(id, status: status, resultJson: resultJson);
  }

  @override
  Future<bool> jobCancelled() async =>
      (cancelAfterCompletes != null && completes >= cancelAfterCompletes!) || await super.jobCancelled();
}

/// A model that answers every message with [raw] (synthetic).
class GarbleApi extends WiringApi {
  GarbleApi(this.raw);
  final String raw;

  @override
  Future<({String raw, int ms})> llmPropose(String system, String message) async {
    proposeCalls++;
    return (raw: raw, ms: 5);
  }
}

/// Everything the ledger holds, as one comparable text.
Future<String> stateOf(LedgerStore s) async => [
  for (final t in await s.txns()) '${t.id}|${t.amountMinor}|${t.state.name}|${t.verified}|${t.reference}',
  for (final e in await s.evidence()) '${e.messageId}|${e.txnId}|${e.reader}|${e.removedAt}',
  for (final a in await s.accounts()) '${a.id}|${a.institutionId}|${a.mask}',
  for (final u in await s.upcoming()) '${u.messageId}|${u.amountMinor}',
  for (final r in (await s.reviews()).entries) '${r.key}|${r.value}',
  '${await s.summary()}',
].join('\n');

void main() {
  // The test opens a second, throwaway ledger on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final now = DateTime(2026, 12, 1, 12);
  late LedgerStore ledger;
  setUp(() => ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => now));
  tearDown(() => ledger.close());

  test('a pending live SMS is recorded as one posted, unverified transaction', () async {
    final api = WiringApi()..arrive(1, upiA, now);
    await processPendingQueue(api, now: () => now, ledger: ledger);
    expect(api.completed.keys, [1]);
    final txn = (await ledger.posted()).single;
    expect(txn.amountMinor, 45000);
    expect(txn.verified, isFalse);
    expect(txn.occurredAt.toUtc(), now.toUtc(), reason: 'dated by the message');
    expect((await ledger.observation('sms:1'))!.txnId, txn.id);
  });

  test("the model's reading of the same message keeps the transaction id and verifies it", () async {
    final api = WiringApi()..arrive(1, upiA, now);
    await processPendingQueue(api, now: () => now, ledger: ledger);
    final id = (await ledger.posted()).single.id;
    await runReadJob(api, ledger: ledger);
    expect(api.proposeCalls, 1);
    final txn = (await ledger.posted()).single;
    expect(txn.id, id);
    expect(txn.verified, isTrue);
    expect((await ledger.observation('sms:1'))!.reader, startsWith('ai:'));
  });

  test('an unreadable or wrong model answer never withdraws the payment already counted', () async {
    for (final raw in [
      '```json\n{"amount": "40.0", "direction": "debit", "  "kind": "transaction"}\n```',
      '{"amount":"4500000","direction":"debit","kind":"transaction"}',
    ]) {
      final store = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
      final api = GarbleApi(raw)..arrive(1, upiA, now);
      await processPendingQueue(api, now: () => now, ledger: store);
      final id = (await store.posted()).single.id;
      await runReadJob(api, ledger: store);
      expect(api.proposeCalls, 1);
      final txn = (await store.posted()).single;
      expect(txn.id, id, reason: raw);
      expect(txn.amountMinor, 45000, reason: raw);
      expect(txn.verified, isFalse, reason: 'still only the basic parser: $raw');
      expect(await store.reviews(), isEmpty, reason: raw);
      await store.close();
    }
  });

  test('a confirmed rule never posts a live message whose text says not completed', () async {
    // SYNTHETIC: one format covers "executed" and "registered" (free words).
    const executed = 'e-mandate of Rs.199.00 towards ACME MUSIC is successfully executed';
    const registered = 'e-mandate of Rs.199.00 towards ACME MUSIC is successfully registered';
    final a = executed.indexOf('199.00');
    final rule = TemplateRule.compile(
        id: 'm', body: executed, spans: {Field.amount: FieldSpan(a, a + 6)}, direction: Direction.debit);
    final api = WiringApi()..arrive(1, registered, now);
    api.savedRules['m'] = jsonEncode(rule.toJson());
    await processPendingQueue(api, now: () => now, ledger: ledger);
    final o = Observation.fromJson(jsonDecode(api.completed[1]!) as Map<String, Object?>);
    expect(o.status, ObservationStatus.needsReview);
    expect(o.kind, ObservationKind.upcoming);
    expect(o.parser, 'rule:m');
    expect(await ledger.txns(), isEmpty);
    expect(await ledger.posted(), isEmpty);
  });

  test('an upcoming message is an upcoming item, not a transaction', () async {
    final api = WiringApi()..arrive(1, upcomingBody, now);
    await processPendingQueue(api, now: () => now, ledger: ledger);
    expect(await ledger.txns(), isEmpty);
    // The model reads the amount; the text says it is not paid yet.
    await runReadJob(api, ledger: ledger);
    expect(await ledger.txns(), isEmpty);
    expect((await ledger.upcoming()).single.amountMinor, 64900);
  });

  test('the apply job reconciles every stored message; a second run changes nothing', () async {
    final api = WiringApi()
      ..arrive(1, upiA, now)
      ..arrive(2, upcomingBody, now.add(const Duration(minutes: 1)))
      ..arrive(3, 'Rs.10.00 debited from a/c 1234', now.add(const Duration(minutes: 2)));
    // Captured while the ledger was unavailable (e.g. before this version).
    final missed = LedgerStore.open(NativeDatabase.memory());
    await missed.close();
    await processPendingQueue(api, now: () => now, ledger: missed);
    await runReadJob(api, ledger: missed);
    expect(api.completed.keys, unorderedEquals([1, 2, 3]), reason: 'capture is never lost to the ledger');

    await runApplyJob(api, ledger: ledger);
    final first = await stateOf(ledger);
    expect((await ledger.summary()).posted, 2);
    expect((await ledger.summary()).upcoming, 1);
    await runApplyJob(api, ledger: ledger);
    expect(await stateOf(ledger), first);
  });

  test("reconcile-all over an older snapshot never rolls back the model's reading", () async {
    final api = WiringApi()..arrive(1, upiA, now);
    await processPendingQueue(api, now: () => now, ledger: ledger);
    final older = await api.events(); // holds the generic parser's reading
    await runReadJob(api, ledger: ledger);
    final read = (await ledger.posted()).single;
    expect(read.verified, isTrue);
    expect(read.reference, '612345678901');

    expect(await reconcileAll(ledger, older, from: everything, fresh: api.events), 0);
    final txn = (await ledger.posted()).single;
    expect(txn.id, read.id);
    expect(txn.verified, isTrue);
    expect(txn.reference, '612345678901');
    expect((await ledger.observation('sms:1'))!.reader, startsWith('ai:'));
  });

  test('reconcile-all records nothing for messages the ledger already has as stored', () async {
    final api = WiringApi()
      ..arrive(1, upiA, now)
      ..arrive(2, upcomingBody, now.add(const Duration(minutes: 1)));
    await processPendingQueue(api, now: () => now, ledger: ledger);
    await runReadJob(api, ledger: ledger);
    final before = await stateOf(ledger);
    final updated = [for (final id in ['sms:1', 'sms:2']) (await ledger.observation(id))!.updatedAt];
    expect(await reconcileAll(ledger, await api.events(), from: everything, fresh: api.events), 0);
    expect(await stateOf(ledger), before);
    expect([for (final id in ['sms:1', 'sms:2']) (await ledger.observation(id))!.updatedAt], updated);
  });

  test('reconcile-all keeps a newer model reading when its snapshot holds an older one', () async {
    final api = WiringApi()..arrive(1, upiA, now);
    await processPendingQueue(api, now: () => now, ledger: ledger);
    await runReadJob(api, ledger: ledger);
    expect((await ledger.posted()).single.reference, '612345678901');
    // A snapshot taken before the re-read: an older model reading, no reference.
    final current = (await api.events()).single;
    final j = jsonDecode(current.resultJson) as Map<String, Object?>..remove('reference');
    final older = [StoredEvent.fromMap({...api.inbox.single, 'result': jsonEncode(j)})];

    expect(await reconcileAll(ledger, older, from: everything, fresh: api.events), 0);
    expect((await ledger.posted()).single.reference, '612345678901');
  });

  test("reconcile-all repairs a rewrite whose ledger write failed, whatever the reader", () async {
    final api = WiringApi()..arrive(1, upiA, now);
    await processPendingQueue(api, now: () => now, ledger: ledger);
    await runReadJob(api, ledger: ledger);
    expect((await ledger.observation('sms:1'))!.reader, startsWith('ai:'));
    // A rule undo rewrote the row to the generic reading; its ledger write failed.
    final e = (await api.events()).single;
    final generic = parseGenericSms(e.body).withMessage(e.message);
    await api.complete(1, status: 'processed', resultJson: observationJson(generic, e.body));

    expect(await reconcileAll(ledger, await api.events(), from: everything, fresh: api.events), 1);
    expect((await ledger.observation('sms:1'))!.reader, genericParserId);
  });

  test('reconcile-all re-decides a review when its candidates changed', () async {
    final api = WiringApi()
      ..arrive(1, 'Synthetic one', now)
      ..arrive(2, 'Synthetic two', now.add(const Duration(minutes: 1)));
    Observation read(int amount) => Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:m.litertlm',
      amountMinor: amount,
      direction: Direction.debit,
      reference: 'R1',
    );
    Future<void> store(int id, Observation o) async {
      final m = PendingEvent.fromMap(api.inbox[id - 1]).message;
      final applied = o.withMessage(m);
      await api.complete(id, status: 'processed', resultJson: observationJson(applied, m.body));
      await ledger.record(m, applied);
    }

    await store(1, read(50000));
    await store(2, read(100)); // same reference, other amount → review
    expect((await ledger.observation('sms:2'))!.decision, 'review');
    // Message 1 is re-read with the amount of message 2: its transaction is
    // replaced, and message 2 now matches the new one.
    await store(1, read(100));
    expect((await ledger.observation('sms:2'))!.decision, 'review', reason: 'nothing re-decided it yet');

    expect(await reconcileAll(ledger, await api.events(), from: everything, fresh: api.events), 1);
    final two = (await ledger.observation('sms:2'))!;
    expect(two.decision, 'attach');
    expect(two.txnId, (await ledger.observation('sms:1'))!.txnId);
  });

  test("the apply job's rewrite pass records the reading it changes", () async {
    final api = WiringApi()..arrive(1, upiA, now);
    await processPendingQueue(api, now: () => now, ledger: ledger);
    expect((await ledger.posted()).single.verified, isFalse);
    // A model reading saved, but its job stopped before updating the row.
    final r = await api.llmPropose(smsExtractSystemPrompt, modelInput((await api.events()).single.message));
    await api.aiPut(readKey(1), jsonEncode(AiRead(raw: r.raw, model: 'm.litertlm', prompt: promptVersion, ms: 1).toJson()));
    // Stop the job right after the rewrite pass, before reconcile-all.
    api.cancelAfterCompletes = api.completes + 1;
    await runApplyJob(api, ledger: ledger);
    expect(api.completes, 2, reason: 'the reading was rewritten');
    final txn = (await ledger.posted()).single;
    expect(txn.verified, isTrue);
    expect((await ledger.observation('sms:1'))!.reader, 'ai:m.litertlm');
  });

  test('without a ledger (core build, or no key yet) the jobs still finish', () async {
    for (final code in ['UNSUPPORTED', 'KEYSTORE']) {
      final api = WiringApi()
        ..ledgerKeyError = code
        ..arrive(1, upiA, now);
      expect(await tryOpenLedger(api), isNull);
      expect(await processPendingQueue(api, now: () => now), 1);
      await runReadJob(api);
      await runApplyJob(api);
      expect(api.completed.keys, [1]);
    }
  });

  test('summary line', () {
    const s = LedgerSummary(posted: 12, verified: 9, linkedMessages: 15, review: 2, upcoming: 1);
    expect(ledgerSummaryLine(s), '12 transactions · 15 messages linked · 2 to review · 1 upcoming · 3 unverified');
  });
}
