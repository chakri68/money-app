// All messages, readings, payees and amounts in this file are synthetic test data.
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/insights.dart' show MoneyFlow, Payment;
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/jobs/saved_insights.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/payee.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/capture/ai_read.dart';
import 'package:money_app/capture/app_jobs.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/capture_kv.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'formats_test.dart' show JobApi, stored, upiA;
import 'ledger_snapshot_test.dart' show message, reading;

/// The capture channel's store, in memory (no platform: no ledger of its
/// own, no job system).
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

  var widgetRefreshes = 0;

  @override
  Future<void> widgetRefresh() async => widgetRefreshes++;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  late _Api api;
  late MemoryJobScheduler jobs;
  late NudgeCenter nudges;
  var now = DateTime(2026, 12, 15, 21, 0, 20);

  setUp(() async {
    store = LedgerStore.open(NativeDatabase.memory());
    for (var m = 8; m <= 11; m++) {
      final o = reading(amount: 64900, at: DateTime(2026, m, 5, 10), payee: 'Streamco');
      await store.record(message('sms:$m', o), o);
    }
    api = _Api();
    jobs = MemoryJobScheduler();
    nudges = NudgeCenter(
      prefs: prefsOf(api),
      store: api.kv,
      notifier: MemoryNudgeNotifier(),
      jobs: jobs,
      now: () => now,
    );
    now = DateTime(2026, 12, 15, 21, 0, 20);
  });
  tearDown(() => store.close());

  Future<void> run(JobKind kind, {bool withLedger = true}) =>
      runAppJob(api, kind, ledger: withLedger ? store : null, clock: () => now, scheduler: jobs, nudges: nudges);

  JobLog log() => JobLog(api.kv);

  test('insights: recurrences from the ledger saved for the screens; a rerun with nothing new is a no-op', () async {
    await run(JobKind.insights);
    final saved = (await log().insights())!;
    expect(saved.computedAt, now);
    final r = saved.recurrences.single;
    expect((r.payeeKey, r.currentMinor, r.count, r.nextAt), ('streamco', 64900, 4, DateTime(2026, 12, 5, 10)));

    final first = now;
    now = now.add(const Duration(minutes: 30));
    await run(JobKind.insights);
    expect((await log().insights())!.computedAt, first, reason: 'same ledger, same day');

    final o = reading(amount: 64900, at: DateTime(2026, 12, 15, 10), payee: 'Streamco');
    await store.record(message('sms:12', o), o);
    await run(JobKind.insights);
    final after = (await log().insights())!;
    expect(after.computedAt, now);
    expect((after.recurrences.single.count, after.recurrences.single.nextAt), (5, DateTime(2027, 1, 15, 10)));
  });

  test("insights publishes the home-screen widget's figure (today's spend) and redraws it", () async {
    await run(JobKind.insights);
    expect(jsonDecode(api.kv.entries['widget:today']!), {'v': 1, 'day': '2026-12-15', 'text': '₹0'});
    expect(api.widgetRefreshes, 1);

    final o = reading(amount: 64900, at: DateTime(2026, 12, 15, 10), payee: 'Streamco');
    await store.record(message('sms:12', o), o);
    await run(JobKind.insights);
    expect(jsonDecode(api.kv.entries['widget:today']!), {'v': 1, 'day': '2026-12-15', 'text': '₹649'});
    expect(api.widgetRefreshes, 2);

    // Same ledger, same day: nothing to redraw.
    await run(JobKind.insights);
    expect(api.widgetRefreshes, 2);
  });

  test('insights without a ledger (cannot open it now) keeps what was saved', () async {
    await run(JobKind.insights);
    final saved = (await log().insights())!.computedAt;
    now = now.add(const Duration(days: 1));
    await run(JobKind.insights, withLedger: false);
    expect((await log().insights())!.computedAt, saved);
  });

  test('digest: runs once for its time and schedules the next one, from the settings', () async {
    await run(JobKind.digest);
    final r = (await log().last(JobKind.digest))!;
    expect((r.period, r.finished), ('2026-12-15', true));
    expect(jobs.scheduled[JobKind.digest], DateTime(2026, 12, 16, 21));
    expect(jobs.scheduled.containsKey(JobKind.reminders), isFalse, reason: 'only its own kind');

    // The user moved the digest to 22:00 while tomorrow's run was queued
    // for 21:00 (it ran anyway): nothing is due at 21:00, and the run
    // schedules the next one at the new time.
    await prefsOf(api).write(Prefs.digest, const DigestSchedule(minute: 22 * 60));
    now = DateTime(2026, 12, 16, 21, 0, 5);
    await run(JobKind.digest);
    expect((await log().last(JobKind.digest))!.period, '2026-12-15', reason: 'nothing due at 21:00 now');
    expect(jobs.scheduled[JobKind.digest], DateTime(2026, 12, 16, 22));
  });

  test("digest: tonight's spend from the ledger as the screens list it, posted once, opening that day", () async {
    final o = reading(amount: 25000, at: DateTime(2026, 12, 15, 12), payee: 'Corner Cafe');
    await store.record(message('sms:today', o), o);
    final shown = MemoryNudgeNotifier();
    final center = NudgeCenter(prefs: prefsOf(api), store: api.kv, notifier: shown, jobs: jobs, now: () => now);
    for (var i = 0; i < 2; i++) {
      await runAppJob(api, JobKind.digest, ledger: store, clock: () => now, scheduler: jobs, nudges: center);
    }
    final n = shown.shown.single;
    expect((n.kind, n.title), (NudgeKind.digest, 'Today: ₹250 spent · 1 payment'));
    expect(n.route, 'money://activity?day=2026-12-15&filter=spent');
    expect((await log().last(JobKind.digest))!.state, {'posted': 'digest:day:2026-12-15'});
  });

  test('reminders: a renewal two days out from the ledger, once; not for a payee marked "Not a subscription"', () async {
    // Streamco is paid on the 5th (Aug–Nov): due 5 Dec.
    now = DateTime(2026, 12, 3, 9, 0, 30);
    final shown = MemoryNudgeNotifier();
    final center = NudgeCenter(prefs: prefsOf(api), store: api.kv, notifier: shown, jobs: jobs, now: () => now);
    for (var i = 0; i < 2; i++) {
      await runAppJob(api, JobKind.reminders, ledger: store, clock: () => now, scheduler: jobs, nudges: center);
    }
    final n = shown.shown.where((n) => n.kind == NudgeKind.renewal).single;
    expect((n.kind, n.title, n.route), (NudgeKind.renewal, 'Streamco renews in 2 days · ₹649', 'money://subscriptions'));
    // Never backed up, with payments since August: the backup reminder too (T16).
    expect(shown.shown.where((n) => n.kind == NudgeKind.backup).single.route, 'money://settings/backup');
    expect(jobs.scheduled[JobKind.reminders], DateTime(2026, 12, 4, 9));

    // Marked: the next renewal is not told (without the mark it would be).
    await store.setPayeeFine(PayeeKey(Direction.debit, 'streamco'), notSubscriptionFlag, fine: true);
    final o = reading(amount: 64900, at: DateTime(2026, 12, 5, 10), payee: 'Streamco');
    await store.record(message('sms:12', o), o);
    now = DateTime(2027, 1, 3, 9, 0, 30);
    await runAppJob(api, JobKind.reminders, ledger: store, clock: () => now, scheduler: jobs, nudges: center);
    expect(shown.shown.where((n) => n.kind == NudgeKind.renewal), hasLength(1));
  });

  test('reminders: no backup reminder within 30 days of the last backup (T16)', () async {
    now = DateTime(2026, 12, 3, 9, 0, 30);
    await BackupLog(api.kv).saveLast(
      BackupRecord(at: DateTime(2026, 11, 20), bytes: 1, summary: BackupSummary(createdAt: DateTime(2026, 11, 20)), place: 'x'),
    );
    final shown = MemoryNudgeNotifier();
    final center = NudgeCenter(prefs: prefsOf(api), store: api.kv, notifier: shown, jobs: jobs, now: () => now);
    await runAppJob(api, JobKind.reminders, ledger: store, clock: () => now, scheduler: jobs, nudges: center);
    expect(shown.shown.where((n) => n.kind == NudgeKind.backup), isEmpty);
  });

  test('the digest keeps the Track-from date and the Review count when it computes insights', () {
    final c = withFreshInsights(
      JobContext(now: now, prefs: const PrefValues({}), trackedFrom: DateTime(2026, 8), toReview: 3),
    );
    expect((c.trackedFrom, c.toReview), (DateTime(2026, 8), 3));
  });

  test('a digest run plans only its own next run: an overdue reminders run is left alone', () async {
    // Both came due in one maintenance window: today's reminders (09:00)
    // are queued and not started when the digest runs.
    jobs.scheduled[JobKind.reminders] = DateTime(2026, 12, 15, 9);
    await run(JobKind.digest);
    expect(jobs.scheduled[JobKind.reminders], DateTime(2026, 12, 15, 9));
    expect(jobs.scheduled[JobKind.digest], DateTime(2026, 12, 16, 21));
  });

  test('digest and reminders compute insights for themselves, without saving them (one writer)', () async {
    expect(await log().insights(), isNull);
    await run(JobKind.digest);
    await run(JobKind.reminders);
    expect(await log().insights(), isNull, reason: 'job:insights is written by the insights lane only');
    expect((await log().last(JobKind.digest))!.finished, isTrue);
    final c = withFreshInsights(
      JobContext(now: now, prefs: await prefsOf(api).readAll(), payments: [
        for (var m = 8; m <= 11; m++)
          Payment(
            id: 'p$m',
            at: DateTime(2026, m, 5, 10),
            amountMinor: 64900,
            flow: MoneyFlow.spend,
            category: 'subscriptions',
            payeeKey: 'streamco',
          ),
      ]),
    );
    expect(c.insights!.recurrences.single.payeeKey, 'streamco');
  });

  test('a failing insights entry never stops the digest: the saved insights are used', () {
    final saved = SavedInsights(computedAt: DateTime(2026, 12, 14));
    final c = withFreshInsights(
      JobContext(now: now, prefs: const PrefValues({}), insights: saved),
      entry: const _Throws(),
    );
    expect(c.insights, same(saved));
  });

  test('the digest turned off: its run is not scheduled again', () async {
    await prefsOf(api).write(Prefs.nudgeOn(NudgeKind.digest), false);
    await run(JobKind.digest);
    expect(jobs.scheduled.containsKey(JobKind.digest), isFalse);
  });

  test('nudge flush: shows what waited and records its run', () async {
    await run(JobKind.nudgeFlush);
    expect((await log().last(JobKind.nudgeFlush))!.finished, isTrue);
  });

  test('N1: a re-read notes payee raw keys first, so a choice moved from schema 4 survives a rename', () async {
    // A payment to a payee whose category was chosen before schema 5: the
    // profile is under the display name, with no raw key (as the 4 → 5 step
    // leaves it), and the app has not been opened since the upgrade.
    const raw = 'acmefoods.4471@okbank';
    final o = reading(amount: 9900, at: DateTime(2026, 12, 10, 12), payee: raw);
    await store.record(message(smsMessageId(1), o), o);
    final ref = PayeeRef.named(displayPayee(raw), credit: false, raw: raw)!;
    final key = PayeeKey(Direction.debit, ref.key);
    await store.setPayeeCategory(key, 'shopping');
    expect((await store.payeeProfile(key))!.rawKeys, isEmpty);

    // The message was read before, with an older prompt: the job re-reads it.
    final job = _NotingApi([stored(1, upiA)], store, key);
    job.store[readKey(1)] = jsonEncode(const AiRead(raw: '{}', model: 'm.litertlm', prompt: 'older', ms: 1).toJson());
    expect(await runReadJob(job, ledger: store), isTrue, reason: 'it recorded the re-read: insights is chained');
    expect(job.rawKeysAtFirstRead, {ref.raw}, reason: 'noted before the model read anything');
  });

  test('N1: apply notes payee raw keys before reconcile-all records a re-reading the ledger missed', () async {
    const raw = 'acmefoods.4471@okbank';
    final o = reading(amount: 9900, at: DateTime(2026, 12, 10, 12), payee: raw);
    await store.record(message(smsMessageId(1), o), o);
    final ref = PayeeRef.named(displayPayee(raw), credit: false, raw: raw)!;
    final key = PayeeKey(Direction.debit, ref.key);
    await store.setPayeeCategory(key, 'shopping');

    // The stored readings are current (a first apply ran without a ledger),
    // but the ledger lacks message 2: only reconcile-all records anything.
    final job = JobApi([stored(1, upiA), stored(2, upiA)]);
    await runApplyJob(job);
    await store.record(message(smsMessageId(1), o), o);
    expect((await store.payeeProfile(key))!.rawKeys, isEmpty);
    expect(await runApplyJob(job, ledger: store), isTrue, reason: 'reconcile-all recorded');
    expect((await store.payeeProfile(key))!.rawKeys, {ref.raw});
  });

  test('N1: a first read (nothing read before) needs no upkeep', () async {
    final key = PayeeKey(Direction.debit, 'nobody');
    final job = _NotingApi([stored(1, upiA)], store, key);
    await runReadJob(job, ledger: store);
    expect(job.rawKeysAtFirstRead, isNull);
  });
}

/// A read job's channel that looks at payee memory when the model is first
/// asked to read.
class _NotingApi extends JobApi {
  _NotingApi(super.base, this.ledger, this.key);
  final LedgerStore ledger;
  final PayeeKey key;
  Set<String>? rawKeysAtFirstRead;
  var _asked = false;

  @override
  Future<({String raw, int ms})> llmPropose(String system, String message) async {
    if (!_asked) {
      _asked = true;
      rawKeysAtFirstRead = (await ledger.payeeProfile(key))?.rawKeys;
    }
    return super.llmPropose(system, message);
  }
}

/// An insights entry with a bug.
final class _Throws extends JobEntry<SavedInsights> {
  const _Throws();
  @override
  JobKind get kind => JobKind.insights;
  @override
  String periodOf(JobContext context) => 'p';
  @override
  JobStep<SavedInsights> run(JobContext context, SavedInsights? saved) => throw StateError('bug');
  @override
  Object? encode(SavedInsights state) => null;
  @override
  SavedInsights? decode(Object? json) => null;
}
