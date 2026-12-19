// All messages, payees, UPI ids and amounts in this file are synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/entry_actions.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/quick_labels.dart' show quickLabelTagOf;
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/capture/app_jobs.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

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

  /// How the queued messages were captured (all alike), and when.
  String source = 'sms-live';
  DateTime Function() receivedAt = DateTime.now;

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => [
    for (final id in ids)
      QueuedMessage(
        id: id,
        sentAt: receivedAt(),
        sender: 'XX-TESTBK',
        body: 'synthetic',
        source: source,
        receivedAt: receivedAt(),
      ),
  ];
}

/// A model reading of a spend: [merchant] is its `merchant_name`.
Observation spend(int amount, DateTime at, String counterparty, {String? merchant}) => Observation(
  status: ObservationStatus.parsed,
  parser: 'ai:test',
  kind: ObservationKind.transaction,
  amountMinor: amount,
  direction: Direction.debit,
  accountLast4: '1234',
  counterparty: counterparty,
  merchantSuggestion: merchant,
  occurredAt: at,
  institutionId: 'hdfc',
  source: MessageSource.sms,
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late _Api api;
  late MemoryJobScheduler jobs;
  late MemoryNudgeNotifier notifier;
  late NudgeCenter nudges;
  late DateTime now;

  setUp(() {
    store = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
    api = _Api();
    jobs = MemoryJobScheduler();
    notifier = MemoryNudgeNotifier();
    now = DateTime(2026, 12, 15, 12);
    api.receivedAt = () => now;
    nudges = NudgeCenter(prefs: prefsOf(api), store: api.kv, notifier: notifier, jobs: jobs, now: () => now);
  });
  tearDown(() => store.close());

  Future<void> run(JobKind kind) =>
      runAppJob(api, kind, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
  final cafe = PayeeKey(Direction.debit, 'acme cafe');
  final askId = NudgeCenter.notificationId(NudgeKind.askCategory, 'ask:acme cafe');

  test('the insights job asks about a new business once, and marks it asked in payee memory', () async {
    await rec('sms:1', spend(42000, DateTime(2026, 12, 15, 10), 'ACMECAFE.40912345@okicici', merchant: 'Acme Cafe'));
    await run(JobKind.insights);
    final shown = notifier.shown.single;
    expect(
      (shown.kind, shown.title, shown.tag),
      (NudgeKind.askCategory, 'Acme Cafe: which category?', 'ask:acme cafe'),
    );
    expect(shown.route, startsWith('money://txn/'));
    expect(shown.route, endsWith('?section=category'));
    expect(shown.actions.map((a) => a.id), ['cat:food', 'cat:groceries', 'cat:shopping']);
    expect((await store.payeeProfile(cafe))?.askedCategoryAt, isNotNull);
    expect(jobs.scheduled.containsKey(JobKind.ask), isFalse, reason: 'nobody else waits');

    // The ledger changes (another payment to them): never asked again.
    now = now.add(const Duration(hours: 3));
    await rec('sms:2', spend(18000, DateTime(2026, 12, 15, 14), 'ACMECAFE.40912345@okicici', merchant: 'Acme Cafe'));
    await run(JobKind.insights);
    expect(notifier.shown.where((n) => n.kind == NudgeKind.askCategory), hasLength(1));
    // Still in Other: that later payment gets a quick label (T21), never the first one.
    expect([for (final n in notifier.shown) n.kind], [NudgeKind.askCategory, NudgeKind.quickLabel]);
  });

  test('a renamed payee with a stored profile is not new (found by its raw counterparty)', () async {
    // Paid long ago under one name; the user set a usual amount then.
    await rec('sms:1', spend(42000, DateTime(2026, 10, 1, 10), 'acme.cafe@okicici'));
    await run(JobKind.insights);
    await store.setPayeeUsualAmount(PayeeKey(Direction.debit, 'acme cafe', raw: 'acme.cafe@okicici'), 42000);
    // Now the model names them otherwise: "Acme Coffee", no payments yet under it.
    now = now.add(const Duration(minutes: 1));
    await rec('sms:2', spend(42000, DateTime(2026, 12, 15, 10), 'acme.cafe@okicici', merchant: 'Acme Coffee'));
    await run(JobKind.insights);
    // Not asked once: the payment, live and left as Other, gets a quick label (T21), and only that.
    expect([for (final n in notifier.shown) n.kind], [NudgeKind.quickLabel]);
  });

  test('a hand entry to a person (payee typed, category left as shown) is never asked', () async {
    final source = LedgerMoneySource(api, now: () => now, ledger: store, jobs: jobs, nudges: nudges);
    await source.addEntry(EntryInput(amountMinor: 50000, credit: false, at: now, payee: 'Ravi'));
    await run(JobKind.insights);
    expect(notifier.shown, isEmpty);
  });

  test('only payments captured live: not a history import, not an old message read late', () async {
    await rec('sms:1', spend(42000, DateTime(2026, 12, 15, 10), 'ACMECAFE.40912345@okicici', merchant: 'Acme Cafe'));
    api.source = 'sms-history';
    await run(JobKind.insights);
    expect(notifier.shown, isEmpty);
    api
      ..source = 'sms-live'
      ..receivedAt = () => now.subtract(const Duration(days: 2));
    now = now.add(const Duration(minutes: 1));
    await run(JobKind.ask);
    expect(notifier.shown, isEmpty);
    api.receivedAt = () => now;
    await run(JobKind.ask);
    expect(notifier.shown, hasLength(1));
  });

  test('a person paid by UPI is never asked (quick labels offer theirs instead, T20)', () async {
    await rec('sms:1', spend(50000, DateTime(2026, 12, 15, 10), 'rahul.sharma@okaxis'));
    await run(JobKind.insights);
    expect([for (final n in notifier.shown) n.kind], [NudgeKind.quickLabel]);
  });

  test('two waiting: the newest now, the other from the ask job an hour later', () async {
    await rec('sms:1', spend(42000, DateTime(2026, 12, 15, 9), 'x', merchant: 'Alpha Diner'));
    await rec('sms:2', spend(42000, DateTime(2026, 12, 15, 10), 'y', merchant: 'Beta Bakes'));
    await run(JobKind.insights);
    expect(notifier.shown.map((n) => n.tag), ['ask:beta bakes']);
    expect(jobs.scheduled[JobKind.ask], now.add(const Duration(hours: 1)));
    now = now.add(const Duration(hours: 1));
    await run(JobKind.ask);
    expect(notifier.shown.map((n) => n.tag), ['ask:beta bakes', 'ask:alpha diner']);
    expect((await JobLog(api.kv).last(JobKind.ask))?.finished, isTrue);
  });

  test('a tapped button: the nudgeAction job chooses the category, cancels the question, chains insights', () async {
    await rec('sms:1', spend(42000, DateTime(2026, 12, 15, 10), 'ACMECAFE.40912345@okicici', merchant: 'Acme Cafe'));
    await run(JobKind.insights);
    // What Kotlin's NudgeActionReceiver stores.
    await NudgeActionInbox(api.kv).add(NudgeKind.askCategory, 'ask:acme cafe', 'cat:food', now);
    jobs.chained.clear();
    await run(JobKind.nudgeAction);
    expect((await store.payeeProfile(cafe))?.category, 'food');
    expect(notifier.cancelled, contains(askId));
    expect(api.kv.entries.keys.where((k) => k.startsWith(NudgeActionInbox.prefix)), isEmpty);
    expect(jobs.chained, [JobKind.insights]);
    expect((await JobLog(api.kv).last(JobKind.nudgeAction))?.finished, isTrue);

    // Run again (WorkManager retried it): nothing to apply.
    jobs.chained.clear();
    await run(JobKind.nudgeAction);
    expect(jobs.chained, isEmpty);
    expect((await store.payeeProfile(cafe))?.category, 'food');
  });

  test('without a ledger the taps wait, and the job tries again later', () async {
    await NudgeActionInbox(api.kv).add(NudgeKind.askCategory, 'ask:acme cafe', 'cat:food', now);
    await runAppJob(api, JobKind.nudgeAction, clock: () => now, scheduler: jobs, nudges: nudges);
    expect((await NudgeActionInbox(api.kv).pending()).taps, hasLength(1));
    expect(jobs.scheduled[JobKind.nudgeAction], now.add(nudgeActionRetry));
  });

  test("answering in the app (the payment's sheet, or an entry with the payee) cancels the question", () async {
    await rec('sms:1', spend(42000, DateTime(2026, 12, 15, 10), 'ACMECAFE.40912345@okicici', merchant: 'Acme Cafe'));
    await run(JobKind.insights);
    // Asking took away the payment's new-payment notification (one per payment).
    notifier.cancelled.clear();
    final source = LedgerMoneySource(api, now: () => now, ledger: store, jobs: jobs, nudges: nudges);
    final txn = (await snapshotFromLedger(store, trackFrom: DateTime(2026, 8), now: now)).txns.single;
    await source.chooseCategory(txn.payeeRef!, Category.food, on: txn);
    // Its quick label too, had there been one (T21).
    expect(notifier.cancelled, [askId, NudgeCenter.notificationId(NudgeKind.quickLabel, quickLabelTagOf(txn.id!))]);
    expect((await store.payeeProfile(cafe))?.category, 'food');

    notifier.cancelled.clear();
    await source.addEntry(
      EntryInput(amountMinor: 9000, credit: false, at: now, payee: 'Acme Cafe', category: Category.groceries),
    );
    expect(notifier.cancelled, [askId]);
  });
}
