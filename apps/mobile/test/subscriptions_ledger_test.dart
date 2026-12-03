// All messages, readings and payees in this file are synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/insights.dart' show Cadence, MoneyFlow, paymentOf;
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/jobs/saved_insights.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/subscriptions.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart' show CaptureKeyValueStore;
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;

class _Api extends CaptureApi {
  final kv = <String, String>{Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 12))!};

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => const [];

  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true);

  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in kv.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  @override
  Future<void> aiPut(String key, String json) async => kv[key] = json;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late LedgerMoneySource source;
  late MemoryJobScheduler jobs;
  late _Api api;
  late int told;

  Future<void> rec(String id, Observation o) => store.record(message(id, o), o);

  setUp(() async {
    store = LedgerStore.open(NativeDatabase.memory());
    await rec('sms:1', reading(amount: 64900, at: DateTime(2026, 12, 5, 6), payee: 'Streamco'));
    await rec('sms:2', reading(amount: 50000, at: DateTime(2026, 12, 12, 9), payee: 'Corner Shop'));
    jobs = MemoryJobScheduler();
    api = _Api();
    source = LedgerMoneySource(api, now: () => now, ledger: store, jobs: jobs);
    told = 0;
    source.addListener(() => told++);
  });
  tearDown(() => store.close());

  test('category changes made in the app chain insights (T4 review M5)', () async {
    var watched = 0;
    source.onChained = () => watched++;
    final s = await source.load();
    final t = s.txns.firstWhere((x) => x.title == 'Streamco');
    final undo = await source.chooseCategory(t.payeeRef!, Category.subscriptions, on: t);
    expect(jobs.chained, [JobKind.insights]);
    await undo();
    expect(jobs.chained, [JobKind.insights, JobKind.insights], reason: 'Undo moves spend back');
    await source.choosePaymentCategory(t.id!, Category.bills);
    expect(jobs.chained, List.filled(3, JobKind.insights));
    expect(watched, 3, reason: 'each chain tells the session, which watches the run end');
    // Not a subscription changes no figure: the screens reload, nothing chains.
    final before = told;
    await source.setNotSubscription(t.payeeRef!, not: true);
    expect(jobs.chained, hasLength(3));
    expect(told, before + 1);
  });

  test('the snapshot carries the saved recurrences; "Not a subscription" is a payee-memory flag', () async {
    final saved = SavedInsights(
      computedAt: now,
      recurrences: [
        SavedRecurrence(
          payeeKey: 'streamco',
          payee: 'Streamco',
          category: 'subscriptions',
          flow: MoneyFlow.spend,
          cadence: Cadence.monthly,
          currentMinor: 64900,
          lastMinor: 64900,
          lastAt: DateTime(2026, 12, 5, 6),
          nextAt: DateTime(2027, 1, 5, 6),
          priceChanged: false,
          spreadPercent: 0,
          mandate: false,
          lapsed: false,
          confidence: 75,
          count: 4,
          subscription: true,
        ),
      ],
    );
    await JobLog(CaptureKeyValueStore(api)).save(
      JobRun(kind: JobKind.insights, period: 'p', startedAt: now, finishedAt: now, state: saved.toJson()),
    );
    var s = await source.load();
    expect(s.recurrences.single.payeeKey, 'streamco');
    expect(s.subscriptions.live.single.title, 'Streamco');

    final streamco = s.txns.firstWhere((x) => x.title == 'Streamco').payeeRef!;
    await source.setNotSubscription(streamco, not: true);
    final stored = await store.payeeProfile(PayeeKey(Direction.debit, 'streamco'));
    expect(stored!.fine.keys, [notSubscriptionFlag], reason: 'in the existing flags field, no new column');
    s = await source.load();
    expect(s.payees.of(streamco).choices.notSubscription, isTrue);
    expect(s.subscriptions.isEmpty, isTrue);

    await source.setNotSubscription(streamco, not: false);
    s = await source.load();
    expect(s.payees.of(streamco).choices.notSubscription, isFalse);
    expect(s.subscriptions.live, hasLength(1));
  });

  test('no saved insights: no recurrences (not saved yet), Upcoming as before', () async {
    final s = await source.load();
    expect(s.recurrences, isEmpty);
    expect(s.recurrencesSaved, isFalse, reason: 'the page says it is still looking');
    expect(s.subscriptions.isEmpty, isTrue);
  });

  test('a mandate counterparty marks the payment (insights\' hint)', () async {
    expect(isMandateCounterparty('UMN 0123abcd'), isTrue);
    expect(isMandateCounterparty('Streamco AutoPay'), isTrue);
    expect(isMandateCounterparty('Streamco'), isFalse);
    expect(isMandateCounterparty(null), isFalse);
    final s = await source.load();
    expect(s.txns.every((t) => !t.mandate), isTrue);
  });

  test('a message saying mandate marks the payment, and insights sees it', () async {
    final o = reading(amount: 19900, at: DateTime(2026, 12, 6, 6), payee: 'Acme Music');
    final m = message('sms:3', o);
    await store.record(
      SourceMessage(
        id: m.id,
        source: m.source,
        sender: m.sender,
        senderKey: m.senderKey,
        sentAt: m.sentAt,
        receivedAt: m.receivedAt,
        body: 'synthetic UPI Mandate: Sent Rs.199.00 To Acme Music',
      ),
      o,
    );
    final s = await source.load();
    final t = s.txns.firstWhere((t) => t.amountMinor == 19900);
    expect((t.mandate, paymentOf(t).mandate), (true, true));
    expect(s.txns.where((t) => t.mandate), hasLength(1));
  });
}
