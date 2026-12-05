import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/notifications_section.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/theme.dart';

void main() {
  Future<(Prefs, MemoryNudgeNotifier)> show(
    WidgetTester t, {
    NotifyPermission state = NotifyPermission.granted,
    MemoryKeyValueStore? store,
  }) async {
    t.view.physicalSize = const Size(412 * 2, 1600 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final kv = store ?? MemoryKeyValueStore();
    final prefs = Prefs(kv);
    final notifier = MemoryNudgeNotifier(state: state);
    final center = NudgeCenter(prefs: prefs, store: kv, notifier: notifier, interactive: true);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ListView(children: [NotificationsSection(prefs: prefs, nudges: center, jobs: JobLog(kv))]),
        ),
      ),
    );
    await t.pumpAndSettle();
    return (prefs, notifier);
  }

  testWidgets('shows the permission, a toggle per live kind, quiet hours and the lock screen choice', (t) async {
    final (prefs, notifier) = await show(t);
    expect(find.text('Allowed'), findsOneWidget);
    for (final k in NudgeKind.values) {
      expect(find.text(k.label), k.live ? findsOneWidget : findsNothing, reason: k.name);
    }
    expect(find.text('Quiet hours'), findsOneWidget);
    expect(find.text('From 10:30 PM'), findsOneWidget);
    expect(find.text('Until 8:00 AM'), findsOneWidget);
    expect(notifier.requests, 0, reason: 'never asked just for opening the page');

    await t.tap(find.text(NudgeKind.newPayment.label));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.nudgeOn(NudgeKind.newPayment)), isFalse);

    await t.ensureVisible(find.text('Quiet hours'));
    await t.pumpAndSettle();
    await t.tap(find.text('Quiet hours'));
    await t.pumpAndSettle();
    expect((await prefs.read(Prefs.quietHours)).on, isFalse);
    expect(find.text('From 10:30 PM'), findsNothing);

    await t.ensureVisible(find.text('Details on the lock screen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Details on the lock screen'));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.lockScreenDetails), isTrue);

    // The home-screen widget's amount (T5): on by default.
    expect(await prefs.read(Prefs.widgetShowsAmount), isTrue);
    await t.ensureVisible(find.byKey(const ValueKey('widget-amount')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('widget-amount')));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.widgetShowsAmount), isFalse);
  });

  testWidgets('unusual charges (T17): on by default with the new-payee minimum, multiple and odd hours', (t) async {
    final (prefs, _) = await show(t);
    expect(find.text('Unusual charges'), findsOneWidget);
    expect(find.text('New payee: ₹2,000+'), findsOneWidget);
    expect(find.text('Far above: 3×'), findsOneWidget);
    expect(find.text('Odd hours'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('unusual-min')));
    await t.pumpAndSettle();
    await t.tap(find.text('₹5,000'));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.alertNewPayeeMin), 500000);
    expect(find.text('New payee: ₹5,000+'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('unusual-multiple')));
    await t.pumpAndSettle();
    await t.tap(find.text('5× the usual amount'));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.alertMultiple), 5);

    await t.tap(find.byKey(const ValueKey('unusual-odd-hour')));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.alertOddHour), isFalse);

    // Off: the thresholds hide.
    await t.tap(find.text('Unusual charges'));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.nudgeOn(NudgeKind.unusual)), isFalse);
    expect(find.byKey(const ValueKey('unusual-min')), findsNothing);
    expect(find.text('Odd hours'), findsNothing);
  });

  testWidgets('off: "Turn on" asks in context; a toggle turned on asks too, once', (t) async {
    final (prefs, notifier) = await show(t, state: NotifyPermission.denied);
    expect(find.text('Off for Money'), findsOneWidget);
    expect(notifier.requests, 0);

    notifier.grantOnRequest = false;
    await prefs.write(Prefs.nudgeOn(NudgeKind.newPayment), false);
    await t.pumpAndSettle();
    await t.tap(find.text(NudgeKind.newPayment.label));
    await t.pumpAndSettle();
    expect(notifier.requests, 1, reason: 'turning a kind on is the moment to ask');
    // Refused: the button now opens the system settings.
    expect(find.text('Open settings'), findsOneWidget);
    await t.tap(find.text('Open settings'));
    await t.pumpAndSettle();
    expect(notifier.settingsOpened, 1);

    notifier.state = NotifyPermission.granted;
    await prefs.write(Prefs.lockScreenDetails, false);
    await t.pumpAndSettle();
    expect(find.text('Allowed'), findsOneWidget);
  });

  testWidgets('quiet hours say held nudges show when they end; each background check says when it last ran', (t) async {
    final done = DateTime(2026, 12, 3, 21);
    await show(
      t,
      store: MemoryKeyValueStore({
        JobLog.keyOf(JobKind.digest): jsonEncode(
          JobRun(kind: JobKind.digest, period: '2026-12-03', startedAt: done, finishedAt: done).toJson(),
        ),
      }),
    );
    expect(find.textContaining('held until quiet hours end'), findsOneWidget);
    for (final k in JobKind.values) {
      expect(find.text(k.label), k.listed ? findsOneWidget : findsNothing, reason: k.name);
    }
    expect(find.text('Last run Dec 3, 9:00 PM'), findsOneWidget);
    expect(find.text('Not run yet'), findsNWidgets(JobKind.values.where((k) => k.listed).length - 1));
    expect(find.byType(ElevatedButton), findsNothing, reason: 'nothing here runs them');
  });

  testWidgets('the spending summary: off, daily or weekly, its time and day; a note inside quiet hours', (t) async {
    final (prefs, _) = await show(t);
    final digest = find.byKey(const ValueKey('digest-settings'));
    await t.ensureVisible(digest);
    expect(find.descendant(of: digest, matching: find.text('At 9:00 PM')), findsOneWidget);
    expect(find.text('On Sunday'), findsNothing, reason: 'daily by default');

    await t.tap(find.text('Weekly'));
    await t.pumpAndSettle();
    expect((await prefs.read(Prefs.digest)).cadence, DigestCadence.weekly);
    await t.tap(find.text('On Sunday'));
    await t.pumpAndSettle();
    await t.tap(find.text('Friday'));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.digest), const DigestSchedule(cadence: DigestCadence.weekly, weekday: DateTime.friday));
    expect(find.text('On Friday'), findsOneWidget);

    await t.tap(find.text('Off'));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.nudgeOn(NudgeKind.digest)), isFalse);
    expect(find.text('On Friday'), findsNothing);
    expect((await prefs.read(Prefs.digest)).weekday, DateTime.friday, reason: 'kept for when it is on again');

    await t.tap(find.text('Daily'));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.nudgeOn(NudgeKind.digest)), isTrue);
    expect((await prefs.read(Prefs.digest)).cadence, DigestCadence.daily);

    await prefs.write(Prefs.digest, const DigestSchedule(minute: 23 * 60));
    await t.pumpAndSettle();
    expect(find.text('That is inside quiet hours: it waits until 8:00 AM.'), findsOneWidget);
    expect(find.byKey(const ValueKey('digest-previous-day')), findsNothing);

    // A morning time sums up the previous day, and says so.
    await prefs.write(Prefs.digest, const DigestSchedule(minute: 8 * 60));
    await t.pumpAndSettle();
    expect(find.text('Summary of the previous day.'), findsOneWidget);
  });

  testWidgets('a build without notifications says so', (t) async {
    await show(t, state: NotifyPermission.unsupported);
    expect(find.text("Notifications aren't part of this build."), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
  });
}
