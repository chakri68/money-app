// All nudges in this file are synthetic.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/routes.dart';

/// A store where each engine's compare-and-set waits until [engines] of
/// them have read and decided: their read-modify-writes interleave (each
/// read happens before the other's write), as two engines can on the phone.
class InterleavingStore extends MemoryKeyValueStore {
  InterleavingStore({this.armed = true});

  /// Off: writes go straight through (until [arm]).
  bool armed;
  var _arrived = 0;
  final _all = Completer<void>();
  var conflicts = 0;

  void arm() => armed = true;

  @override
  Future<bool> update(String key, String? expected, String json) async {
    if (armed) {
      if (!_all.isCompleted && ++_arrived >= 2) _all.complete();
      await _all.future;
    }
    final ok = await super.update(key, expected, json);
    if (!ok) conflicts++;
    return ok;
  }
}

class Rig {
  Rig({NotifyPermission state = NotifyPermission.granted, this.interactive = false, DateTime? at, MemoryKeyValueStore? kv})
    : notifier = MemoryNudgeNotifier(state: state),
      kv = kv ?? MemoryKeyValueStore(),
      now = at ?? DateTime(2026, 12, 3, 12);
  final MemoryKeyValueStore kv;
  late final prefs = Prefs(kv);
  final MemoryNudgeNotifier notifier;
  final bool interactive;
  final jobs = MemoryJobScheduler();
  DateTime now;
  late final center = NudgeCenter(
    prefs: prefs,
    store: kv,
    notifier: notifier,
    interactive: interactive,
    jobs: jobs,
    now: () => now,
  );

  /// Another engine (a headless job) over the same store.
  NudgeCenter other({NudgeNotifier? notifier}) =>
      NudgeCenter(prefs: Prefs(kv), store: kv, notifier: notifier ?? this.notifier, jobs: jobs, now: () => now);

  Nudge nudge(
    String key, {
    NudgeKind kind = NudgeKind.budget,
    NudgePriority priority = NudgePriority.normal,
    String title = '₹4,000 of ₹5,000 spent',
  }) => Nudge(
    kind: kind,
    title: title,
    body: 'Synthetic payee · 80% of the month',
    dedupeKey: key,
    priority: priority,
    route: const BudgetRoute(),
    createdAt: now,
  );
}

