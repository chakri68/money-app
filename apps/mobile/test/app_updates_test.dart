import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/updates/app_updates.dart';
import 'package:money_app/app/updates/play_updates.dart';

/// Play as the tests want it: [next] is what `check` answers.
class FakePlay implements UpdatePlatform {
  PlayUpdate? next;
  bool throws = false;
  int checks = 0;
  int flexibleStarts = 0;
  int immediateStarts = 0;
  int completes = 0;
  final _progress = StreamController<InstallProgress>.broadcast();

  void push(InstallProgress p) => _progress.add(p);

  @override
  Future<PlayUpdate?> check() async {
    checks++;
    if (throws) throw PlatformException(code: 'ERROR_APP_NOT_OWNED');
    return next;
  }

  @override
  Future<bool> startFlexible() async {
    flexibleStarts++;
    return true;
  }

  @override
  Future<bool> startImmediate() async {
    immediateStarts++;
    return true;
  }

  @override
  Future<bool> complete() async {
    completes++;
    return true;
  }

  @override
  Stream<InstallProgress> get progress => _progress.stream;
}

const _flexible = PlayUpdate(availability: PlayCodes.updateAvailable, flexible: true, immediate: true);

void main() {
  group('the forced-update rule', () {
    test('priority 4 or more forces', () {
      expect(shouldForce(const PlayUpdate(availability: PlayCodes.updateAvailable, immediate: true, priority: 3)), isFalse);
      expect(shouldForce(const PlayUpdate(availability: PlayCodes.updateAvailable, immediate: true, priority: 4)), isTrue);
      expect(shouldForce(const PlayUpdate(availability: PlayCodes.updateAvailable, immediate: true, priority: 5)), isTrue);
    });

    test('three days waiting forces; two do not; unknown does not', () {
      expect(shouldForce(const PlayUpdate(availability: PlayCodes.updateAvailable, immediate: true, staleness: 2)), isFalse);
      expect(shouldForce(const PlayUpdate(availability: PlayCodes.updateAvailable, immediate: true, staleness: 3)), isTrue);
      expect(shouldForce(const PlayUpdate(availability: PlayCodes.updateAvailable, immediate: true)), isFalse);
    });

    test('never when Play does not allow the immediate flow or has no update', () {
      expect(shouldForce(const PlayUpdate(availability: PlayCodes.updateAvailable, priority: 5, staleness: 9)), isFalse);
      expect(shouldForce(const PlayUpdate(availability: 1, immediate: true, priority: 5)), isFalse);
    });

    test('the channel map is read leniently', () {
      final u = PlayUpdate.fromMap({'availability': 2, 'immediate': true, 'priority': 4, 'staleness': null})!;
      expect(u.staleness, isNull);
      expect(shouldForce(u), isTrue);
      expect(PlayUpdate.fromMap('nope'), isNull);
    });
  });

  group('AppUpdates', () {
    late FakePlay play;
    late DateTime now;
    late AppUpdates updates;
    setUp(() {
      play = FakePlay();
      now = DateTime(2026, 12, 22, 10);
      updates = AppUpdates(play, now: () => now);
    });
    tearDown(() => updates.dispose());

    test('no update: nothing shows', () async {
      await updates.check();
      expect(updates.stage, UpdateStage.none);
      expect(updates.visible, isFalse);
    });

    test('a GitHub install (Play refuses or throws): quiet, nothing shows', () async {
      play.throws = true;
      await updates.check();
      expect(updates.stage, UpdateStage.none);
      expect(play.immediateStarts, 0);
    });

    test('flexible: available → Update → downloading → downloaded → Restart', () async {
      play.next = _flexible;
      await updates.check();
      expect(updates.stage, UpdateStage.available);
      await updates.update();
      expect(play.flexibleStarts, 1);
      expect(updates.stage, UpdateStage.downloading);
      play.push(const InstallProgress(PlayCodes.downloading, bytes: 50, total: 100));
      await pumpEventQueue();
      expect(updates.progress, 0.5);
      play.push(const InstallProgress(PlayCodes.downloaded, bytes: 100, total: 100));
      await pumpEventQueue();
      expect(updates.stage, UpdateStage.downloaded);
      await updates.restart();
      expect(play.completes, 1);
    });

    test('a download already done (found at start) offers Restart', () async {
      play.next = const PlayUpdate(availability: PlayCodes.inProgress, status: PlayCodes.downloaded, flexible: true);
      await updates.check();
      expect(updates.stage, UpdateStage.downloaded);
    });

    test('declining Play\'s consent: the resume after it shows Update again', () async {
      updates.start(listenToLifecycle: false);
      play.next = _flexible;
      await pumpEventQueue();
      await updates.update();
      expect(updates.stage, UpdateStage.downloading);
      updates.onResume();
      await pumpEventQueue();
      expect(updates.stage, UpdateStage.available);
    });

    test('checks at most once an hour', () async {
      await updates.check();
      updates.onResume();
      await pumpEventQueue();
      expect(play.checks, 1);
      now = now.add(const Duration(minutes: 61));
      updates.onResume();
      await pumpEventQueue();
      expect(play.checks, 2);
    });

    test('dismissed: hidden this session, shown again at the next stage', () async {
      play.next = _flexible;
      await updates.check();
      updates.dismiss();
      expect(updates.visible, isFalse);
      now = now.add(const Duration(hours: 2));
      await updates.check();
      expect(updates.visible, isFalse);
      play.push(const InstallProgress(PlayCodes.downloaded));
      await pumpEventQueue();
      expect(updates.visible, isTrue);
    });

    test('forced: starts Play\'s immediate flow; cancelled, asks again on the next resume (not the one closing it)', () async {
      play.next = const PlayUpdate(availability: PlayCodes.updateAvailable, flexible: true, immediate: true, staleness: 3);
      await updates.check();
      expect(play.immediateStarts, 1);
      expect(updates.stage, UpdateStage.none);
      // Play's flow closes (cancelled): that resume is skipped.
      updates.onResume();
      await pumpEventQueue();
      expect(play.immediateStarts, 1);
      // The next one asks again, within the hour.
      updates.onResume();
      await pumpEventQueue();
      expect(play.immediateStarts, 2);
    });

    testWidgets('forced waits while a sheet or page is open', (t) async {
      final u = AppUpdates(play, now: () => now);
      var open = true;
      u.canInterrupt = () => !open;
      play.next = const PlayUpdate(availability: PlayCodes.updateAvailable, immediate: true, priority: 5);
      await u.check();
      expect(play.immediateStarts, 0);
      open = false;
      await t.pump(forcedRetry);
      expect(play.immediateStarts, 1);
      u.dispose();
    });
  });

  group('PlayUpdates (the channel)', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const ch = MethodChannel('money/updates');
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));

    test('no Play side (core build): null, then no more calls', () async {
      final p = PlayUpdates();
      expect(await p.check(), isNull);
      expect(await p.startImmediate(), isFalse);
      p.dispose();
    });

    test('Play refuses (a GitHub install): null and false, no throw', () async {
      var calls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
        calls++;
        throw PlatformException(code: '-10');
      });
      final p = PlayUpdates();
      expect(await p.check(), isNull);
      expect(await p.startFlexible(), isFalse);
      expect(calls, 2);
      p.dispose();
    });

    test('reads Play\'s answer', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        ch,
        (call) async => {'availability': 2, 'status': 0, 'flexible': true, 'immediate': true, 'priority': 1, 'staleness': 0},
      );
      final p = PlayUpdates();
      final u = (await p.check())!;
      expect(u.hasUpdate, isTrue);
      expect(shouldForce(u), isFalse);
      p.dispose();
    });
  });

  group('the bar in the shell', () {
    Widget app(AppUpdates updates) => MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: AppShell(
        updates: updates,
        pages: (_) => [for (var i = 0; i < 4; i++) const SizedBox.expand()],
      ),
    );

    testWidgets('none: no bar', (t) async {
      final play = FakePlay();
      final updates = AppUpdates(play);
      await t.pumpWidget(app(updates));
      await t.pumpAndSettle();
      expect(find.text('Update ready'), findsNothing);
      expect(play.checks, 1);
      await t.pumpWidget(const SizedBox());
      updates.dispose();
    });

    testWidgets('ready → Update → downloading → downloaded → Restart; close hides it', (t) async {
      final play = FakePlay()..next = _flexible;
      final updates = AppUpdates(play);
      await t.pumpWidget(app(updates));
      await t.pumpAndSettle();
      expect(find.text('Update ready'), findsOneWidget);
      await t.tap(find.text('Update'));
      // The download's bar runs until Play reports progress.
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(play.flexibleStarts, 1);
      expect(find.text('Downloading update'), findsOneWidget);
      play.push(const InstallProgress(PlayCodes.downloaded));
      await t.pumpAndSettle();
      expect(find.text('Update downloaded'), findsOneWidget);
      await t.tap(find.text('Restart'));
      await t.pump();
      expect(play.completes, 1);
      await t.tap(find.byTooltip('Not now'));
      await t.pumpAndSettle();
      expect(find.text('Update downloaded'), findsNothing);
      await t.pumpWidget(const SizedBox());
      updates.dispose();
    });

    testWidgets('fits a 360 px phone with large text', (t) async {
      t.view.physicalSize = const Size(360, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final play = FakePlay()
        ..next = const PlayUpdate(availability: PlayCodes.inProgress, status: PlayCodes.downloaded, flexible: true);
      final updates = AppUpdates(play);
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(360, 780), textScaler: TextScaler.linear(2)),
          child: app(updates),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Restart'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      updates.dispose();
    });
  });
}
