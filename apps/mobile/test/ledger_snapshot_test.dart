// All messages and observations in this file are synthetic test data, not real messages.
import 'dart:isolate';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/insights.dart' show AnomalyReason, Cadence, MonthlyBudget, MoneyFlow;
import 'package:money_app/app/jobs/saved_insights.dart';
import 'package:money_app/app/paybacks.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/quick_labels.dart' show PaymentLabel;
import 'package:money_app/app/subscriptions.dart';
import 'package:money_app/app/unusual_charges.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/capture/off_ui.dart' show WorkerFailed, offUiFailed;
import 'package:money_app/preview/sample_snapshot.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show cashAccountId;
import 'package:money_storage/money_storage.dart';

final now = DateTime(2026, 12, 15, 12);

Observation reading({
  required int amount,
  required DateTime at,
  Direction direction = Direction.debit,
  String parser = 'rule:r1',
  ObservationKind kind = ObservationKind.transaction,
  String? payee,
  String? reference,
}) => Observation(
  status: ObservationStatus.parsed,
  parser: parser,
  kind: kind,
  amountMinor: amount,
  direction: direction,
  accountLast4: '1234',
  reference: reference,
  counterparty: payee,
  occurredAt: at,
  institutionId: 'hdfc',
  source: MessageSource.sms,
);

SourceMessage message(String id, Observation o) => SourceMessage(
  id: id,
  source: MessageSource.sms,
  sender: 'XX-TESTBK',
  senderKey: 'TESTBK',
  institutionId: o.institutionId,
  sentAt: o.occurredAt!,
  receivedAt: o.occurredAt!,
  body: 'synthetic',
);

/// A month and a half of synthetic payments around [now].
Future<LedgerStore> seeded() async {
  final store = LedgerStore.open(NativeDatabase.memory());
  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
  // Before a 1 Oct track-from date: never counted.
  await rec('sms:0', reading(amount: 99900, at: DateTime(2026, 9, 30, 10), payee: 'Old shop'));
  // Last month, before the same day (15th): in the like-for-like window.
  await rec('sms:1', reading(amount: 30000, at: DateTime(2026, 11, 10, 10), payee: 'Uber'));
  await rec(
    'sms:2',
    reading(amount: 10000000, at: DateTime(2026, 12, 1, 9), direction: Direction.credit, payee: 'ACME PAYROLL'),
  );
  await rec('sms:3', reading(amount: 50000, at: DateTime(2026, 12, 3, 13), payee: 'SWIGGY', reference: 'R1'));
  // A second message about the Swiggy payment, read by the model: one payment.
  await rec(
    'sms:4',
    reading(amount: 50000, at: DateTime(2026, 12, 3, 13, 1), parser: 'ai:g', payee: 'SWIGGY', reference: 'R1'),
  );
  await rec('sms:5', reading(amount: 12050, at: DateTime(2026, 12, 3, 20), parser: 'ai:g', payee: 'Uber India'));
  // Did not go through: never spend.
  await rec('sms:6', reading(amount: 77700, at: DateTime(2026, 12, 5, 9), kind: ObservationKind.failed));
  await rec('sms:7', reading(amount: 23400, at: DateTime(2026, 12, 15, 8), parser: genericParserId, payee: 'zepto'));
  // Upcoming: one noticed this week, one too long ago to still be ahead.
  await rec(
    'sms:8',
    reading(amount: 64900, at: DateTime(2026, 12, 12, 9), kind: ObservationKind.upcoming, payee: 'NETFLIX'),
  );
  await rec(
    'sms:9',
    reading(amount: 14900, at: DateTime(2026, 12, 1, 9), kind: ObservationKind.upcoming, payee: 'Music'),
  );
  // Same reference as a recorded payment, another amount: review.
  await rec('sms:10', reading(amount: 100, at: DateTime(2026, 12, 10, 9), payee: 'Cafe', reference: 'R9'));
  await rec('sms:11', reading(amount: 200, at: DateTime(2026, 12, 10, 10), payee: 'Cafe', reference: 'R9'));
  return store;
}

