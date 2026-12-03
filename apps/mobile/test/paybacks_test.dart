// Auto-settle (T13) on the ledger, through the insights job and the Nudge
// actions path. Every name, UPI id and amount here is synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/paybacks.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/capture/app_jobs.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, reading;

class _Api extends CaptureApi {
  final kv = MemoryKeyValueStore({Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 11))!});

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
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late _Api api;
  late MemoryJobScheduler jobs;
  late MemoryNudgeNotifier notifier;
  late NudgeCenter nudges;
  late DateTime now;
  var n = 0;

  setUp(() {
    store = LedgerStore.open(NativeDatabase.memory());
    api = _Api();
    jobs = MemoryJobScheduler();
    notifier = MemoryNudgeNotifier();
    now = DateTime(2026, 12, 4, 12);
    n = 0;
    nudges = NudgeCenter(prefs: prefsOf(api), store: api.kv, notifier: notifier, jobs: jobs, now: () => now);
  });
  tearDown(() => store.close());

  LedgerMoneySource source() => LedgerMoneySource(api, now: () => now, ledger: store, jobs: jobs, nudges: nudges);

  /// A payment of [amount] paise at [at]; returns its transaction id.
  Future<String> post(int amount, DateTime at, String payee, {bool credit = false}) async {
    final o = reading(
      amount: amount,
      at: at,
      payee: payee,
      direction: credit ? Direction.credit : Direction.debit,
      reference: 'R${++n}',
    );
    final id = 'sms:$n';
    await store.record(message(id, o), o);
    return (await store.observation(id))!.txnId!;
  }

  /// Dinner (₹3,000) split with Ravi (₹1,000) and Asha (₹1,000) on 1 Dec;
  /// Ravi known by his phone, so his UPI id is his number's.
  Future<String> dinner() async {
    await store.personWithPhone('98765 01234', name: 'Ravi');
    final txn = await post(300000, DateTime(2026, 12, 1, 20), 'Dinner Place');
    await store.saveSplit(
      txn,
      method: SplitMethod.amounts,
      yourMinor: 100000,
      shares: const [ShareInput('Ravi', 100000), ShareInput('Asha', 100000)],
    );
    return txn;
  }

  Future<void> insights() =>
      runAppJob(api, JobKind.insights, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);

  Future<StoredShare> raviShare(String txn) async =>
      (await store.split(txn))!.shares.firstWhere((s) => s.person.name == 'Ravi');

  test('an exact payback settles the share; balances move, spend and income do not', () async {
    final txn = await dinner();
    final before = await source().load();
    expect(before.people.firstWhere((p) => p.name == 'Ravi').amountMinor, 100000);
    final credit = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);

    await insights();
    expect((await raviShare(txn)).settled, isTrue);
    expect((await store.split(txn))!.shares.firstWhere((s) => s.person.name == 'Asha').settled, isFalse);

    final s = await source().load();
    final ravi = s.people.firstWhere((p) => p.name == 'Ravi');
    expect(ravi.amountMinor, 0);
    expect(s.people.firstWhere((p) => p.name == 'Asha').amountMinor, 100000);
    expect(ravi.payments.single.settledBy?.creditId, credit);
    // Spend and income are what they were: settling changes balances only.
    expect((s.spentMinor, s.incomeMinor), (before.spentMinor, before.incomeMinor + 100000));
    final paid = s.txns.firstWhere((t) => t.id == credit);
    expect((paid.credit, paid.payback?.about, paid.payback?.person), (true, 'Dinner Place', 'Ravi'));

    final shown = notifier.shown.single;
    expect(shown.title, 'Ravi paid you back ₹1,000');
    expect(shown.body, 'Settled Dinner Place. Not right? Undo.');
    expect(shown.lockScreen, 'A split was settled');
    expect(shown.actions.single.id, 'undo');
  });

  test('re-runs neither settle again nor post again (idempotent)', () async {
    final txn = await dinner();
    await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    await insights();
    final settledAt = (await raviShare(txn)).settledAt;
    now = now.add(const Duration(minutes: 5));
    await insights();
    // Not settled again (its settle time is unchanged), not posted again.
    expect((await raviShare(txn)).settledAt, settledAt);
    expect(notifier.shown, hasLength(1));
  });

  test('a run cut after settling finishes the settle and posts once', () async {
    final txn = await dinner();
    final credit = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    final people = await store.people();
    final ravi = people.firstWhere((p) => p.name == 'Ravi');
    // As a cut run leaves it: the record says settling, the share is open.
    await api.kv.write(
      '${PaybackLog.prefix}$credit',
      paybackStoreOf([
        PaybackRecord(
          creditId: credit,
          state: PaybackState.settling,
          personId: ravi.id,
          person: 'Ravi',
          amountMinor: 100000,
          creditAt: DateTime(2026, 12, 3, 9),
          txnIds: [txn],
          about: 'Dinner Place',
          auto: true,
          at: now,
        ),
      ]).entries.values.single,
    );
    await insights();
    expect((await raviShare(txn)).settled, isTrue);
    expect((await PaybackLog(CaptureKeyValueStore(api)).read(credit))!.state, PaybackState.settled);
    expect(notifier.shown, hasLength(1));
  });

  test('Undo from the notification: the receiver path reopens exactly that share, never again', () async {
    final txn = await dinner();
    final credit = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    await insights();
    final shown = notifier.shown.single;
    // What Kotlin's NudgeActionReceiver stores, then the job it starts.
    final inbox = NudgeActionInbox(CaptureKeyValueStore(api));
    await inbox.add(NudgeKind.settled, shown.tag!, 'undo', now);
    await runAppJob(api, JobKind.nudgeAction, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);

    expect((await raviShare(txn)).settled, isFalse);
    expect((await inbox.pending()).taps, isEmpty);
    expect(notifier.cancelled, contains(shown.id));
    expect((await PaybackLog(CaptureKeyValueStore(api)).read(credit))!.state, PaybackState.undone);
    var s = await source().load();
    expect(s.people.firstWhere((p) => p.name == 'Ravi').amountMinor, 100000);
    expect(s.txns.firstWhere((t) => t.id == credit).payback, isNull);

    // Never settled by that payment again; a second tap does nothing.
    await insights();
    await inbox.add(NudgeKind.settled, shown.tag!, 'undo', now, n: 1);
    await runAppJob(api, JobKind.nudgeAction, ledger: store, clock: () => now, scheduler: jobs, nudges: nudges);
    expect((await raviShare(txn)).settled, isFalse);
    s = await source().load();
    expect(s.people.firstWhere((p) => p.name == 'Ravi').amountMinor, 100000);
    expect(notifier.shown, hasLength(1));
  });

  test('Undo from the app reopens it and takes the notification back', () async {
    final txn = await dinner();
    final credit = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    await insights();
    final src = LedgerMoneySource(
      api,
      now: () => now,
      ledger: store,
      jobs: jobs,
      nudges: nudges,
      taps: NudgeActionInbox(CaptureKeyValueStore(api)),
    );
    await src.paybacks.undo(credit);
    expect((await raviShare(txn)).settled, isFalse);
    expect(notifier.cancelled, contains(notifier.shown.single.id));
  });

  test('a part payment is a suggestion; the owner settles a part or puts it aside', () async {
    final txn = await dinner();
    final part = await post(50000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    await insights();
    expect((await raviShare(txn)).settled, isFalse);
    expect(notifier.shown, isEmpty);
    var ravi = (await source().load()).people.firstWhere((p) => p.name == 'Ravi');
    expect([for (final x in ravi.suggestions) (x.creditId, x.amountMinor)], [(part, 50000)]);

    final paybacks = source().paybacks;
    await paybacks.settleWith(part, txnIds: [txn], about: 'Dinner Place');
    expect((await raviShare(txn)).settled, isTrue);
    ravi = (await source().load()).people.firstWhere((p) => p.name == 'Ravi');
    expect(ravi.suggestions, isEmpty);
    expect(ravi.payments.single.settledBy?.creditId, part);
    await paybacks.undo(part);
    expect((await raviShare(txn)).settled, isFalse);

    final other = await post(20000, DateTime(2026, 12, 3, 18), 'UPI-9876501234@ybl-RAVI', credit: true);
    await insights();
    await paybacks.dismiss(other);
    ravi = (await source().load()).people.firstWhere((p) => p.name == 'Ravi');
    expect(ravi.suggestions, isEmpty);
  });

  test('with auto-settle off an exact payback is only suggested', () async {
    await prefsOf(api).write(Prefs.autoSettle, false);
    final txn = await dinner();
    final credit = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    await insights();
    expect((await raviShare(txn)).settled, isFalse);
    expect(notifier.shown, isEmpty);
    final ravi = (await source().load()).people.firstWhere((p) => p.name == 'Ravi');
    expect(ravi.suggestions.single.creditId, credit);
  });

  test('money from an unknown UPI id, or before the split, settles nothing', () async {
    final txn = await dinner();
    await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9123456789@ybl-SOMEONE', credit: true);
    await post(100000, DateTime(2026, 11, 30, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    await insights();
    expect((await raviShare(txn)).settled, isFalse);
    expect(notifier.shown, isEmpty);
  });

  test('records survive a round trip; unreadable ones are skipped', () async {
    final r = PaybackRecord(
      creditId: 'txn:9',
      state: PaybackState.suggested,
      personId: 3,
      person: 'Ravi',
      amountMinor: 50000,
      creditAt: DateTime(2026, 12, 3, 9),
      at: now,
    );
    final kv = paybackStoreOf([r])..entries['${PaybackLog.prefix}txn:8'] = '{"state":"nope"}';
    final all = await PaybackLog(kv).all();
    expect(all.keys, ['txn:9']);
    expect(all['txn:9']!.toJson(), r.toJson());
  });

  test('the settled nudge names the oldest of same-amount splits and the whole balance', () {
    final base = PaybackRecord(
      creditId: 'txn:5',
      state: PaybackState.settling,
      personId: 7,
      person: 'Ravi Kumar',
      amountMinor: 100050,
      creditAt: DateTime(2026, 12, 3),
      txnIds: const ['txn:1'],
      about: 'Dinner Place',
      sameAmount: 2,
      at: now,
    );
    final n1 = settledNudge(base, now: now, paidOn: DateTime(2026, 11, 28));
    expect(n1.title, 'Ravi paid you back ₹1,000.50');
    expect(n1.body, 'Settled Dinner Place (28 Nov), the oldest of 2 splits of ₹1,000.50. Not right? Undo.');
    expect(n1.route.toString(), contains('7'));
    expect(n1.dedupeKey, 'settled:txn:5');
    final n2 = settledNudge(
      PaybackRecord(
        creditId: 'txn:6',
        state: PaybackState.settling,
        personId: 7,
        person: 'Ravi',
        amountMinor: 130000,
        creditAt: DateTime(2026, 12, 3),
        txnIds: const ['txn:1', 'txn:2'],
        about: 'Dinner Place and Cab',
        whole: true,
        at: now,
      ),
      now: now,
    );
    expect(n2.body, 'Settled everything they owed: Dinner Place and Cab. Not right? Undo.');
  });
}
