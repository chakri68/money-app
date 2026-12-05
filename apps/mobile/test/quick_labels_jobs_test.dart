// All messages, payees, UPI ids and amounts in this file are synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/ask.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/insights.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/quick_labels.dart';
import 'package:money_app/app/snapshot.dart';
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

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late _Api api;
  late MemoryJobScheduler jobs;
  late MemoryNudgeNotifier notifier;
  late NudgeCenter nudges;
  late DateTime now;

  setUp(() {
    store = LedgerStore.open(NativeDatabase.memory());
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
  LedgerMoneySource source() => LedgerMoneySource(api, now: () => now, ledger: store, jobs: jobs, nudges: nudges);
  final driver = PayeeKey(Direction.debit, 'ramesh kumar', raw: 'ramesh.kumar@okexample');
  final rapido = QuickLabel('Rapido', Category.transport);

  // `load()` needs the capture build's capabilities: the jobs' snapshot
  // reads the same saved state.
  Future<MoneySnapshot> snapshot() async {
    final (:labels, :quickLabels) = await quickLabelState(api);
    return snapshotFromLedger(store, trackFrom: DateTime(2026, 8), now: now, labels: labels, quickLabels: quickLabels);
  }

  test('a live UPI payment to a person: its question replaces its new-payment notification, once', () async {
    await rec('sms:1', spend(14000, DateTime(2026, 12, 15, 11, 30), 'ramesh.kumar@okexample'));
    await run(JobKind.insights);
    final shown = notifier.shown.single;
    expect((shown.kind, shown.title), (NudgeKind.quickLabel, '₹140 to Ramesh Kumar'));
    expect(shown.tag, startsWith('label:'));
    expect(shown.lockScreen, 'A payment to label');
    expect([for (final a in shown.actions) a.label], ['Rapido', 'Uber', 'Ola']);
    expect(shown.route, startsWith('money://txn/'));
    expect(notifier.cancelled, [NudgeCenter.notificationId(NudgeKind.newPayment, 'sms:1')]);
    // A later run (another payment elsewhere) never asks again.
    await run(JobKind.insights);
    expect(notifier.shown, hasLength(1));
  });

  test('never a business, a history import, or with the kind off', () async {
    await rec('sms:1', spend(14000, DateTime(2026, 12, 15, 11), 'ramesh.kumar@okexample', merchant: 'Acme Cabs'));
    api.source = 'sms-history';
    await rec('sms:2', spend(9000, DateTime(2026, 12, 15, 11, 10), 'suresh.rao@okexample'));
    await run(JobKind.insights);
    expect(notifier.shown.where((n) => n.kind == NudgeKind.quickLabel), isEmpty);
    api.source = 'sms-live';
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.quickLabel), false);
    await run(JobKind.insights);
    expect(notifier.shown.where((n) => n.kind == NudgeKind.quickLabel), isEmpty);
    // The sheet still offers them.
    expect((await snapshot()).txns.firstWhere((t) => t.amountMinor == 9000).labelOptions, isNotEmpty);
  });

  test(
    'a tapped label: the payment is Rapido (Transport) for insights and Ask; the UPI id is not remembered',
    () async {
      await rec('sms:1', spend(14000, DateTime(2026, 12, 15, 11, 30), 'ramesh.kumar@okexample'));
      await rec('sms:2', spend(21000, DateTime(2026, 12, 15, 9), 'suresh.rao@okexample'));
      await run(JobKind.insights);
      final tags = [for (final n in notifier.shown) n.tag];
      expect(tags, hasLength(2));
      final inbox = NudgeActionInbox(api.kv);
      for (final (i, tag) in tags.indexed) {
        await inbox.add(NudgeKind.quickLabel, tag!, quickLabelAction(rapido), now, n: i);
      }
      jobs.chained.clear();
      await run(JobKind.nudgeAction);
      expect(jobs.chained, contains(JobKind.insights));
      expect(
        notifier.cancelled,
        containsAll([for (final t in tags) NudgeCenter.notificationId(NudgeKind.quickLabel, t!)]),
      );

      final s = await snapshot();
      for (final t in s.txns) {
        expect(
          (t.title, t.category, t.payeeRef?.key, t.label?.remembered),
          ('Rapido', Category.transport, 'rapido', false),
        );
      }
      expect((await store.payeeProfile(driver))?.displayName, isNull, reason: 'each ride is another driver');
      // Insights and Ask see one payee, "Rapido": "how much on Rapido last month" counts both.
      final vocab = askVocabularyOf(s);
      final found = matchName('Rapido', vocab.payees);
      expect(found, isA<NameFound>());
      final spec = QuerySpec.read({
        'period': 'this_month',
        'payees': ['Rapido'],
      }).spec!;
      final answer = answerAsk(resolveAsk(spec, vocab, now: now) as AskQuery, paymentsOf(s.txns));
      expect(answer.value, 35000);
      final byCategory = evaluate(SpendQuery(period: Period.month(now), groupBy: GroupBy.category), paymentsOf(s.txns));
      expect(byCategory.groups.single.key, 'transport');
      // Labelled: never offered again, never asked about by ask once.
      expect(s.txns.every((t) => t.labelOptions.isEmpty), isTrue);
    },
  );

  test('labelled on the sheet, then Undo: back to how it was; its question goes', () async {
    await rec('sms:1', spend(14000, DateTime(2026, 12, 15, 11, 30), 'ramesh.kumar@okexample'));
    await run(JobKind.insights);
    final before = (await snapshot()).txns.single;
    expect(before.labelOptions.map((l) => l.name), ['Rapido', 'Uber', 'Ola']);
    final undo = await source().labelPayment(before, rapido);
    expect(notifier.cancelled.last, NudgeCenter.notificationId(NudgeKind.quickLabel, quickLabelTagOf(before.id!)));
    final labelled = (await snapshot()).txns.single;
    expect((labelled.title, labelled.category, labelled.categoryChosen), ('Rapido', Category.transport, true));
    await undo();
    final after = (await snapshot()).txns.single;
    expect(
      (after.title, after.category, after.categoryChosen, after.label),
      (before.title, before.category, false, null),
    );
    expect(after.labelOptions, isNotEmpty, reason: 'offered again');
  });

  test('"Remember this UPI ID": later payments to it show the label; forgetting it from one', () async {
    final chai = QuickLabel('Chai stall', Category.food, remember: true);
    await prefsOf(api).setQuickLabels([rapido, chai]);
    await rec('sms:1', spend(2000, DateTime(2026, 12, 14, 8), 'ramesh.kumar@okexample'));
    final first = (await snapshot()).txns.single;
    await source().labelPayment(first, chai);
    expect((await store.payeeProfile(driver))?.displayName, 'Chai stall');
    expect((await store.payeeProfile(driver))?.category, 'food');
    await rec('sms:2', spend(2500, DateTime(2026, 12, 15, 8), 'ramesh.kumar@okexample'));
    final s = await snapshot();
    final later = s.txns.firstWhere((t) => t.amountMinor == 2500);
    expect((later.title, later.category, later.label?.remembered), ('Chai stall', Category.food, true));
    expect(later.labelOptions, isEmpty, reason: 'remembered: nothing to ask');
    await run(JobKind.insights);
    expect(notifier.shown.where((n) => n.kind == NudgeKind.quickLabel), isEmpty);
    // "Forget" on the later one: the UPI id is no longer remembered.
    await source().unlabelPayment(later);
    expect((await store.payeeProfile(driver))?.displayName, isNull);
    final again = await snapshot();
    expect(again.txns.firstWhere((t) => t.amountMinor == 2500).label, isNull);
    expect(again.txns.firstWhere((t) => t.amountMinor == 2000).title, 'Chai stall', reason: 'its own label stays');
  });

  test(
    'someone added later with that UPI id never takes a label back; unlabelled ones are no longer offered',
    () async {
      await rec('sms:1', spend(14000, DateTime(2026, 12, 15, 11), 'ramesh.kumar@okexample'));
      await rec('sms:2', spend(9000, DateTime(2026, 12, 15, 11, 30), 'ramesh.kumar@okexample'));
      final t = (await snapshot()).txns.firstWhere((t) => t.amountMinor == 14000);
      await source().labelPayment(t, rapido);
      final person = await store.personNamed('Ramesh');
      await store.addPersonVpa(person.id, 'ramesh.kumar@okexample');
      final s = await snapshot();
      expect(s.txns.firstWhere((t) => t.amountMinor == 14000).title, 'Rapido');
      expect(s.txns.firstWhere((t) => t.amountMinor == 9000).labelOptions, isEmpty);
    },
  );

  test('labels travel with a backup (their own key prefix)', () {
    expect(BackupScope.includes('${PaymentLabels.prefix}7'), isTrue);
  });
}