/// [v] sent to another isolate and back. Top-level: a closure in a test
/// would also carry the test's open ledger.
Future<T> _roundTrip<T>(T v) => Isolate.run(() => v);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  setUp(() async => store = await seeded());
  tearDown(() => store.close());

  test('the snapshot crosses isolates whole (PERF-1: it is built on a worker on the phone)', () async {
    final s = await snapshotFromLedger(store, trackFrom: DateTime(2026, 10), now: now);
    // Sent there and back (Isolate.run copies it in and moves it out), as
    // the worker's load returns it: anything not sendable throws here.
    final back = await _roundTrip(s);
    expect(back.txns.length, s.txns.length);
    expect(back.spentMinor, s.spentMinor);
    expect([for (final t in back.txns) (t.id, t.amountMinor, t.category)], [
      for (final t in s.txns) (t.id, t.amountMinor, t.category),
    ]);
    expect(back.payeeChoices.length, s.payeeChoices.length);
    // The preview's sample uses every part of a snapshot (groups, people,
    // bills, review, labels).
    final sample = sampleSnapshot();
    final sampleBack = await _roundTrip(sample);
    expect(sampleBack.txns.length, sample.txns.length);
    expect(sampleBack.groups.length, sample.groups.length);
    expect(sampleBack.people.length, sample.people.length);
  });

  test('a snapshot with every optional input filled crosses isolates, its figures warmed (PERF-1 I1, M2)', () async {
    final base = await snapshotFromLedger(store, trackFrom: DateTime(2026, 10), now: now);
    final spend = base.txns.firstWhere((t) => !t.credit);
    final other = base.txns.lastWhere((t) => !t.credit);
    final credit = base.txns.firstWhere((t) => t.credit);
    final asha = await store.personNamed('Asha');
    final ravi = await store.personNamed('Ravi');
    await store.createGroup('Goa trip', members: [asha.id, ravi.id]);
    final s = warmSnapshot(
      await snapshotFromLedger(
        store,
        trackFrom: DateTime(2026, 10),
        now: now,
        modelInstalled: true,
        lastEntryAccount: cashAccountId,
        budgets: const [MonthlyBudget(limitMinor: 100000), MonthlyBudget(category: 'food', limitMinor: 50000)],
        recurrences: [
          SavedRecurrence(
            payeeKey: 'acme music',
            payee: 'Acme Music',
            category: 'subscriptions',
            flow: MoneyFlow.spend,
            cadence: Cadence.monthly,
            currentMinor: 19900,
            lastMinor: 19900,
            lastAt: DateTime(2026, 11, 20),
            nextAt: DateTime(2026, 12, 20),
            priceChanged: false,
            spreadPercent: 0,
            mandate: true,
            lapsed: false,
            confidence: 90,
            count: 3,
            subscription: true,
          ),
        ],
        remindedAt: {asha.id: DateTime(2026, 12, 1)},
        paybacks: [
          PaybackRecord(
            creditId: credit.id!,
            state: PaybackState.values.first,
            personId: asha.id,
            person: 'Asha',
            amountMinor: 1000,
            creditAt: credit.at,
            at: now,
          ),
        ],
        unusual: {
          other.id!: UnusualRecord(
            txnId: other.id!,
            state: UnusualState.sent,
            at: now,
            paidAt: other.at,
            amountMinor: other.amountMinor,
            reasons: const [AnomalyReason.newPayee],
            title: 'Acme',
            payeeKey: 'acme',
            newPayeeMinMinor: 100,
          ),
        },
        labels: {
          spend.id!: PaymentLabel(
            txnId: spend.id!,
            name: 'Chai stall',
            category: Category.food,
            at: now,
            paidAt: spend.at,
            amountMinor: spend.amountMinor,
          ),
        },
        quickLabels: [QuickLabel('Rapido', Category.transport), QuickLabel('Chai stall', Category.food)],
        ownUpiId: 'me@okexample',
      ),
    );
    expect(s.groups, isNotEmpty);
    expect(s.recurrences, hasLength(1));
    expect(s.budgets, hasLength(2));
    final back = await _roundTrip(s);
    expect([for (final t in back.txns) (t.id, t.title, t.category, t.unusual != null)], [
      for (final t in s.txns) (t.id, t.title, t.category, t.unusual != null),
    ]);
    expect(back.groups.single.name, 'Goa trip');
    expect(back.subscriptions.live.length, s.subscriptions.live.length);
    expect(back.monthByCategory.all.totalMinor, s.monthByCategory.all.totalMinor);
  });

  group('a worker that fails (PERF-1 I1)', () {
    tearDown(() => offUiFailed = false);

    test('falls back to loading here, once, and keeps workers off for the session', () async {
      final api = _Api(supported: true)..kv[Prefs.trackFrom.key] = Prefs.trackFrom.encode(DateTime(2026, 12, 4))!;
      var tried = 0;
      final source = LedgerMoneySource(
        api,
        now: () => now,
        ledger: store,
        offUi: true,
        workerLoad: (_, _) async {
          tried++;
          // Isolate.run itself failed (an unsendable result, say).
          throw const WorkerFailed(ArgumentError);
        },
      );
      final s = await source.load();
      expect(s.spentMinor, 23400 + 100, reason: 'the same snapshot, built here');
      expect(offUiFailed, isTrue);
      await source.load();
      expect(tried, 1, reason: 'not tried again this session');
    });

    test("the load's own errors come back as they are: no fallback, workers stay on", () async {
      for (final own in <Object>[const FormatException('bad reading'), PlatformException(code: 'FAILED')]) {
        var here = false;
        final source = LedgerMoneySource(
          _Api(supported: true),
          now: () {
            here = true;
            return now;
          },
          ledger: store,
          offUi: true,
          workerLoad: (_, _) async => throw own,
        );
        await expectLater(source.load(), throwsA(same(own)));
        expect(offUiFailed, isFalse);
        expect(here, isFalse, reason: 'not tried again here');
      }
    });

    test("the snapshot's own answer (no ledger) is not a worker failure", () async {
      final source = LedgerMoneySource(
        _Api(supported: true),
        now: () => now,
        ledger: store,
        offUi: true,
        workerLoad: (_, _) async => throw LedgerMoneySource.cannotOpen,
      );
      await expectLater(source.load(), throwsA(LedgerMoneySource.cannotOpen));
      expect(offUiFailed, isFalse);
    });
  });

  test('a source with its own ledger loads on this isolate, even told to go off it (tests)', () async {
    // The fake platform side lives on this isolate: a worker could not reach it.
    final api = _Api(supported: true)..kv[Prefs.trackFrom.key] = Prefs.trackFrom.encode(DateTime(2026, 12, 4))!;
    final source = LedgerMoneySource(api, now: () => now, ledger: store, offUi: true);
    expect(source.offUi, isTrue);
    final s = await source.load();
    expect(s.spentMinor, 23400 + 100);
    expect(LedgerMoneySource(api).offUi, isFalse, reason: 'off the phone, nothing moves to a worker');
  });

  test('this month: debits are spend, credits income, each payment once, paise exact', () async {
    final s = await snapshotFromLedger(store, trackFrom: DateTime(2026, 10), now: now);
    expect(s.month, DateTime(2026, 12));
    // Swiggy 500.00 (two messages, once) + Uber 120.50 + Zepto 234.00 + Cafe 1.00.
    expect(s.spentMinor, 50000 + 12050 + 23400 + 100);
    expect(s.incomeMinor, 10000000);
    expect(s.spentLastMonthMinor, 30000);
    expect(s.trackedFrom, DateTime(2026, 10));
    expect(s.coverage, isNull);
    expect(s.people, isEmpty);
  });

  test('daily bars: one per day up to today, summing to the month', () async {
    final s = await snapshotFromLedger(store, trackFrom: DateTime(2026, 10), now: now);
    expect(s.dailySpendMinor, hasLength(15));
    expect(s.dailySpendMinor[2], 50000 + 12050);
    expect(s.dailySpendMinor[9], 100);
    expect(s.dailySpendMinor[14], 23400);
    expect(s.dailySpendMinor[0], 0, reason: 'a credit is not spend');
    expect(s.dailySpendMinor.fold(0, (a, b) => a + b), s.spentMinor);
  });

  test('transactions newest first, with category, account, reader and id', () async {
    final s = await snapshotFromLedger(store, trackFrom: DateTime(2026, 10), now: now);
    expect([for (final t in s.txns) t.title], ['Zepto', 'Cafe', 'Uber India', 'Swiggy', 'Acme Payroll', 'Uber']);
    final swiggy = s.txns.firstWhere((t) => t.title == 'Swiggy');
    expect(swiggy.payee, 'SWIGGY', reason: 'the raw counterparty, for the sheet');
    expect(swiggy.category, Category.food);
    expect(swiggy.source, TxnSource.rule);
    expect(swiggy.verified, isTrue);
    expect(swiggy.account, 'HDFC Bank ••1234');
    expect(swiggy.id, startsWith('txn:'));
    expect(swiggy.at, DateTime(2026, 12, 3, 13));
    final zepto = s.txns.first;
    expect(zepto.category, Category.groceries);
    expect(zepto.source, TxnSource.parser);
    expect(zepto.verified, isFalse);
    expect(s.txns.firstWhere((t) => t.title == 'Uber India').source, TxnSource.ai);
    final pay = s.txns.firstWhere((t) => t.credit);
    expect(pay.category, Category.income);
    expect(s.spendByCategory[Category.food], 50000);
  });

  test('tracked range only: a later track-from date drops earlier payments and last month', () async {
    final s = await snapshotFromLedger(store, trackFrom: DateTime(2026, 12, 4), now: now);
    expect(s.spentMinor, 23400 + 100);
    expect(s.incomeMinor, 0);
    expect(s.spentLastMonthMinor, isNull);
    expect([for (final t in s.txns) t.title], ['Zepto', 'Cafe']);
    expect(s.dailySpendMinor[2], 0);

    // Last month only partly tracked: no comparison either.
    final partly = await snapshotFromLedger(store, trackFrom: DateTime(2026, 11, 5), now: now);
    expect(partly.spentLastMonthMinor, isNull);
    expect(partly.txns.last.title, 'Uber', reason: 'still listed');
    // From the 1st of last month: compared.
    final full = await snapshotFromLedger(store, trackFrom: DateTime(2026, 11), now: now);
    expect(full.spentLastMonthMinor, 30000);
  });

  test('upcoming: reminders from the last week, newest first', () async {
    final s = await snapshotFromLedger(store, trackFrom: DateTime(2026, 10), now: now);
    expect([for (final u in s.upcoming) u.title], ['Netflix']);
    expect(s.upcoming.single.amountMinor, 64900);
    expect(s.upcoming.single.noticed, DateTime(2026, 12, 12, 9));
    expect(s.upcoming.single.via, 'HDFC Bank');
    // Never before the track-from date.
    final later = await snapshotFromLedger(store, trackFrom: DateTime(2026, 12, 13), now: now);
    expect(later.upcoming, isEmpty);
  });

  test('payees as the phone showed them: readable names, categories; raw kept (synthetic shapes)', () async {
    final store = LedgerStore.open(NativeDatabase.memory());
    addTearDown(store.close);
    Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
    Observation named(Observation o, String merchant) =>
        Observation.fromJson({...o.toJson(), 'merchantSuggestion': merchant});
    final d = DateTime(2026, 12, 10, 9);
    await rec('sms:1', reading(amount: 100, at: d, payee: 'blinkit.rzp@testbank'));
    await rec('sms:2', reading(amount: 200, at: d.add(const Duration(hours: 1)), payee: 'q123456789@ybl'));
    await rec('sms:3', reading(amount: 300, at: d.add(const Duration(hours: 2)), payee: 'ANTHROPIC* CLAUDE SUB'));
    await rec('sms:4', reading(amount: 400, at: d.add(const Duration(hours: 3)), payee: 'ZOLOSTAYS HOMES PVT LTD'));
    await rec('sms:5', reading(amount: 500, at: d.add(const Duration(hours: 4)), payee: 'VPA *4321@superyes'));
    await rec(
      'sms:6',
      named(reading(amount: 600, at: d.add(const Duration(hours: 5)), payee: 'ICCL GROWW AUTOPAY'), 'Groww'),
    );
    // Mandate reminders named by their UMN: the merchant, else "AutoPay".
    await rec(
      'sms:7',
      named(
        reading(
          amount: 14900,
          at: DateTime(2026, 12, 13, 9),
          kind: ObservationKind.upcoming,
          payee: 'UMN 0123456789ab1234',
        ),
        'YouTube',
      ),
    );
    await rec(
      'sms:8',
      reading(
        amount: 600000,
        at: DateTime(2026, 12, 14, 9),
        kind: ObservationKind.upcoming,
        payee: 'UMN fedcba9876541234',
      ),
    );
    final s = await snapshotFromLedger(store, trackFrom: DateTime(2026, 12), now: now);
    String title(int amount) => s.txns.firstWhere((t) => t.amountMinor == amount).title;
    Category category(int amount) => s.txns.firstWhere((t) => t.amountMinor == amount).category;
    expect(title(100), 'Blinkit');
    expect(category(100), Category.groceries);
    expect(title(200), 'UPI ••6789');
    expect(title(300), 'Anthropic Claude');
    expect(category(300), Category.subscriptions);
    expect(title(400), 'Zolostays Homes');
    expect(category(400), Category.bills);
    expect(title(500), 'UPI ••4321');
    expect(title(600), 'Groww');
    expect(category(600), Category.investments);
    expect(s.txns.firstWhere((t) => t.amountMinor == 100).payee, 'blinkit.rzp@testbank');
    expect([for (final u in s.upcoming) u.title], ['AutoPay', 'YouTube']);
    // Stored readings keep the raw counterparty.
    expect((await store.observation('sms:1'))!.observation.counterparty, 'blinkit.rzp@testbank');
  });

  test("the model's name and category win; the cleanup and keyword table are the fallback", () async {
    final store = LedgerStore.open(NativeDatabase.memory());
    addTearDown(store.close);
    Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
    Observation model(Observation o, {String? merchant, String? category}) =>
        Observation.fromJson({...o.toJson(), 'merchantSuggestion': merchant, 'categorySuggestion': ?category});
    final d = DateTime(2026, 12, 10, 9);
    // A store payment to a store-id UPI id (the shape of the owner's case).
    await rec(
      'sms:1',
      model(
        reading(amount: 234000, at: d, parser: 'ai:g', payee: 'trendwear.40961234@hdfcbank'),
        merchant: 'Trendwear',
        category: 'shopping',
      ),
    );
    // The model's pick beats the table ("swiggy" is food there).
    await rec(
      'sms:2',
      model(
        reading(amount: 200, at: d.add(const Duration(hours: 1)), parser: 'ai:g', payee: 'SWIGGY INSTAMART'),
        category: 'groceries',
      ),
    );
    // The model said "other": the table decides.
    await rec(
      'sms:3',
      model(
        reading(amount: 300, at: d.add(const Duration(hours: 2)), parser: 'ai:g', payee: 'swiggy.stores@axb'),
        merchant: 'Swiggy',
        category: 'other',
      ),
    );
    // No model reading: the cleanup names it, the table picks.
    await rec('sms:4', reading(amount: 400, at: d.add(const Duration(hours: 3)), payee: 'acmestore.40961235@okaxis'));
    // Upcoming items with no name: by what they are.
    await rec(
      'sms:5',
      reading(
        amount: 500,
        at: DateTime(2026, 12, 13, 9),
        kind: ObservationKind.upcoming,
        payee: 'UMRN 9988776655443322',
      ),
    );
    await rec('sms:6', reading(amount: 600, at: DateTime(2026, 12, 13, 10), kind: ObservationKind.upcoming));
    // A mandate id of 32 hex characters (mostly letters): still never a name.
    await rec(
      'sms:7',
      reading(
        amount: 700,
        at: DateTime(2026, 12, 14, 9),
        kind: ObservationKind.upcoming,
        payee: 'UMN 0123456789abcdef0123456789abcdef',
      ),
    );
    // No counterparty, but the message says it is a mandate.
    await rec('sms:8', reading(amount: 800, at: DateTime(2026, 12, 14, 10), kind: ObservationKind.upcoming));
    final asked = <String>[];
    final s = await snapshotFromLedger(
      store,
      trackFrom: DateTime(2026, 12),
      now: now,
      textsOf: (ids) async {
        asked.addAll(ids);
        return {'sms:8': 'E-Mandate! Rs.8.00 will be deducted on 16/12/26'};
      },
    );
    // Only the unnamed ones are looked up.
    expect(asked, unorderedEquals(['sms:5', 'sms:6', 'sms:7', 'sms:8']));
    Txn txn(int amount) => s.txns.firstWhere((t) => t.amountMinor == amount);
    expect(txn(234000).title, 'Trendwear');
    expect(txn(234000).category, Category.shopping);
    expect(txn(234000).merchant, 'Trendwear');
    expect(txn(200).category, Category.groceries);
    expect(txn(300).title, 'Swiggy');
    expect(txn(300).category, Category.food);
    expect(txn(400).title, 'Acmestore');
    expect(txn(400).category, Category.other);
    expect([for (final u in s.upcoming) u.title], ['AutoPay', 'AutoPay', 'Payment due', 'AutoPay']);
  });

  test('upcoming items with no name: AutoPay for a mandate, Card bill from a card issuer, else Payment due', () {
    expect(upcomingFallbackTitle('UMN 0123456789ab1234'), 'AutoPay');
    expect(upcomingFallbackTitle('E-Mandate 77'), 'AutoPay');
    expect(upcomingFallbackTitle(null, institutionId: 'sbicard'), 'Card bill');
    expect(upcomingFallbackTitle(null, institutionId: 'hdfc'), 'Payment due');
    expect(upcomingFallbackTitle(null), 'Payment due');
    // Mandate wording in the message text, with no counterparty.
    expect(upcomingFallbackTitle(null, text: 'E-Mandate! Rs.99.00 will be deducted on 05/12/26'), 'AutoPay');
    expect(upcomingFallbackTitle(null, text: 'Rs.99.00 is due on 05/12/26'), 'Payment due');
    // A card bill reminder that mentions AutoPay is still a card bill.
    expect(
      upcomingFallbackTitle(null, institutionId: 'sbicard', text: 'Bill due 05/12/26. Set up AutoPay to pay on time.'),
      'Card bill',
    );
  });

  test('review items: the ledger\'s, tracked only', () async {
    final s = await snapshotFromLedger(store, trackFrom: DateTime(2026, 10), now: now);
    expect(s.review, hasLength(1));
    final r = s.review.single;
    expect(r.id, 'sms:11');
    expect(r.kind, ReviewKind.check);
    expect(r.amountMinor, 200);
    expect(r.title, 'Same reference, different amount');
    expect(r.detail, startsWith('Cafe · 10 Dec 2026.'));
    expect((await snapshotFromLedger(store, trackFrom: DateTime(2026, 12, 11), now: now)).review, isEmpty);
  });

  test('an empty ledger is an empty snapshot', () async {
    final empty = LedgerStore.open(NativeDatabase.memory());
    addTearDown(empty.close);
    final s = await snapshotFromLedger(empty, trackFrom: DateTime(2026, 12), now: now);
    expect(s.isEmpty, isTrue);
    expect(s.spentMinor, 0);
    expect(s.dailySpendMinor, List.filled(15, 0));
  });

  group('like-for-like last month', () {
    late LedgerStore s;
    setUp(() async {
      s = LedgerStore.open(NativeDatabase.memory());
      Future<void> rec(String id, int amount, DateTime at) {
        final o = reading(amount: amount, at: at, payee: 'Shop $id');
        return s.record(message(id, o), o);
      }

      await rec('sms:1', 100, DateTime(2026, 11, 2, 9));
      await rec('sms:2', 200, DateTime(2026, 11, 3, 11));
      await rec('sms:3', 400, DateTime(2026, 11, 3, 13));
      await rec('sms:4', 800, DateTime(2026, 11, 30, 23, 59));
      await rec('sms:5', 1600, DateTime(2026, 12, 1, 0, 0));
    });
    tearDown(() => s.close());

    test('on the 3rd: last month up to the 3rd at the same time', () async {
      final snap = await snapshotFromLedger(s, trackFrom: DateTime(2026, 11), now: DateTime(2026, 12, 3, 12));
      expect(snap.spentLastMonthMinor, 100 + 200);
      expect(snap.spentMinor, 1600);
    });

    test('on the 31st against a 30-day month: all of it', () async {
      final snap = await snapshotFromLedger(s, trackFrom: DateTime(2026, 11), now: DateTime(2026, 12, 31, 12));
      expect(snap.spentLastMonthMinor, 100 + 200 + 400 + 800);
      // Local month boundary: 23:59 on the 30th is last month, 00:00 on the 1st this one.
      expect(snap.spentMinor, 1600);
      expect(snap.dailySpendMinor.first, 1600);
      expect(snap.dailySpendMinor, hasLength(31));
    });

    test('still null unless last month was tracked from its 1st', () async {
      final snap = await snapshotFromLedger(s, trackFrom: DateTime(2026, 11, 2), now: DateTime(2026, 12, 3, 12));
      expect(snap.spentLastMonthMinor, isNull);
    });

    // The window's clamping is tested in packages/insights (period_test.dart).
  });

  group('LedgerMoneySource', () {
    test('reads the saved track-from date and the given ledger', () async {
      final api = _Api(supported: true)..kv[Prefs.trackFrom.key] = Prefs.trackFrom.encode(DateTime(2026, 12, 4))!;
      final source = LedgerMoneySource(api, now: () => now, ledger: store);
      final s = await source.load();
      expect(s.spentMinor, 23400 + 100);
      expect(s.trackedFrom, DateTime(2026, 12, 4));
      var told = 0;
      source.addListener(() => told++);
      source.changed();
      expect(told, 1);
    });

    group('detail', () {
      Future<String> swiggyId() async =>
          (await store.postedBetween()).firstWhere((p) => p.txn.counterparty == 'SWIGGY').txn.id;
      QueuedMessage queued(int id, int minute) => QueuedMessage(
        id: id,
        sentAt: DateTime(2026, 12, 3, 13, minute),
        sender: 'XX-TESTBK',
        body: 'Synthetic message $id',
      );

      test("a transaction's linked messages, oldest first, with their stored text", () async {
        final api = _Api(supported: true)..stored.addAll([queued(3, 0), queued(4, 1)]);
        final source = LedgerMoneySource(api, now: () => now, ledger: store);
        final d = await source.detail(await swiggyId());
        expect(api.asked, [
          [3, 4],
        ]);
        expect([for (final m in d.messages) m.body], ['Synthetic message 3', 'Synthetic message 4']);
        expect([for (final m in d.messages) m.reader], [TxnSource.rule, TxnSource.ai]);
        expect([for (final m in d.messages) m.kind], [MessageKind.sms, MessageKind.sms]);
        expect(d.messages.first.sender, 'XX-TESTBK');
        expect(d.messages.first.institution, 'HDFC Bank', reason: "the tile's heading");
        expect(d.messages.last.at, DateTime(2026, 12, 3, 13, 1));
      });

      test('a message no longer stored keeps its time and institution, without text', () async {
        final api = _Api(supported: true)..stored.add(queued(3, 0));
        final source = LedgerMoneySource(api, now: () => now, ledger: store);
        final d = await source.detail(await swiggyId());
        expect(d.messages, hasLength(2));
        expect(d.messages.last.body, isNull);
        expect(d.messages.last.sender, institutionName('hdfc'));
        expect(d.messages.last.institution, 'HDFC Bank');
        expect(d.messages.last.at, DateTime(2026, 12, 3, 13, 1));
      });

      test('unreadable stored messages are still listed; only the error type is logged', () async {
        final api = _Api(supported: true, messagesFail: true)..stored.add(queued(3, 0));
        final source = LedgerMoneySource(api, now: () => now, ledger: store);
        final logs = <String>[];
        final saved = debugPrint;
        debugPrint = (m, {wrapWidth}) => logs.add(m ?? '');
        try {
          final d = await source.detail(await swiggyId());
          expect([for (final m in d.messages) m.body], [null, null]);
        } finally {
          debugPrint = saved;
        }
        expect(logs, isNotEmpty);
        expect(logs.join(), isNot(contains('Synthetic')));
        expect(logs.join(), isNot(contains('XX-TESTBK')));
      });

      test('an unknown transaction has no messages and asks for none', () async {
        final api = _Api(supported: true);
        final d = await LedgerMoneySource(api, now: () => now, ledger: store).detail('nope');
        expect(d.messages, isEmpty);
        expect(api.asked, isEmpty);
      });
    });

    test('the core build has no ledger', () async {
      final source = LedgerMoneySource(_Api(supported: false), now: () => now);
      await expectLater(source.load(), throwsA(isA<MoneyUnavailable>().having((e) => e.canRetry, 'canRetry', false)));
    });
  });
}

class _Api extends CaptureApi {
  _Api({required this.supported, this.messagesFail = false});
  final bool supported;
  final bool messagesFail;
  final kv = <String, String>{};
  final stored = <QueuedMessage>[];
  final asked = <List<int>>[];

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async {
    if (ids.isEmpty) return const [];
    asked.add(ids);
    if (messagesFail) throw PlatformException(code: 'ERROR', message: 'Synthetic message 3 from XX-TESTBK');
    return [
      for (final m in stored)
        if (ids.contains(m.id)) m,
    ];
  }

  @override
  Future<CaptureStatus> capabilities() async => CaptureStatus(supported: supported);

  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in kv.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  @override
  Future<void> aiPut(String key, String json) async => kv[key] = json;
}
