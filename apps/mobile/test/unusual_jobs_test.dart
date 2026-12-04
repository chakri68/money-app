// All messages, payees, UPI ids and amounts in this file are synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/job_runner.dart' show JobLog;
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/unusual_charges.dart';
import 'package:money_app/capture/app_jobs.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'ask_once_jobs_test.dart' show spend;
import 'ledger_snapshot_test.dart' show message;

/// The capture channel's store, in memory (no platform).
class _Api extends CaptureApi {
  final kv = MemoryKeyValueStore({Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 8))!});

  @override
  Future<Map<String, String>> aiGet(String prefix) => kv.read(prefix);
  @override
  Future<void> aiPut(String key, String json) => kv.write(key, json);
  @override
  Future<bool> aiUpdate(String key, String? expected, String json) => kv.update(key, expected, json);
  @override
  Future<void> aiDelete(String key) => kv.delete(key);
  @override
  Future<void> widgetRefresh() async {}
  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => const [];
  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true);

  /// A model installed and selected, or none.
  bool model = false;
  @override
  Future<List<LlmModel>> llmModels() async => [
    if (model) LlmModel.fromMap({'name': 'test', 'bytes': 1, 'active': true, 'loaded': false}),
  ];
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late _Api api;
  late MemoryJobScheduler jobs;
  late MemoryNudgeNotifier notifier;
  late NudgeCenter nudges;
  late DateTime now;

  setUp(() async {
    store = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
    api = _Api();
    jobs = MemoryJobScheduler();
    notifier = MemoryNudgeNotifier();
    now = DateTime(2026, 12, 15, 12);
    nudges = NudgeCenter(prefs: prefsOf(api), store: api.kv, notifier: notifier, jobs: jobs, now: () => now);
    // Not the first run (which records without alerting).
    await UnusualLog(api.kv).markSince(DateTime(2026, 1, 1));
  });
  tearDown(() => store.close());

  Future<void> run(JobKind kind) =>
      runAppJob(api, kind, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
  Iterable<ShownNudge> alerts() => notifier.shown.where((n) => n.kind == NudgeKind.unusual);
  const shop = PayeeKey(Direction.debit, 'big gadget store');

  test('the insights job alerts about a new payee once; "This is fine" from the notification teaches payee memory', () async {
    // Paid months ago to a grocer: history, never scored.
    for (var i = 0; i < 3; i++) {
      await rec('sms:g$i', spend(20000, DateTime(2026, 9, 1 + i, 12), 'grocer@okbank', merchant: 'Corner Grocer'));
    }
    await rec('sms:1', spend(1840000, DateTime(2026, 12, 15, 11), 'biggadget@okbank', merchant: 'Big Gadget Store'));
    await run(JobKind.insights);
    final alert = alerts().single;
    expect(alert.title, '₹18,400 at Big Gadget Store');
    expect(alert.body, 'New payee, more than ₹2,000.');
    expect(alert.route, startsWith('money://txn/'));

    // Again (no change, then a later payment elsewhere): never twice.
    await run(JobKind.insights);
    now = now.add(const Duration(minutes: 5));
    await rec('sms:2', spend(30000, DateTime(2026, 12, 15, 12, 4), 'grocer@okbank', merchant: 'Corner Grocer'));
    await run(JobKind.insights);
    expect(alerts(), hasLength(1));

    // The button: the receiver stores the tap; the nudgeAction job applies it.
    await NudgeActionInbox(CaptureKeyValueStore(api)).add(NudgeKind.unusual, alert.tag!, unusualFineAction, now);
    await run(JobKind.nudgeAction);
    final p = (await store.payeeProfile(shop))!;
    expect(p.fine.keys, {'newPayee'});
    expect(notifier.cancelled, contains(NudgeCenter.notificationId(NudgeKind.unusual, alert.tag!)));
  });

  test('a parser-only reading: with a model it waits for the read, and the unusual job scores it an hour on', () async {
    Observation parsed(String counterparty, DateTime at) => Observation(
      status: ObservationStatus.parsed,
      parser: genericParserId,
      kind: ObservationKind.transaction,
      amountMinor: 1840000,
      direction: Direction.debit,
      accountLast4: '1234',
      counterparty: counterparty,
      occurredAt: at,
      institutionId: 'hdfc',
      source: MessageSource.sms,
    );
    api.model = true;
    await rec('sms:1', parsed('biggadget@okbank', DateTime(2026, 12, 15, 11, 50)));
    await run(JobKind.insights);
    expect(alerts(), isEmpty);
    expect(await UnusualLog(api.kv).all(), isEmpty);
    expect(jobs.scheduled[JobKind.unusual], DateTime(2026, 12, 15, 12, 50));
    // The model never verifies it: the follow-up scores it as it stands.
    now = DateTime(2026, 12, 15, 12, 50);
    await run(JobKind.unusual);
    expect(alerts().single.title, startsWith('₹18,400'));
    expect((await JobLog(api.kv).last(JobKind.unusual))?.finished, isTrue);

    // No model: scored at once.
    api.model = false;
    await rec('sms:2', parsed('othershop@okbank', DateTime(2026, 12, 15, 12, 45)));
    await run(JobKind.insights);
    expect(alerts(), hasLength(2));
  });

  test('a card bill payment (a transfer) and income never alert', () async {
    final income = Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:test',
      kind: ObservationKind.transaction,
      amountMinor: 9000000,
      direction: Direction.credit,
      accountLast4: '1234',
      counterparty: 'stranger@okbank',
      occurredAt: DateTime(2026, 12, 15, 3),
      institutionId: 'hdfc',
      source: MessageSource.sms,
    );
    await rec('sms:1', income);
    await run(JobKind.insights);
    expect(alerts(), isEmpty);
  });

  test('on the sheet (the ledger source): the mark goes, the alert is taken back; Undo puts the flags back', () async {
    for (var i = 0; i < 4; i++) {
      await rec('sms:g$i', spend(20000, DateTime(2026, 11, 1 + 7 * i, 12), 'biggadget@okbank', merchant: 'Big Gadget Store'));
    }
    await rec('sms:1', spend(150000, DateTime(2026, 12, 15, 11), 'biggadget@okbank', merchant: 'Big Gadget Store'));
    await run(JobKind.insights);
    expect(alerts().single.body, '7× the usual ₹200 there.');

    final source = LedgerMoneySource(api, now: () => now, ledger: store, jobs: jobs, nudges: nudges);
    var s = await source.load();
    final txn = s.txns.firstWhere((t) => t.amountMinor == 150000);
    expect(txn.unusual!.label, 'Unusual: far above usual');
    final undo = await source.markUnusualFine(txn);
    expect((await store.payeeProfile(shop))!.fineAmounts, {'farAboveUsual': 150000});
    expect(notifier.cancelled, contains(NudgeCenter.notificationId(NudgeKind.unusual, 'unusual:${txn.id}')));
    s = await source.load();
    expect(s.txns.firstWhere((t) => t.id == txn.id).unusual, isNull);

    await undo();
    expect((await store.payeeProfile(shop))!.fine, isEmpty);
    s = await source.load();
    expect(s.txns.firstWhere((t) => t.id == txn.id).unusual, isNotNull);
  });
}
