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
import 'package:money_app/app/routes.dart';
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

  /// A source per capture queue event, over [source].
  final sources = <int, String>{};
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
        source: sources[id] ?? source,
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
    // The two most used labels and "Other…", which opens its category picker (T21).
    expect([for (final a in shown.actions) a.label], ['Rapido', 'Uber', 'Other…']);
    expect(shown.route, startsWith('money://txn/'));
    expect(shown.actions.last.route, isA<TxnRoute>().having((r) => r.section, 'section', TxnSection.category));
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

  // T21: any spend left as Other, here a card payment (synthetic shop).
  Future<void> cardSpend(String id, int amount, DateTime at) => rec(
    id,
    spend(amount, at, 'QWERTY 2391', merchant: 'Qwerty').withContext(
      occurredAt: at,
      institutionId: 'hdfc',
      source: MessageSource.sms,
      rail: railIn('Rs.${amount ~/ 100} spent on Card x2391 at QWERTY'),
    ),
  );

  test(
    'a new shop in Other is ask once\'s question, never two for one payment; its next payment is a quick label',
    () async {
      await cardSpend('sms:1', 46000, DateTime(2026, 12, 15, 11, 30));
      await run(JobKind.insights);
      expect([for (final n in notifier.shown) n.kind], [NudgeKind.askCategory]);
      await run(JobKind.insights);
      expect([for (final n in notifier.shown) n.kind], [NudgeKind.askCategory], reason: 'asked: still one');
      // Unanswered, and paid there again: that payment gets a quick label.
      now = DateTime(2026, 12, 15, 13);
      await cardSpend('sms:2', 12000, DateTime(2026, 12, 15, 12, 50));
      await run(JobKind.insights);
      expect(
        [for (final n in notifier.shown) (n.kind, n.title)],
        [(NudgeKind.askCategory, 'Qwerty: which category?'), (NudgeKind.quickLabel, '₹120 at Qwerty: what was it?')],
      );
    },
  );

  test('a quick label asked first, then ask once takes the payment: the quick label is taken back', () async {
    // Ask once off when the quick label is asked (in the review's case: the
    // model had not named the business yet).
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.askCategory), false);
    await cardSpend('sms:1', 46000, DateTime(2026, 12, 15, 11, 30));
    await run(JobKind.insights);
    final label = notifier.shown.single;
    expect(label.kind, NudgeKind.quickLabel);
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.askCategory), true);
    now = DateTime(2026, 12, 15, 12, 10);
    await run(JobKind.insights);
    expect([for (final n in notifier.shown) n.kind], [NudgeKind.quickLabel, NudgeKind.askCategory]);
    expect(notifier.cancelled, contains(NudgeCenter.notificationId(NudgeKind.quickLabel, label.tag!)));
  });

  test('a payee ask once will not ask about (its newest payment not live) never takes a quick label back', () async {
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.askCategory), false);
    await cardSpend('sms:1', 46000, DateTime(2026, 12, 15, 11, 30));
    await run(JobKind.insights);
    final label = notifier.shown.single;
    expect(label.kind, NudgeKind.quickLabel);
    // A newer payment to the same shop from a history import (not live).
    api.sources[2] = 'sms-history';
    await cardSpend('sms:2', 12000, DateTime(2026, 12, 15, 11, 45));
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.askCategory), true);
    now = DateTime(2026, 12, 15, 12, 10);
    await run(JobKind.insights);
    expect([for (final n in notifier.shown) n.kind], [NudgeKind.quickLabel], reason: 'ask once does not ask');
    expect(notifier.cancelled, isNot(contains(NudgeCenter.notificationId(NudgeKind.quickLabel, label.tag!))));
  });

  test('no quick label about a shop while its ask-once question is on screen; one once it is gone', () async {
    await cardSpend('sms:1', 46000, DateTime(2026, 12, 15, 11, 30));
    await run(JobKind.insights);
    final ask = notifier.shown.single;
    expect(ask.kind, NudgeKind.askCategory);
    // Its question and the new payment's own notification are on screen.
    notifier.onScreen = {ask.id, NudgeCenter.notificationId(NudgeKind.newPayment, newPaymentTag(2))};
    now = DateTime(2026, 12, 15, 13);
    await cardSpend('sms:2', 12000, DateTime(2026, 12, 15, 12, 50));
    await run(JobKind.insights);
    expect(notifier.shown, hasLength(1), reason: 'its question is still up');
    notifier.onScreen = null;
    await run(JobKind.insights);
    expect([for (final n in notifier.shown) n.kind], [NudgeKind.askCategory, NudgeKind.quickLabel]);
  });

  test('a card payment left as Other: asked with two labels and "Other…"; a tapped label applies to it', () async {
    // Ask once off: quick labels have every payment left as Other.
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.askCategory), false);
    await cardSpend('sms:1', 46000, DateTime(2026, 12, 15, 11, 30));
    final before = (await snapshot()).txns.single;
    expect((before.category, before.categoryChosen, before.upi), (Category.other, false, false));
    await run(JobKind.insights);
    final shown = notifier.shown.single;
    expect((shown.kind, shown.title), (NudgeKind.quickLabel, '₹460 at Qwerty: what was it?'));
    expect([for (final a in shown.actions) a.label], ['Rapido', 'Uber', 'Other…']);
    expect(shown.actions.last.route, TxnRoute(before.id!, section: TxnSection.category));
    expect(notifier.cancelled, [NudgeCenter.notificationId(NudgeKind.newPayment, 'sms:1')], reason: 'one per payment');
    await run(JobKind.insights);
    expect(notifier.shown, hasLength(1));

    await NudgeActionInbox(api.kv).add(NudgeKind.quickLabel, shown.tag!, quickLabelAction(rapido), now);
    await run(JobKind.nudgeAction);
    final after = (await snapshot()).txns.single;
    expect((after.title, after.category, after.label?.remembered), ('Rapido', Category.transport, false));
    expect(after.labelOptions, isEmpty);
  });

  test('a known category is never asked; one the owner picks later takes the question back', () async {
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.askCategory), false);
    await rec('sms:1', spend(30000, DateTime(2026, 12, 15, 11), 'SWIGGY', merchant: 'Swiggy'));
    await rec(
      'sms:2',
      spend(
        30000,
        DateTime(2026, 12, 15, 11, 5),
        'QWERTY',
        merchant: 'Qwerty',
      ).withContext(occurredAt: DateTime(2026, 12, 15, 11, 5), institutionId: 'hdfc', source: MessageSource.sms),
    );
    final s0 = await snapshot();
    expect(s0.txns.firstWhere((t) => t.title == 'Swiggy').labelOptions, isEmpty, reason: 'Food, by the table');
    await cardSpend('sms:3', 46000, DateTime(2026, 12, 15, 11, 30));
    await cardSpend('sms:4', 12000, DateTime(2026, 12, 15, 11, 40));
    await run(JobKind.insights);
    final asked = {for (final n in notifier.shown) n.title};
    expect(asked, containsAll(['₹460 at Qwerty: what was it?', '₹120 at Qwerty: what was it?']));
    expect(asked.any((t) => t.contains('Swiggy')), isFalse);

    final s = await snapshot();
    final first = s.txns.firstWhere((t) => t.amountMinor == 46000);
    final second = s.txns.firstWhere((t) => t.amountMinor == 12000);
    // Picked for this payment in the app: its question goes at once.
    await source().choosePaymentCategory(first.id!, Category.shopping);
    expect(notifier.cancelled.last, NudgeCenter.notificationId(NudgeKind.quickLabel, quickLabelTagOf(first.id!)));
    // Payee memory learns the shop's category (picked on another payment):
    // the next run takes the other question back.
    final viaPayee = s.txns.firstWhere((t) => t.amountMinor == 30000 && t.title == 'Qwerty');
    await source().chooseCategory(viaPayee.payeeRef!, Category.shopping, on: viaPayee);
    await run(JobKind.insights);
    expect(notifier.cancelled, contains(NudgeCenter.notificationId(NudgeKind.quickLabel, quickLabelTagOf(second.id!))));
    expect((await snapshot()).txns.where((t) => t.labelOptions.isNotEmpty), isEmpty);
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
    Txn txn(int amount) => s.txns.firstWhere((t) => t.amountMinor == amount);
    // As a UPI payment to a person (T20): only the one by its reference.
    bool toPerson(int amount) => quickLabelable(txn(amount), null, const []);
    expect(toPerson(14000), isTrue);
    expect(toPerson(9000), isFalse, reason: 'not a UPI reference');
    expect(toPerson(200000), isFalse, reason: 'an ATM');
    expect(toPerson(64800), isFalse, reason: 'a card');
    expect(toPerson(90000), isFalse, reason: 'IMPS');
    // Since T21 every one of them left as Other is offered labels too.
    for (final a in [14000, 9000, 200000, 64800, 90000]) {
      expect(txn(a).labelOptions, isNotEmpty, reason: 'left as Other');
    }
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
