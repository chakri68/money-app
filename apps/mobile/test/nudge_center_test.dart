// All nudges in this file are synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/routes.dart';

class Rig {
  Rig({NotifyPermission state = NotifyPermission.granted, this.interactive = false, DateTime? at})
    : notifier = MemoryNudgeNotifier(state: state),
      now = at ?? DateTime(2026, 12, 3, 12);
  final kv = MemoryKeyValueStore();
  late final prefs = Prefs(kv);
  final MemoryNudgeNotifier notifier;
  final bool interactive;
  DateTime now;
  late final center = NudgeCenter(
    prefs: prefs,
    store: kv,
    notifier: notifier,
    interactive: interactive,
    now: () => now,
  );

  /// Another engine (a headless job) over the same store.
  NudgeCenter other() => NudgeCenter(prefs: Prefs(kv), store: kv, notifier: notifier, now: () => now);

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

  test('quiet hours do not hold new payments or unusual charges, and can be turned off', () async {
    final r = Rig(at: DateTime(2026, 12, 3, 2));
    expect(await r.center.post(r.nudge('sms:1', kind: NudgeKind.newPayment)), NudgeOutcome.shown);
    expect(await r.center.post(r.nudge('u', kind: NudgeKind.unusual)), NudgeOutcome.shown);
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
