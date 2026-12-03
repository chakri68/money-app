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

    await t.tap(find.text('Quiet hours'));
    await t.pumpAndSettle();
    expect((await prefs.read(Prefs.quietHours)).on, isFalse);
    expect(find.text('From 10:30 PM'), findsNothing);

    await t.tap(find.text('Details on the lock screen'));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.lockScreenDetails), isTrue);

    // The home-screen widget's amount (T5): on by default.
    expect(await prefs.read(Prefs.widgetShowsAmount), isTrue);
    await t.ensureVisible(find.byKey(const ValueKey('widget-amount')));
    await t.tap(find.byKey(const ValueKey('widget-amount')));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.widgetShowsAmount), isFalse);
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
      expect(find.text(k.label), findsOneWidget, reason: k.name);
    }
    expect(find.text('Last run Dec 3, 9:00 PM'), findsOneWidget);
    expect(find.text('Not run yet'), findsNWidgets(JobKind.values.length - 1));
    expect(find.byType(ElevatedButton), findsNothing, reason: 'nothing here runs them');
  });

  testWidgets('a build without notifications says so', (t) async {
    await show(t, state: NotifyPermission.unsupported);
    expect(find.text("Notifications aren't part of this build."), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
  });
}
