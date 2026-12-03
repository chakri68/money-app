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
}