void main() {
  test('shows a nudge with its link, redacted on the lock screen by default', () async {
    final r = Rig();
    expect(await r.center.post(r.nudge('budget:total:2026-12:80')), NudgeOutcome.shown);
    final s = r.notifier.shown.single;
    expect(s.title, '₹4,000 of ₹5,000 spent');
    expect(s.lockScreen, 'Budget update');
    expect(s.lockScreen, isNot(contains('₹')));
    expect(s.showDetails, isFalse);
    expect(s.route, 'money://budget');
    expect(s.id, NudgeCenter.notificationId(NudgeKind.budget, 'budget:total:2026-12:80'));

    await r.prefs.write(Prefs.lockScreenDetails, true);
    await r.center.post(r.nudge('budget:total:2026-12:100'));
    expect(r.notifier.shown.last.showDetails, isTrue);
  });

  test('every kind has a lock-screen line without amounts', () {
    for (final k in NudgeKind.values) {
      expect(k.lockScreen, isNot(matches(RegExp(r'[₹0-9]'))), reason: k.name);
    }
  });

  test('a kind turned off shows nothing', () async {
    final r = Rig();
    await r.prefs.write(Prefs.nudgeOn(NudgeKind.budget), false);
    expect(await r.center.post(r.nudge('a')), NudgeOutcome.off);
    expect(await r.center.post(r.nudge('b', kind: NudgeKind.digest)), NudgeOutcome.shown);
    expect(r.notifier.shown, hasLength(1));
  });

  test('dedupe: one key once within its window, across engines', () async {
    final r = Rig();
    expect(await r.center.post(r.nudge('k')), NudgeOutcome.shown);
    expect(await r.center.post(r.nudge('k')), NudgeOutcome.duplicate);
    expect(await r.other().post(r.nudge('k')), NudgeOutcome.duplicate, reason: 'a job sees the same log');
    r.now = r.now.add(NudgeKind.budget.dedupeFor);
    expect(await r.center.post(r.nudge('k')), NudgeOutcome.shown);
    // The same key of another kind is another nudge.
    expect(await r.center.post(r.nudge('k', kind: NudgeKind.renewal)), NudgeOutcome.shown);
  });

  test('coveredBy: a nudge made moot by a key shown or waiting is a duplicate; it survives being held', () async {
    final r = Rig();
    Nudge low(DateTime at) => Nudge(
      kind: NudgeKind.budget,
      title: 'Synthetic 80%',
      body: 'Synthetic',
      dedupeKey: 'b:80',
      coveredBy: const ['b:100'],
      createdAt: at,
    );
    expect(Nudge.fromJson(low(r.now).toJson())!.coveredBy, ['b:100'], reason: 'kept while it waits');
    expect(await r.center.post(r.nudge('b:100')), NudgeOutcome.shown);
    expect(await r.center.post(low(r.now)), NudgeOutcome.duplicate);
    expect(await r.other().post(low(r.now)), NudgeOutcome.duplicate, reason: 'across engines');
    r.now = r.now.add(NudgeKind.budget.dedupeFor);
    expect(await r.center.post(low(r.now)), NudgeOutcome.shown, reason: 'past the window');

    // Waiting for quiet hours covers too.
    final q = Rig(at: DateTime(2026, 12, 3, 23));
    expect(await q.center.post(q.nudge('c:100')), NudgeOutcome.deferred);
    expect(
      await q.center.post(
        Nudge(kind: NudgeKind.budget, title: 'x', body: 'y', dedupeKey: 'c:80', coveredBy: const ['c:100'], createdAt: q.now),
      ),
      NudgeOutcome.duplicate,
    );
  });

  test('calls run one at a time: two posts of one key at once show it once', () async {
    final r = Rig();
    final both = await Future.wait([r.center.post(r.nudge('same')), r.center.post(r.nudge('same'))]);
    expect(both, [NudgeOutcome.shown, NudgeOutcome.duplicate]);
  });

  test('rate limit per kind', () async {
    final r = Rig();
    for (var i = 0; i < NudgeKind.budget.rateLimit; i++) {
      expect(await r.center.post(r.nudge('b$i')), NudgeOutcome.shown);
    }
    expect(await r.center.post(r.nudge('over')), NudgeOutcome.rateLimited);
    expect(await r.center.post(r.nudge('d', kind: NudgeKind.digest)), NudgeOutcome.shown);
    r.now = r.now.add(NudgeKind.budget.rateWindow);
    expect(await r.center.post(r.nudge('over')), NudgeOutcome.shown, reason: 'a dropped one may come again');
  });

  test('quiet hours: normal waits and shows at flush after they end; low is dropped', () async {
    final r = Rig(at: DateTime(2026, 12, 3, 23, 15));
    expect(await r.center.post(r.nudge('wait')), NudgeOutcome.deferred);
    expect(await r.center.post(r.nudge('wait')), NudgeOutcome.duplicate, reason: 'already waiting');
    expect(await r.center.post(r.nudge('low', priority: NudgePriority.low)), NudgeOutcome.droppedQuiet);
    expect(r.notifier.shown, isEmpty);

    r.now = DateTime(2026, 12, 4, 7, 59);
    expect(await r.center.flush(), 0);
    r.now = DateTime(2026, 12, 4, 8);
    expect(await r.other().flush(), 1, reason: 'a job flushes what the UI deferred');
    expect(r.notifier.shown.single.title, '₹4,000 of ₹5,000 spent');
    expect(await r.center.flush(), 0, reason: 'shown once');
    expect(await r.center.post(r.nudge('wait')), NudgeOutcome.duplicate);
  });

  test('quiet hours do not hold new payments (they hold unusual charges, T17), and can be turned off', () async {
    final r = Rig(at: DateTime(2026, 12, 3, 2));
    expect(await r.center.post(r.nudge('sms:1', kind: NudgeKind.newPayment)), NudgeOutcome.shown);
    expect(await r.center.post(r.nudge('u', kind: NudgeKind.unusual)), NudgeOutcome.deferred);
    expect(await r.center.post(r.nudge('b')), NudgeOutcome.deferred);
    await r.prefs.write(Prefs.quietHours, const QuietHours(on: false));
    expect(await r.center.post(r.nudge('b2')), NudgeOutcome.shown);
  });

  test('a waiting nudge whose kind was turned off is dropped at flush', () async {
    final r = Rig(at: DateTime(2026, 12, 3, 23));
    await r.center.post(r.nudge('w'));
    await r.prefs.write(Prefs.nudgeOn(NudgeKind.budget), false);
    r.now = DateTime(2026, 12, 4, 9);
    expect(await r.center.flush(), 0);
    await r.prefs.write(Prefs.nudgeOn(NudgeKind.budget), true);
    expect(await r.center.flush(), 0, reason: 'gone, not waiting');
  });

  group('permission', () {
    test('a headless engine never asks: denied means dropped quietly', () async {
      final r = Rig(state: NotifyPermission.denied);
      expect(await r.center.post(r.nudge('a')), NudgeOutcome.noPermission);
      expect(r.notifier.requests, 0);
      expect(await r.prefs.read(Prefs.notificationsAsked), isFalse);
    });

    test('the UI asks once, in context, when a nudge would show', () async {
      final r = Rig(state: NotifyPermission.denied, interactive: true)..notifier.grantOnRequest = false;
      expect(await r.center.post(r.nudge('a')), NudgeOutcome.noPermission);
      expect(r.notifier.requests, 1);
      expect(await r.center.post(r.nudge('b')), NudgeOutcome.noPermission);
      expect(r.notifier.requests, 1, reason: 'not again after a refusal');
      // "Turn on" after a refusal opens the system settings instead.
      await r.center.askPermission(again: true);
      expect(r.notifier.settingsOpened, 1);
      expect(r.notifier.requests, 1);
    });

    test('granted on asking: the nudge shows', () async {
      final r = Rig(state: NotifyPermission.denied, interactive: true);
      expect(await r.center.post(r.nudge('a')), NudgeOutcome.shown);
      expect(r.notifier.requests, 1);
    });

    test('flush never asks (it runs at app start), and nothing is held without permission', () async {
      final r = Rig(interactive: true, at: DateTime(2026, 12, 3, 23));
      expect(await r.center.post(r.nudge('held')), NudgeOutcome.deferred);
      r.notifier.state = NotifyPermission.denied;
      r.now = DateTime(2026, 12, 4, 9);
      expect(await r.center.flush(), 0);
      expect(r.notifier.requests, 0);
      expect(await r.prefs.read(Prefs.notificationsAsked), isFalse);

      // A job in quiet hours with notifications off: dropped, not held.
      final night = Rig(state: NotifyPermission.denied, at: DateTime(2026, 12, 3, 23));
      expect(await night.center.post(night.nudge('n')), NudgeOutcome.noPermission);
      expect(night.kv.entries['nudge:budget'] ?? '', isNot(contains('"waiting":[{')));
    });

    test('a build without notifications drops them and never asks', () async {
      final r = Rig(state: NotifyPermission.unsupported, interactive: true);
      expect(await r.center.post(r.nudge('a')), NudgeOutcome.noPermission);
      expect(await r.center.askPermission(again: true), NotifyPermission.unsupported);
      expect(r.notifier.requests, 0);
    });
  });

  test('the log stays bounded and survives a corrupt value', () async {
    final r = Rig();
    r.kv.entries['nudge:newPayment'] = '{not json';
    expect(await r.center.post(r.nudge('sms:1', kind: NudgeKind.newPayment)), NudgeOutcome.shown);
    for (var i = 0; i < 400; i++) {
      r.now = r.now.add(const Duration(minutes: 3));
      await r.center.post(r.nudge('sms:x$i', kind: NudgeKind.newPayment, title: 'x' * 300));
    }
    expect(r.kv.entries['nudge:newPayment']!.length, lessThan(20000));
    expect(r.notifier.shown.last.title.length, lessThanOrEqualTo(80));
    final night = Rig(at: DateTime(2026, 12, 3, 23));
    for (var i = 0; i < 30; i++) {
      await night.center.post(night.nudge('n$i', title: 'y' * 80));
    }
    expect(night.kv.entries['nudge:budget']!.length, lessThan(20000));
  });

  test('cancel takes a nudge back from the screen and from the waiting list', () async {
    final r = Rig();
    await r.center.post(r.nudge('shown'));
    await r.center.cancel(NudgeKind.budget, 'shown');
    expect(r.notifier.cancelled, [NudgeCenter.notificationId(NudgeKind.budget, 'shown')]);
    expect(await r.center.post(r.nudge('shown')), NudgeOutcome.duplicate, reason: 'it was shown once');

    r.now = DateTime(2026, 12, 3, 23);
    expect(await r.center.post(r.nudge('held')), NudgeOutcome.deferred);
    await r.center.cancel(NudgeKind.budget, 'held');
    r.now = DateTime(2026, 12, 4, 9);
    expect(await r.center.flush(), 0);
  });

  group('across engines (compare-and-set)', () {
    test('two engines changing one log at the same time both keep their change', () async {
      final store = InterleavingStore();
      final r = Rig(kv: store);
      final both = await Future.wait([r.center.post(r.nudge('ui')), r.other().post(r.nudge('job'))]);
      expect(both, [NudgeOutcome.shown, NudgeOutcome.shown]);
      expect(store.conflicts, greaterThan(0), reason: 'the writes really interleaved');
      // Both are in the shared log: neither shows again.
      expect(await r.center.post(r.nudge('job')), NudgeOutcome.duplicate);
      expect(await r.other().post(r.nudge('ui')), NudgeOutcome.duplicate);
    });

    test('one nudge posted by two engines at the same time shows once', () async {
      final r = Rig(kv: InterleavingStore());
      final both = await Future.wait([r.center.post(r.nudge('same')), r.other().post(r.nudge('same'))]);
      expect(both.where((o) => o == NudgeOutcome.shown), hasLength(1));
      expect(both, contains(NudgeOutcome.duplicate));
      expect(r.notifier.shown, hasLength(1));
    });

    test('a flush and a deferral at the same time: nothing lost, nothing shown twice', () async {
      final store = InterleavingStore(armed: false);
      final r = Rig(kv: store, at: DateTime(2026, 12, 3, 23));
      expect(await r.center.post(r.nudge('held')), NudgeOutcome.deferred);
      final r2 = Rig(kv: store, at: DateTime(2026, 12, 4, 8, 30));
      store.arm();
      // The flush (morning, another engine) and a new deferral (this one,
      // still at night) read the log before either writes.
      await Future.wait([r2.center.flush(), r.center.post(r.nudge('late'))]);
      expect(store.conflicts, greaterThan(0));
      expect(r2.notifier.shown.map((s) => s.title), hasLength(1), reason: 'the held one, once');
      r2.now = DateTime(2026, 12, 4, 8, 31);
      await r2.center.flush();
      expect(r2.notifier.shown, hasLength(2), reason: 'the late one survived the flush');
      expect(await r2.center.flush(), 0);
    });

    test('a nudge whose showing fails is not recorded, so it may be posted again', () async {
      final r = Rig();
      final failing = _FailingNotifier();
      await expectLater(r.other(notifier: failing).post(r.nudge('k')), throwsStateError);
      expect(await r.center.post(r.nudge('k')), NudgeOutcome.shown);
    });
  });

  group('scheduled flush', () {
    test('a deferral schedules the flush job for when quiet hours end', () async {
      final r = Rig(at: DateTime(2026, 12, 3, 23, 15));
      expect(r.jobs.scheduled, isEmpty);
      await r.center.post(r.nudge('held'));
      expect(r.jobs.scheduled[JobKind.nudgeFlush], DateTime(2026, 12, 4, 8));
      // Quiet hours moved: a later deferral still keeps the first one due.
      await r.prefs.write(Prefs.quietHours, const QuietHours(startMinute: 22 * 60, endMinute: 9 * 60));
      await r.center.post(r.nudge('later', kind: NudgeKind.renewal));
      expect(r.jobs.scheduled[JobKind.nudgeFlush], DateTime(2026, 12, 4, 8), reason: 'the first waiting one');
    });

    test('a flush with nudges still waiting schedules the next one', () async {
      final r = Rig(at: DateTime(2026, 12, 3, 23, 15));
      await r.center.post(r.nudge('a'));
      await r.prefs.write(Prefs.quietHours, const QuietHours(startMinute: 22 * 60, endMinute: 9 * 60));
      await r.center.post(r.nudge('b', kind: NudgeKind.renewal));
      r.jobs.scheduled.clear();
      // The first one is due, but quiet hours now last until 09:00: it waits
      // again, and the flush is scheduled for then.
      r.now = DateTime(2026, 12, 4, 8, 1);
      expect(await r.center.flush(), 0);
      expect(r.jobs.scheduled[JobKind.nudgeFlush], DateTime(2026, 12, 4, 9));
      r.jobs.scheduled.clear();
      r.now = DateTime(2026, 12, 4, 9);
      expect(await r.center.flush(), 2);
      expect(r.jobs.scheduled, isEmpty, reason: 'nothing waits');
    });

    test('quiet hours turned off or shortened: a flush shows what they no longer hold', () async {
      final r = Rig(at: DateTime(2026, 12, 3, 23));
      await r.center.post(r.nudge('held'));
      r.now = DateTime(2026, 12, 3, 23, 5);
      expect(await r.center.flush(), 0, reason: 'still quiet');
      await r.prefs.write(Prefs.quietHours, const QuietHours(on: false));
      expect(await r.center.flush(), 1);

      final s = Rig(at: DateTime(2026, 12, 4, 6));
      await s.center.post(s.nudge('early'));
      await s.prefs.write(Prefs.quietHours, const QuietHours(endMinute: 6 * 60 + 30));
      s.now = DateTime(2026, 12, 4, 6, 31);
      expect(await s.center.flush(), 1, reason: 'they now end at 06:30, not 08:00');
    });

    test('one held nudge that fails to show does not lose the others', () async {
      final r = Rig(at: DateTime(2026, 12, 3, 23));
      await r.center.post(r.nudge('a'));
      await r.center.post(r.nudge('b'));
      r.now = DateTime(2026, 12, 4, 8);
      final once = _FailOnce();
      expect(await r.other(notifier: once).flush(), 1);
      expect(once.shown.single.id, NudgeCenter.notificationId(NudgeKind.budget, 'b'));
    });

    test('a nudge held past its kind\'s staleAfter is dropped, not shown', () async {
      final r = Rig(at: DateTime(2026, 12, 3, 23));
      expect(await r.center.post(r.nudge('d', kind: NudgeKind.digest)), NudgeOutcome.deferred);
      expect(await r.center.post(r.nudge('b')), NudgeOutcome.deferred);
      // The phone was off for two days.
      r.now = DateTime(2026, 12, 5, 12);
      expect(await r.center.flush(), 0);
      expect(r.notifier.shown, isEmpty);

      final fresh = Rig(at: DateTime(2026, 12, 3, 23));
      await fresh.center.post(fresh.nudge('d', kind: NudgeKind.digest));
      fresh.now = DateTime(2026, 12, 4, 8);
      expect(await fresh.center.flush(), 1, reason: 'last night\'s summary still shows in the morning');
    });
  });

  test('title and body are cut when the nudge is built (so waiting ones stay small)', () {
    final n = Rig().nudge('k', title: 'x' * 500);
    expect(n.title.length, Nudge.maxTitle);
    expect(n.title, endsWith('…'));
  });

  test('notification ids are stable and positive', () {
    final a = NudgeCenter.notificationId(NudgeKind.newPayment, 'sms:1');
    expect(a, NudgeCenter.notificationId(NudgeKind.newPayment, 'sms:1'));
    expect(a, isNot(NudgeCenter.notificationId(NudgeKind.newPayment, 'sms:2')));
    expect(a, greaterThanOrEqualTo(0));
    expect(a, lessThan(1 << 31));
  });
}

class _FailingNotifier extends MemoryNudgeNotifier {
  @override
  Future<void> show(ShownNudge n) async => throw StateError('no notification service');
}

class _FailOnce extends MemoryNudgeNotifier {
  var _failed = false;

  @override
  Future<void> show(ShownNudge n) async {
    if (!_failed) {
      _failed = true;
      throw StateError('no notification service');
    }
    await super.show(n);
  }
}
