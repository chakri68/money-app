// Auto-settle (T13) on the ledger, through the insights job and the Nudge
// actions path. Every name, UPI id and amount here is synthetic test data.
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/groups.dart';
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
          parts: [PaybackPart(txn, appliedMinor: 100000)],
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

  test('a part payment is a suggestion; applied, it pays part of the share and the rest stays owed', () async {
    final txn = await dinner();
    final part = await post(50000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    await insights();
    expect((await raviShare(txn)).settled, isFalse);
    expect(notifier.shown, isEmpty);
    var ravi = (await source().load()).people.firstWhere((p) => p.name == 'Ravi');
    expect([for (final x in ravi.suggestions) (x.creditId, x.amountMinor, x.matches.length)], [(part, 50000, 0)]);

    final paybacks = source().paybacks;
    final r = await paybacks.settleWith(part, txnIds: [txn], titles: {txn: 'Dinner Place'});
    expect((r.appliedMinor, r.leftMinor, r.about), (50000, 0, 'Dinner Place'));
    expect(paybackApplied(r), 'Applied ₹500 to Dinner Place.');
    final share = await raviShare(txn);
    expect((share.paidMinor, share.settled), (50000, false));
    ravi = (await source().load()).people.firstWhere((p) => p.name == 'Ravi');
    expect(ravi.amountMinor, 50000, reason: 'the ₹500 he still owes stays owed');
    expect(ravi.suggestions, isEmpty);
    final row = ravi.payments.single;
    expect((row.paidMinor, row.openMinor, row.partPaid, row.settledBy?.creditId), (50000, 50000, true, part));
    expect(await paybacks.undo(part), 50000);
    expect((await raviShare(txn)).paidMinor, 0);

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
      parts: const [PaybackPart('txn:1', appliedMinor: 100050)],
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
        parts: const [PaybackPart('txn:1', appliedMinor: 100000), PaybackPart('txn:2', appliedMinor: 30000)],
        about: 'Dinner Place and Cab',
        whole: true,
        at: now,
      ),
      now: now,
    );
    expect(n2.body, 'Settled everything they owed: Dinner Place and Cab. Not right? Undo.');
  });

  group('part payments and who owns a payment (review fixes)', () {
    Future<int> raviId() async => (await store.people()).firstWhere((p) => p.name == 'Ravi').id;
    Future<int> owes(String name) async => (await source().load()).people.firstWhere((p) => p.name == name).amountMinor;
    PaybackLog log() => PaybackLog(CaptureKeyValueStore(api));

    test('over-payment: applies what is owed; the rest is noted, never a negative balance', () async {
      final txn = await dinner();
      final c = await post(150000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      final r = await source().paybacks.settleWith(c, txnIds: [txn], titles: {txn: 'Dinner Place'});
      expect((r.appliedMinor, r.leftMinor), (100000, 50000));
      expect(paybackApplied(r), 'Applied ₹1,000 to Dinner Place. ₹500 more than owed, kept as money received.');
      expect(await owes('Ravi'), 0);
      expect((await raviShare(txn)).settled, isTrue);
      final s = await source().load();
      expect(s.txns.firstWhere((t) => t.id == c).payback?.leftMinor, 50000);
    });

    test('everything they owe: oldest first, never more than the credit', () async {
      final txn = await dinner();
      final cab = await post(60000, DateTime(2026, 12, 2, 9), 'Cab Co');
      await store.saveSplit(
        cab,
        method: SplitMethod.amounts,
        yourMinor: 30000,
        shares: const [ShareInput('Ravi', 30000)],
      );
      final c = await post(120000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      final r = await source().paybacks.settleWith(c, txnIds: [txn, cab]);
      expect([for (final p in r.parts) (p.txnId, p.appliedMinor)], [(txn, 100000), (cab, 20000)]);
      expect(r.leftMinor, 0);
      expect((await raviShare(txn)).settled, isTrue);
      expect((await raviShare(cab)).paidMinor, 20000);
      expect(await owes('Ravi'), 10000);
    });

    test('settleWith checks the parts: theirs, open, not repeated; a credit no longer suggested', () async {
      final txn = await dinner();
      final mine = await post(40000, DateTime(2026, 12, 2, 9), 'Shop');
      final c = await post(50000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      final paybacks = source().paybacks;
      await expectLater(paybacks.settleWith(c, txnIds: [mine]), throwsArgumentError, reason: 'not split');
      await expectLater(paybacks.settleWith(c, txnIds: [txn, txn]), throwsArgumentError);
      await expectLater(paybacks.settleWith(c, txnIds: []), throwsArgumentError);
      await store.settleShare(txn, await raviId(), settled: true);
      await expectLater(paybacks.settleWith(c, txnIds: [txn]), throwsArgumentError, reason: 'paid already');
      expect((await log().read(c))!.state, PaybackState.suggested, reason: 'nothing written');
      await store.settleShare(txn, await raviId(), settled: false);
      await paybacks.dismiss(c);
      await expectLater(paybacks.settleWith(c, txnIds: [txn]), throwsStateError);
      expect((await raviShare(txn)).paidMinor, 0);
    });

    test('I1: a cut run and a second equal credit never pay one share twice', () async {
      final txn = await dinner();
      final c1 = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await api.kv.write(
        '${PaybackLog.prefix}$c1',
        paybackStoreOf([
          PaybackRecord(
            creditId: c1,
            state: PaybackState.settling,
            personId: await raviId(),
            person: 'Ravi',
            amountMinor: 100000,
            creditAt: DateTime(2026, 12, 3, 9),
            parts: [PaybackPart(txn, appliedMinor: 100000)],
            about: 'Dinner Place',
            auto: true,
            appliedAt: now,
            at: now,
          ),
        ]).entries.values.single,
      );
      final c2 = await post(100000, DateTime(2026, 12, 3, 18), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect((await log().read(c1))!.state, PaybackState.settled);
      expect((await log().read(c2))?.settles ?? false, isFalse, reason: 'Dinner was paid by c1');
      expect(notifier.shown, hasLength(1));
      expect((await raviShare(txn)).paidMinor, 100000);
    });

    test('I2: Undo takes back nothing a later payment owns (reopened by hand, then paid again)', () async {
      final txn = await dinner();
      final c1 = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      await source().settleShare(txn, 'Ravi', settled: false);
      now = now.add(const Duration(hours: 1));
      final c2 = await post(100000, DateTime(2026, 12, 4, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect((await log().read(c2))!.state, PaybackState.settled);
      expect(await source().paybacks.undo(c1), 0);
      expect(paybackUndone(0), 'Nothing to reopen: the split changed since.');
      expect((await raviShare(txn)).settled, isTrue, reason: "c2's payment stands");
      final s = await source().load();
      expect(s.txns.firstWhere((t) => t.id == c2).payback?.about, 'Dinner Place');
      expect(s.people.firstWhere((p) => p.name == 'Ravi').payments.single.settledBy?.creditId, c2);
    });

    test('I2: an edit raising the share, then the rest paid by another: Undo takes back only its own', () async {
      final txn = await dinner();
      final c1 = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      await store.saveSplit(
        txn,
        method: SplitMethod.amounts,
        yourMinor: 80000,
        shares: const [ShareInput('Ravi', 120000), ShareInput('Asha', 100000)],
      );
      expect(((await raviShare(txn)).paidMinor, (await raviShare(txn)).settled), (100000, false));
      now = now.add(const Duration(hours: 1));
      final c2 = await post(20000, DateTime(2026, 12, 4, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect((await log().read(c2))!.state, PaybackState.settled, reason: 'the ₹200 left matched exactly');
      expect(await source().paybacks.undo(c1), 100000);
      expect((await raviShare(txn)).paidMinor, 20000);
      expect(await owes('Ravi'), 100000);
      expect(await source().paybacks.undo(c2), 20000);
      expect(await owes('Ravi'), 120000);
    });

    test('I3: after a merge, Undo finds the share under the person kept, and says what it reopened', () async {
      final txn = await dinner();
      final c1 = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      final cab = await post(60000, DateTime(2026, 12, 2, 9), 'Cab Co');
      await store.saveSplit(
        cab,
        method: SplitMethod.amounts,
        yourMinor: 30000,
        shares: const [ShareInput('Ravi Kumar', 30000)],
      );
      final kept = (await store.people()).firstWhere((p) => p.name == 'Ravi Kumar').id;
      final src = source();
      await src.mergePeople(await raviId(), into: kept);
      expect((await log().read(c1))!.personId, kept);
      var s = await source().load();
      final rk = s.people.firstWhere((p) => p.name == 'Ravi Kumar');
      expect(rk.payments.firstWhere((x) => x.payment.txnId == txn).settledBy?.creditId, c1);
      expect(await src.paybacks.undo(c1), 100000);
      s = await source().load();
      expect(s.people.firstWhere((p) => p.name == 'Ravi Kumar').amountMinor, 130000);
    });

    test('M2 and M1: a suggestion settles by itself once a split it matches is saved', () async {
      final txn = await dinner();
      final cab = await post(50000, DateTime(2026, 12, 2, 9), 'Cab Co');
      final c = await post(50000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect((await log().read(c))!.state, PaybackState.suggested);
      jobs.chained.clear();
      await source().saveSplit(
        cab,
        const TxnSplit(
          totalMinor: 50000,
          method: SplitMethod.amounts,
          yourMinor: 0,
          shares: [SplitShare('Ravi', 50000)],
        ),
      );
      expect(jobs.chained, contains(JobKind.insights), reason: 'saving a split runs insights');
      await insights();
      final r = (await log().read(c))!;
      expect((r.state, r.txnIds.join()), (PaybackState.settled, cab));
      expect((await raviShare(cab)).settled, isTrue);
      expect((await raviShare(txn)).paidMinor, 0);
      expect(notifier.shown.single.title, 'Ravi paid you back ₹500');
    });

    test('M3: with auto-settle off an exact match is offered by name, one tap', () async {
      await prefsOf(api).write(Prefs.autoSettle, false);
      final txn = await dinner();
      final c = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      final x = (await source().load()).people.firstWhere((p) => p.name == 'Ravi').suggestions.single;
      expect((x.matches.join(), x.about), (txn, 'Dinner Place'));
      await source().paybacks.settleWith(c, txnIds: x.matches, titles: {txn: x.about});
      expect((await raviShare(txn)).settled, isTrue);
    });

    test('property: applied and undone in any order, balances are exact, never negative, and round-trip', () async {
      await prefsOf(api).write(Prefs.autoSettle, false);
      final rnd = Random(13);
      final txn = await dinner();
      final parts = [txn];
      for (var i = 0; i < 2; i++) {
        final t = await post(90000, DateTime(2026, 12, 2, 9 + i), 'Shop $i');
        await store.saveSplit(
          t,
          method: SplitMethod.amounts,
          yourMinor: 90000 - 30000 * (i + 1),
          shares: [ShareInput('Ravi', 30000 * (i + 1))],
        );
        parts.add(t);
      }
      final credits = [
        for (var i = 0; i < 6; i++)
          await post(1000 + rnd.nextInt(90000), DateTime(2026, 12, 3, 9, i), 'UPI-9876501234@ybl-RAVI', credit: true),
      ];
      await insights();
      final start = await owes('Ravi');
      expect(start, 100000 + 30000 + 60000);
      final paybacks = source().paybacks;
      final applied = <String>[];
      Future<void> check() async {
        var open = 0;
        for (final t in parts) {
          final x = await raviShare(t);
          expect(x.paidMinor, inInclusiveRange(0, x.amountMinor));
          open += x.amountMinor - x.paidMinor;
        }
        expect(await owes('Ravi'), open);
        final records = (await log().all()).values.where((r) => r.settles);
        expect(start - open, records.fold(0, (a, r) => a + r.appliedMinor), reason: 'paid is what records applied');
      }

      for (final c in credits) {
        final open = [
          for (final t in parts)
            if ((await raviShare(t)).openMinor > 0) t,
        ]..shuffle(rnd);
        if (open.isEmpty) break;
        await paybacks.settleWith(c, txnIds: open.take(1 + rnd.nextInt(open.length)).toList());
        applied.add(c);
        await check();
      }
      applied.shuffle(rnd);
      for (final c in applied) {
        await paybacks.undo(c);
        await check();
      }
      expect(await owes('Ravi'), start);
    });
  });

  group('re-review minors: hand settles and edited splits keep what was paid', () {
    Future<int> raviId() async => (await store.people()).firstWhere((p) => p.name == 'Ravi').id;
    Future<int> owes() async => (await source().load()).people.firstWhere((p) => p.name == 'Ravi').amountMinor;
    PaybackLog log() => PaybackLog(CaptureKeyValueStore(api));
    const ravi = 'UPI-9876501234@ybl-RAVI';

    /// Ravi's part of [txn] (a ₹3,000 payment) made [minor] through the app.
    Future<void> split(String txn, int minor) => source().saveSplit(
      txn,
      TxnSplit(
        totalMinor: 300000,
        method: SplitMethod.amounts,
        yourMinor: 300000 - minor,
        shares: [SplitShare('Ravi', minor)],
      ),
    );

    Future<String> dinnerForRavi() async {
      await store.personWithPhone('98765 01234', name: 'Ravi');
      final txn = await post(300000, DateTime(2026, 12, 1, 20), 'Dinner Place');
      await split(txn, 100000);
      return txn;
    }

    /// A suggestion from Ravi applied to [txn].
    Future<String> paid(String txn, int minor, int hour) async {
      final c = await post(minor, DateTime(2026, 12, 3, hour), ravi, credit: true);
      await prefsOf(api).write(Prefs.autoSettle, false);
      await insights();
      now = now.add(const Duration(minutes: 1));
      await source().paybacks.settleWith(c, txnIds: [txn]);
      return c;
    }

    Future<StoredShare?> share(String txn) async =>
        (await store.split(txn))?.shares.where((s) => s.person.name == 'Ravi').firstOrNull;

    PaybackRecord settling(String credit, String txn, int id) => PaybackRecord(
      creditId: credit,
      state: PaybackState.settling,
      personId: id,
      person: 'Ravi',
      amountMinor: 100000,
      creditAt: DateTime(2026, 12, 3, 9),
      parts: [PaybackPart(txn, appliedMinor: 100000)],
      about: 'Dinner Place',
      auto: true,
      appliedAt: DateTime(2026, 12, 4, 11, 59),
      at: now,
    );

    test('N2: a cut run never claims a share the owner settled by hand meanwhile', () async {
      final txn = await dinnerForRavi();
      final c = await post(100000, DateTime(2026, 12, 3, 9), ravi, credit: true);
      await log().replace(null, settling(c, txn, await raviId()));
      await store.settleShare(txn, await raviId(), settled: true); // by hand, its own time
      await insights();
      final r = (await log().read(c))!;
      expect((r.state, r.appliedMinor), (PaybackState.suggested, 0), reason: 'the hand settle is not its payment');
      expect(notifier.shown, isEmpty);
      expect((await share(txn))!.settled, isTrue);
    });

    test('N2: a run cut after its own settle finishes it (its stamp is on the share)', () async {
      final txn = await dinnerForRavi();
      final c = await post(100000, DateTime(2026, 12, 3, 9), ravi, credit: true);
      final r = settling(c, txn, await raviId());
      await log().replace(null, r);
      await store.payShare(txn, await raviId(), 100000, expectedPaid: 0, at: r.appliedAt);
      await insights();
      expect((await log().read(c))!.appliedMinor, 100000);
      expect(notifier.shown, hasLength(1));
    });

    test('an edit making a share smaller keeps what fits; the rest is noted as more than owed', () async {
      final txn = await dinnerForRavi();
      final c = await paid(txn, 100000, 9);
      await split(txn, 60000);
      expect(((await share(txn))!.paidMinor, (await share(txn))!.settled), (60000, true));
      var r = (await log().read(c))!;
      expect((r.appliedMinor, r.leftMinor), (60000, 40000));
      expect(await owes(), 0, reason: 'never a negative balance');
      final s = await source().load();
      expect(s.txns.firstWhere((t) => t.id == c).payback?.leftMinor, 40000);
      // Edited again, bigger: what was paid stays, the rest is owed.
      await split(txn, 150000);
      expect((await share(txn))!.paidMinor, 60000);
      r = (await log().read(c))!;
      expect((r.appliedMinor, r.leftMinor), (60000, 40000), reason: 'a note is not taken back');
      expect(await owes(), 90000);
      expect(await source().paybacks.undo(c), 60000);
      expect(await owes(), 150000);
    });

    test('two credits and a smaller share: the latest gives up first; each Undo takes back its own', () async {
      final txn = await dinnerForRavi();
      final c1 = await paid(txn, 30000, 9);
      final c2 = await paid(txn, 30000, 10);
      await split(txn, 40000);
      final r1 = (await log().read(c1))!;
      final r2 = (await log().read(c2))!;
      expect([(r1.appliedMinor, r1.leftMinor), (r2.appliedMinor, r2.leftMinor)], [(30000, 0), (10000, 20000)]);
      expect((await share(txn))!.paidMinor, 40000);
      expect(await source().paybacks.undo(c2), 10000);
      expect(await source().paybacks.undo(c1), 30000);
      expect((await share(txn))!.paidMinor, 0);
      expect(await owes(), 40000);
    });

    test('a split deleted and made again gets back what was paid; made smaller, the rest is noted', () async {
      final txn = await dinnerForRavi();
      final c = await paid(txn, 100000, 9);
      await source().deleteSplit(txn);
      expect(await share(txn), isNull);
      await split(txn, 100000);
      expect(((await share(txn))!.paidMinor, (await share(txn))!.settled), (100000, true));
      expect(await owes(), 0);
      await source().deleteSplit(txn);
      await split(txn, 70000);
      expect((await share(txn))!.paidMinor, 70000);
      final r = (await log().read(c))!;
      expect((r.appliedMinor, r.leftMinor), (70000, 30000));
      expect(await source().paybacks.undo(c), 70000);
      expect(await owes(), 70000);
    });

    test('a person left out of an edit and added back gets back what they paid', () async {
      final txn = await dinnerForRavi();
      await paid(txn, 50000, 9);
      await source().saveSplit(
        txn,
        const TxnSplit(
          totalMinor: 300000,
          method: SplitMethod.amounts,
          yourMinor: 200000,
          shares: [SplitShare('Asha', 100000)],
        ),
      );
      expect(await share(txn), isNull);
      await split(txn, 100000);
      expect((await share(txn))!.paidMinor, 50000);
      expect(await owes(), 50000);
    });

    test('a hand settle on top of a part payment, then a smaller share: nothing of the payment is lost', () async {
      final txn = await dinnerForRavi();
      final c = await paid(txn, 50000, 9);
      await store.settleShare(txn, await raviId(), settled: true);
      await split(txn, 80000);
      final r = (await log().read(c))!;
      expect((r.appliedMinor, r.leftMinor), (50000, 0));
      expect((await share(txn))!.paidMinor, 80000);
    });

    test('property: through edits, deletes, payments and Undo, no paisa of a payment is lost', () async {
      final rnd = Random(21);
      final txn = await dinnerForRavi();
      var exists = true;
      var hour = 0;
      final credits = <String>[];
      for (var step = 0; step < 60; step++) {
        final open = exists ? (await share(txn))?.openMinor ?? 0 : 0;
        switch (rnd.nextInt(5)) {
          case 0 when open > 0 && hour < 20:
            credits.add(await paid(txn, 1000 + rnd.nextInt(60000), ++hour));
          case 1:
            await split(txn, 1000 + rnd.nextInt(150000));
            exists = true;
          case 2 when exists && rnd.nextInt(3) == 0:
            await source().deleteSplit(txn);
            exists = false;
          case 3 when credits.isNotEmpty:
            await source().paybacks.undo(credits.removeAt(rnd.nextInt(credits.length)));
          default:
        }
        final records = (await log().all()).values.where((r) => r.settles).toList();
        for (final r in records) {
          expect(r.appliedMinor + r.leftMinor, r.amountMinor, reason: 'step $step: a payment is applied or noted');
        }
        final x = await share(txn);
        if (x != null) {
          expect(x.paidMinor, records.fold(0, (a, r) => a + r.appliedMinor), reason: 'step $step');
          expect(x.paidMinor, inInclusiveRange(0, x.amountMinor));
          expect(await owes(), x.amountMinor - x.paidMinor);
        }
      }
    });
  });

  group('groups (T14 review I1): a group\'s parts are its plan\'s, paid through its lines', () {
    Future<int> id(String name) async => (await store.people()).firstWhere((p) => p.name == name).id;

    test('a trip settled by Mark settled stays settled: a later equal payment pays the loose part', () async {
      final txn = await dinner();
      final ravi = await id('Ravi');
      final asha = await id('Asha');
      final g = await store.createGroup('Goa trip', members: [ravi, asha]);
      await store.moveSplitToGroup(txn, g.id);
      // Ravi paid the villa (₹6,000, three ways): the plan is Asha pays Ravi ₹3,000.
      await store.saveExpense(
        g.id,
        ExpenseInput(
          title: 'Villa',
          at: DateTime(2026, 12, 1, 12),
          totalMinor: 600000,
          paidBy: ravi,
          yourMinor: 200000,
          shares: [
            ShareInput('', 200000, personId: ravi),
            ShareInput('', 200000, personId: asha),
          ],
        ),
      );
      var group = (await source().load()).group(g.id)!;
      expect(
        [for (final l in group.figures.lines) (l.from?.name, l.to?.name, l.amountMinor)],
        [('Asha', 'Ravi', 300000)],
      );
      await source().groups.settle(group, group.figures.lines.single);
      expect((await source().load()).group(g.id)!.figures.settled, isTrue);
      expect((await raviShare(txn)).paidMinor, 0, reason: 'the plan netted it; the part is untouched');
      // A loose cab part, then Ravi pays ₹1,000.
      final cab = await post(200000, DateTime(2026, 12, 2, 9), 'Cab Co');
      await store.saveSplit(
        cab,
        method: SplitMethod.amounts,
        yourMinor: 100000,
        shares: const [ShareInput('Ravi', 100000)],
      );
      await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect((await raviShare(cab)).settled, isTrue);
      expect((await raviShare(txn)).paidMinor, 0);
      final s = await source().load();
      group = s.group(g.id)!;
      expect(group.figures.settled, isTrue, reason: 'the trip stays settled');
      expect(s.people.where((p) => p.name == 'Ravi').map((p) => p.amountMinor), [0]);
      expect(notifier.shown.single.body, 'Settled Cab Co. Not right? Undo.');
    });

    test('a payment equal to a line the plan routes through others settles that line; Undo takes back both', () async {
      final txn = await dinner();
      final ravi = await id('Ravi');
      final asha = await id('Asha');
      final g = await store.createGroup('Goa trip', members: [ravi, asha]);
      await store.moveSplitToGroup(txn, g.id);
      // Asha paid the hotel (₹1,200, three ways): Ravi pays you ₹1,400 (more
      // than his ₹1,000 dinner part), Asha ₹200.
      await store.saveExpense(
        g.id,
        ExpenseInput(
          title: 'Hotel',
          at: DateTime(2026, 12, 1, 12),
          totalMinor: 120000,
          paidBy: asha,
          yourMinor: 40000,
          shares: [
            ShareInput('', 40000, personId: ravi),
            ShareInput('', 40000, personId: asha),
          ],
        ),
      );
      var lines = {for (final l in (await source().load()).group(g.id)!.figures.lines) l.from!.name: l.amountMinor};
      expect(lines, {'Ravi': 140000, 'Asha': 20000});
      final credit = await post(140000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect((await raviShare(txn)).settled, isTrue, reason: 'his dinner part first');
      var s = await source().load();
      lines = {for (final l in s.group(g.id)!.figures.lines) l.from!.name: l.amountMinor};
      expect(lines, {'Asha': 20000}, reason: 'the ₹400 over his part is a settle-up');
      final entry = s.group(g.id)!.entries.firstWhere((e) => e.kind == GroupEntryKind.settlement);
      expect((entry.totalMinor, entry.paidBy?.name, entry.paidTo), (40000, 'Ravi', null));
      expect(notifier.shown.single.body, 'Settled what they owed in Goa trip. Not right? Undo.');
      final r = (await PaybackLog(CaptureKeyValueStore(api)).read(credit))!;
      expect((r.groupId, r.groupMinor, r.entryId, r.entryMinor), (g.id, 140000, 'entry:payback:$credit', 40000));
      // Run again: nothing more.
      await insights();
      expect(
        (await source().load()).group(g.id)!.entries.where((e) => e.kind == GroupEntryKind.settlement),
        hasLength(1),
      );
      expect(await source().paybacks.undo(credit), 140000);
      s = await source().load();
      expect((await raviShare(txn)).paidMinor, 0);
      expect(s.group(g.id)!.entries.where((e) => e.kind == GroupEntryKind.settlement), isEmpty);
      lines = {for (final l in s.group(g.id)!.figures.lines) l.from!.name: l.amountMinor};
      expect(lines, {'Ravi': 140000, 'Asha': 20000});
    });

    test('an inexact payment from someone with a group line is a suggestion; applied to the line', () async {
      final txn = await dinner();
      final ravi = await id('Ravi');
      final g = await store.createGroup('Goa trip', members: [ravi, await id('Asha')]);
      await store.moveSplitToGroup(txn, g.id);
      final credit = await post(30000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      final s = await source().load();
      final b = s.people.firstWhere((p) => p.name == 'Ravi');
      expect(b.suggestions.single.creditId, credit);
      final line = b.groups.single;
      expect((line.amountMinor, line.parts.single.txnId), (100000, txn));
      final done = await source().paybacks.settleInGroup(credit, line: line);
      expect((done.groupMinor, done.entryId, done.leftMinor), (30000, null, 0));
      expect((await raviShare(txn)).paidMinor, 30000);
      expect(paybackApplied(done), 'Applied ₹300 to Goa trip.');
    });

    test('R1: money from before a line\'s entries is a suggestion, not settled; Apply on the line works', () async {
      await store.personWithPhone('98765 01234', name: 'Ravi');
      // Ravi pays ₹1,000 on 2 Dec while he owes nothing: money received.
      final credit = await post(100000, DateTime(2026, 12, 2, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect(await PaybackLog(CaptureKeyValueStore(api)).read(credit), isNull);
      // On 3 Dec a café payment goes into a new trip: Ravi pays you ₹1,000.
      final cafe = await post(300000, DateTime(2026, 12, 3, 9), 'Cafe');
      await store.saveSplit(
        cafe,
        method: SplitMethod.amounts,
        yourMinor: 100000,
        shares: const [ShareInput('Ravi', 100000), ShareInput('Asha', 100000)],
      );
      final g = await store.createGroup('Goa trip', members: [await id('Ravi'), await id('Asha')]);
      await store.moveSplitToGroup(cafe, g.id);
      await insights();
      expect((await raviShare(cafe)).paidMinor, 0, reason: 'old money never settles a newer debt by itself');
      final b = (await source().load()).people.firstWhere((p) => p.name == 'Ravi');
      expect(b.suggestions.single.creditId, credit);
      expect(b.groups.single.latestAt, DateTime(2026, 12, 3, 9));
      final done = await source().paybacks.settleInGroup(credit, line: b.groups.single);
      expect(done.groupMinor, 100000);
      expect((await source().load()).group(g.id)!.figures.lines.map((l) => l.from?.name), isNot(contains('Ravi')));
    });

    test('N1: a line is settled by itself only when their overall balance covers the payment', () async {
      final txn = await dinner();
      final ravi = await id('Ravi');
      final asha = await id('Asha');
      final trip = await store.createGroup('Goa trip', members: [ravi, asha]);
      await store.moveSplitToGroup(txn, trip.id);
      // In the flat, Ravi paid: you owe him ₹1,000, so overall he owes you nothing.
      final flat = await store.createGroup('Flat', members: [ravi, asha]);
      await store.saveExpense(
        flat.id,
        ExpenseInput(
          title: 'Rent',
          at: DateTime(2026, 12, 1, 12),
          totalMinor: 300000,
          paidBy: ravi,
          yourMinor: 100000,
          shares: [
            ShareInput('', 100000, personId: ravi),
            ShareInput('', 100000, personId: asha),
          ],
        ),
      );
      final b0 = (await source().load()).people.firstWhere((p) => p.name == 'Ravi');
      expect(b0.amountMinor, 0);
      final credit = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect((await raviShare(txn)).paidMinor, 0);
      final r = (await PaybackLog(CaptureKeyValueStore(api)).read(credit))!;
      expect(r.state, PaybackState.suggested);
      expect(notifier.shown, isEmpty);
    });

    test('N4: deleting a payment\'s settle-up on the group page is that payment\'s Undo', () async {
      final txn = await dinner();
      final ravi = await id('Ravi');
      final asha = await id('Asha');
      final g = await store.createGroup('Goa trip', members: [ravi, asha]);
      await store.moveSplitToGroup(txn, g.id);
      await store.saveExpense(
        g.id,
        ExpenseInput(
          title: 'Hotel',
          at: DateTime(2026, 12, 1, 12),
          totalMinor: 120000,
          paidBy: asha,
          yourMinor: 40000,
          shares: [
            ShareInput('', 40000, personId: ravi),
            ShareInput('', 40000, personId: asha),
          ],
        ),
      );
      final credit = await post(140000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
      await insights();
      expect((await raviShare(txn)).settled, isTrue);
      expect(await source().groups.deleteEntry('entry:payback:$credit'), isTrue);
      final s = await source().load();
      expect((await raviShare(txn)).paidMinor, 0, reason: 'its parts are taken back too');
      expect(s.group(g.id)!.entries.where((e) => e.kind == GroupEntryKind.settlement), isEmpty);
      expect((await PaybackLog(CaptureKeyValueStore(api)).read(credit))!.state, PaybackState.undone);
      expect(
        {for (final l in s.group(g.id)!.figures.lines) l.from!.name: l.amountMinor},
        {'Ravi': 140000, 'Asha': 20000},
      );
    });
  });

  test('review merge probe: two credits on two people merged; each Undo takes back only its own', () async {
    await store.personWithPhone('98765 04321', name: 'Asha');
    final txn = await dinner();
    final c1 = await post(100000, DateTime(2026, 12, 3, 9), 'UPI-9876501234@ybl-RAVI', credit: true);
    final c2 = await post(40000, DateTime(2026, 12, 3, 10), 'UPI-9876504321@ybl-ASHA', credit: true);
    await insights();
    final src = source();
    await src.paybacks.settleWith(c2, txnIds: [txn]);
    final people = {for (final p in await store.people()) p.name: p.id};
    await src.mergePeople(people['Asha']!, into: people['Ravi']!);
    var share = (await store.split(txn))!.shares.single;
    expect((share.amountMinor, share.paidMinor), (200000, 140000));
    expect(await src.paybacks.undo(c1), 100000);
    share = (await store.split(txn))!.shares.single;
    expect(share.paidMinor, 40000);
    expect(await src.paybacks.undo(c2), 40000);
    share = (await store.split(txn))!.shares.single;
    expect(share.paidMinor, 0);
  });
}
