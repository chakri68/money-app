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

  /// A local model is installed (and active).
  bool model = false;

  @override
  Future<List<LlmModel>> llmModels() async => [
    if (model) LlmModel.fromMap({'name': 'm', 'bytes': 1, 'active': true, 'loaded': false}),
  ];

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
  // "Remember this UPI ID" keys the UPI id itself.
  final upiId = PayeeKey(Direction.debit, 'upi:ramesh.kumar@okexample');
  final rapido = QuickLabel('Rapido', Category.transport);

  // `load()` needs the capture build's capabilities: the jobs' snapshot
  // reads the same saved state.
  Future<MoneySnapshot> snapshot() async {
    final (:labels, :quickLabels, :ownUpiId) = await quickLabelState(api);
    return snapshotFromLedger(
      store,
      trackFrom: DateTime(2026, 8),
      now: now,
      labels: labels,
      quickLabels: quickLabels,
      ownUpiId: ownUpiId,
    );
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
      await rec('sms:2', spend(21000, DateTime(2026, 12, 15, 10), 'suresh.rao@okexample'));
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
    expect((await store.payeeProfile(upiId))?.displayName, 'Chai stall');
    expect((await store.payeeProfile(upiId))?.category, 'food');
    expect((await store.payeeProfile(driver))?.displayName, isNull, reason: 'not by the name shown');
    await rec('sms:2', spend(2500, DateTime(2026, 12, 15, 8), 'ramesh.kumar@okexample'));
    final s = await snapshot();
    final later = s.txns.firstWhere((t) => t.amountMinor == 2500);
    expect((later.title, later.category, later.label?.remembered), ('Chai stall', Category.food, true));
    expect(later.labelOptions, isEmpty, reason: 'remembered: nothing to ask');
    await run(JobKind.insights);
    expect(notifier.shown.where((n) => n.kind == NudgeKind.quickLabel), isEmpty);
    // "Forget" on the later one: the UPI id is no longer remembered.
    await source().unlabelPayment(later);
    expect((await store.payeeProfile(upiId))?.displayName, isNull);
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

  /// A confirmed format's reading of a spend: never a merchant name.
  Observation byFormat(int amount, DateTime at, String counterparty, {String? reference}) => Observation(
    status: ObservationStatus.parsed,
    parser: 'rule:testbk-upi',
    kind: ObservationKind.transaction,
    amountMinor: amount,
    direction: Direction.debit,
    accountLast4: '1234',
    counterparty: counterparty,
    reference: reference,
    occurredAt: at,
    institutionId: 'hdfc',
    source: MessageSource.sms,
  );

  test('read by a confirmed format with a model installed: asked only once the model read it, or an hour on', () async {
    api.model = true;
    await rec('sms:1', byFormat(14000, DateTime(2026, 12, 15, 11, 40), 'ramesh.kumar@okexample'));
    await run(JobKind.insights);
    expect(notifier.shown, isEmpty, reason: 'the model may still name a business');
    now = DateTime(2026, 12, 15, 12, 41);
    await run(JobKind.unusual);
    expect([for (final n in notifier.shown) n.kind], [NudgeKind.quickLabel]);
  });

  test('"Sent Rs… To NAME … Ref <12 digits>": a UPI payment by its reference, offered by the name', () async {
    // The rail as `withMessage` reads it from each (synthetic) message's text.
    Observation said(Observation o, String body) =>
        o.withContext(occurredAt: o.occurredAt, institutionId: o.institutionId, source: o.source, rail: railIn(body));
    // Each its own reference: messages sharing one are joined as one payment.
    const ref = '512345678901';
    await rec(
      'sms:1',
      said(
        byFormat(14000, DateTime(2026, 12, 15, 11, 30), 'REKHA', reference: ref),
        'Sent Rs.140.00 From Bank A/C *1234 To REKHA On 15/12/26 Ref $ref',
      ),
    );
    await rec('sms:2', byFormat(9000, DateTime(2026, 12, 15, 11, 35), 'SURESH', reference: 'AB1234'));
    await rec(
      'sms:3',
      said(
        byFormat(200000, DateTime(2026, 12, 15, 11, 36), 'ATM 0042', reference: '512345678903'),
        'Rs.2000 withdrawn at ATM 0042 from A/c *1234 Ref 512345678903',
      ),
    );
    await rec(
      'sms:4',
      said(
        byFormat(64800, DateTime(2026, 12, 15, 11, 37), 'TESTSHOP', reference: '512345678904'),
        'Rs.648 spent on Card x2391 at TESTSHOP Ref 512345678904',
      ),
    );
    await rec(
      'sms:5',
      said(
        byFormat(90000, DateTime(2026, 12, 15, 11, 38), 'ASHA', reference: '512345678905'),
        'Rs.900 sent via IMPS from A/c *1234 to ASHA Ref 512345678905',
      ),
    );
    final s = await snapshot();
    List<QuickLabel> offered(int amount) => s.txns.firstWhere((t) => t.amountMinor == amount).labelOptions;
    expect(offered(14000), isNotEmpty);
    expect(offered(9000), isEmpty, reason: 'not a UPI reference');
    expect(offered(200000), isEmpty, reason: 'an ATM');
    expect(offered(64800), isEmpty, reason: 'a card');
    expect(offered(90000), isEmpty, reason: 'IMPS');
    // Someone the owner knows by that name: not offered.
    await store.personNamed('Rekha Sharma');
    expect((await snapshot()).txns.firstWhere((t) => t.amountMinor == 14000).labelOptions, isEmpty);
  });

  test('only while its new-payment notification is on screen: never one swiped away or in a summary', () async {
    final own = NudgeCenter.notificationId(NudgeKind.newPayment, newPaymentTag(1));
    notifier.onScreen = {};
    await rec('sms:1', spend(14000, DateTime(2026, 12, 15, 11, 30), 'ramesh.kumar@okexample'));
    await run(JobKind.insights);
    expect(notifier.shown, isEmpty, reason: 'swiped away');
    notifier.onScreen = {NudgeCenter.notificationId(NudgeKind.newPayment, 'sms:summary')};
    await run(JobKind.insights);
    expect(notifier.shown, isEmpty, reason: 'a summary announced it');
    notifier.onScreen = {own};
    await run(JobKind.insights);
    expect(notifier.shown.single.kind, NudgeKind.quickLabel);
    expect(notifier.cancelled, [own]);
    // New-payment notifications off: nothing to replace, so asked anyway.
    await rec('sms:2', spend(9000, DateTime(2026, 12, 15, 11, 40), 'suresh.rao@okexample'));
    notifier.onScreen = {};
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.newPayment), false);
    await run(JobKind.insights);
    expect(notifier.shown, hasLength(2));
  });

  test('a question that no longer applies is taken back (someone added with that UPI id)', () async {
    await rec('sms:1', spend(14000, DateTime(2026, 12, 15, 11, 30), 'ramesh.kumar@okexample'));
    await run(JobKind.insights);
    final tag = notifier.shown.single.tag!;
    final person = await store.personNamed('Ramesh');
    await store.addPersonVpa(person.id, 'ramesh.kumar@okexample');
    notifier.cancelled.clear();
    await run(JobKind.insights);
    expect(notifier.cancelled, [NudgeCenter.notificationId(NudgeKind.quickLabel, tag)]);
  });

  test("never the owner's own UPI id", () async {
    await prefsOf(api).setOwnerUpi('ramesh.kumar@okexample');
    await rec('sms:1', spend(14000, DateTime(2026, 12, 15, 11, 30), 'ramesh.kumar@okexample'));
    expect((await snapshot()).txns.single.labelOptions, isEmpty);
  });

  test('labels travel with a backup (their own key prefix)', () {
    expect(BackupScope.includes('${PaymentLabels.prefix}7'), isTrue);
  });
}
