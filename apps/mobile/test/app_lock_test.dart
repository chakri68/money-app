import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/links.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/security/app_lock.dart';
import 'package:money_app/app/security/lock_screen.dart';
import 'package:money_app/app/security/security_section.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/theme.dart';

/// A phone whose unlock answers when the test says ([answer]).
class FakeLockPlatform implements LockPlatform {
  var available = LockAvailability.available;
  final asked = <Completer<LockAuthResult>>[];
  final windows = <WindowPrivacy>[];

  void answer(LockAuthResult r) => asked.removeAt(0).complete(r);

  @override
  Future<LockAvailability> availability() async => available;

  @override
  Future<LockAuthResult> authenticate() {
    final c = Completer<LockAuthResult>();
    asked.add(c);
    return c.future;
  }

  @override
  Future<void> setWindow(WindowPrivacy privacy) async => windows.add(privacy);
}

void main() {
  late MemoryKeyValueStore kv;
  late Prefs prefs;
  late FakeLockPlatform platform;
  late DateTime now;

  setUp(() {
    kv = MemoryKeyValueStore();
    prefs = Prefs(kv);
    platform = FakeLockPlatform();
    now = DateTime(2026, 12, 4, 10);
  });

  AppLock lockOf() => AppLock(prefs: prefs, platform: platform, clock: () => now);

  Future<void> lockOn({Duration timeout = const Duration(minutes: 1)}) =>
      prefs.write(Prefs.lock, LockPref(on: true, timeout: timeout));

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('AppLock', () {
    test('off: opens at start and every route passes', () async {
      final lock = lockOf();
      expect(lock.state, AppLockState.covered, reason: 'covered until the settings are read');
      await lock.start();
      expect(lock.state, AppLockState.open);
      expect(await lock.gate(const ReviewRoute()), isTrue);
      expect(platform.asked, isEmpty);
      // Background and back: still open, nothing asked.
      lock.background();
      now = now.add(const Duration(hours: 1));
      lock.foreground();
      expect(lock.state, AppLockState.open);
      expect(platform.asked, isEmpty);
    });

    test('on: locked at start, asks at once; a cold route waits and opens after the unlock', () async {
      await lockOn();
      final lock = lockOf();
      // The launching link arrives before the settings are read (cold).
      final cold = lock.gate(const AddRoute());
      await lock.start();
      expect(lock.state, AppLockState.locked);
      expect(platform.asked, hasLength(1), reason: 'asked at once');
      var opened = false;
      unawaited(cold.then((v) => opened = v));
      await settle();
      expect(opened, isFalse, reason: 'never opened behind the lock');
      platform.answer(LockAuthResult.success);
      await settle();
      expect(lock.state, AppLockState.open);
      expect(opened, isTrue);
    });

    test('several routes while locked: only the newest opens, the older ones are dropped', () async {
      await lockOn();
      final lock = lockOf();
      await lock.start();
      final results = <String, bool>{};
      unawaited(lock.gate(const AddRoute()).then((v) => results['widget'] = v));
      unawaited(lock.gate(const ReviewRoute()).then((v) => results['shortcut'] = v));
      unawaited(lock.gate(const BudgetRoute()).then((v) => results['notification'] = v));
      await settle();
      expect(results, {'widget': false, 'shortcut': false}, reason: 'superseded at once');
      platform.answer(LockAuthResult.success);
      await settle();
      expect(results, {'widget': false, 'shortcut': false, 'notification': true});
    });

    test('a cancel or failure stays locked; "Unlock" asks again', () async {
      await lockOn();
      final lock = lockOf();
      await lock.start();
      final route = lock.gate(const SplitsRoute());
      platform.answer(LockAuthResult.cancelled);
      await settle();
      expect(lock.state, AppLockState.locked);
      expect(lock.lastResult, LockAuthResult.cancelled);
      final retry = lock.unlock();
      platform.answer(LockAuthResult.failed);
      expect(await retry, isFalse);
      expect(lock.lastResult, LockAuthResult.failed);
      expect(lock.state, AppLockState.locked);
      final again = lock.unlock();
      platform.answer(LockAuthResult.success);
      expect(await again, isTrue);
      expect(await route, isTrue, reason: 'the waiting route opens after the unlock');
      expect(lock.lastResult, isNull);
    });

    test('locks again only after the timeout in the background (injected clock)', () async {
      await lockOn(timeout: const Duration(minutes: 5));
      final lock = lockOf();
      await lock.start();
      platform.answer(LockAuthResult.success);
      await settle();
      expect(lock.state, AppLockState.open);

      // Away 4:59: covered while away, open again on return, nothing asked.
      lock.background();
      expect(lock.state, AppLockState.covered);
      now = now.add(const Duration(minutes: 4, seconds: 59));
      lock.foreground();
      expect(lock.state, AppLockState.open);
      expect(platform.asked, isEmpty);

      // Away exactly 5:00: locked and asked.
      lock.background();
      now = now.add(const Duration(minutes: 5));
      lock.foreground();
      expect(lock.state, AppLockState.locked);
      expect(platform.asked, hasLength(1));
      platform.answer(LockAuthResult.success);
      await settle();
      expect(lock.state, AppLockState.open);
    });

    test('timeout "at once" locks on every return; a locked screen left and resumed asks again', () async {
      await lockOn(timeout: Duration.zero);
      final lock = lockOf();
      await lock.start();
      platform.answer(LockAuthResult.cancelled);
      await settle();
      // Left on the lock screen and back: asked again.
      lock.background();
      lock.foreground();
      expect(platform.asked, hasLength(1));
      platform.answer(LockAuthResult.success);
      await settle();
      lock.background();
      lock.foreground();
      expect(lock.state, AppLockState.locked);
    });

    test('the prompt going over the app is not a trip to the background', () async {
      await lockOn(timeout: Duration.zero);
      final lock = lockOf();
      await lock.start();
      // The screen-lock prompt is an activity of its own: hidden, then back.
      lock.background();
      lock.foreground();
      expect(platform.asked, hasLength(1), reason: 'no second prompt');
      platform.answer(LockAuthResult.success);
      await settle();
      // A resume arriving after the answer does not lock again.
      lock.foreground();
      expect(lock.state, AppLockState.open);
    });

    test('turning on needs a screen lock and a successful unlock first', () async {
      final lock = lockOf();
      await lock.start();

      platform.available = LockAvailability.noScreenLock;
      expect(await lock.turnOn(), LockEnableResult.noScreenLock);
      expect(platform.asked, isEmpty, reason: 'nothing to ask with');
      expect((await prefs.read(Prefs.lock)).on, isFalse);

      platform.available = LockAvailability.available;
      final cancelled = lock.turnOn(timeout: const Duration(minutes: 15));
      await settle();
      platform.answer(LockAuthResult.cancelled);
      expect(await cancelled, LockEnableResult.notConfirmed);
      expect((await prefs.read(Prefs.lock)).on, isFalse);

      final ok = lock.turnOn(timeout: const Duration(minutes: 15));
      await settle();
      platform.answer(LockAuthResult.success);
      expect(await ok, LockEnableResult.done);
      expect(await prefs.read(Prefs.lock), const LockPref(on: true, timeout: Duration(minutes: 15)));
      expect(lock.state, AppLockState.open, reason: 'turning it on does not lock the open app');

      await lock.turnOff();
      expect((await prefs.read(Prefs.lock)).on, isFalse);
    });

    test('a phone whose screen lock was removed opens and turns the lock off', () async {
      await lockOn();
      final lock = lockOf();
      await lock.start();
      platform.answer(LockAuthResult.unavailable);
      await settle();
      expect(lock.state, AppLockState.open);
      expect((await prefs.read(Prefs.lock)).on, isFalse);
    });

    test('tells the window what to hide', () async {
      await prefs.write(Prefs.hideInRecents, true);
      await lockOn();
      final lock = lockOf();
      await lock.start();
      expect(platform.windows.last, const WindowPrivacy(lockOn: true, locked: true, hideInRecents: true));
      platform.answer(LockAuthResult.success);
      await settle();
      expect(platform.windows.last, const WindowPrivacy(lockOn: true, locked: false, hideInRecents: true));
      await prefs.write(Prefs.hideInRecents, false);
      await settle();
      expect(platform.windows.last, const WindowPrivacy(lockOn: true, locked: false, hideInRecents: false));
    });

    test('no store (the core build): off', () async {
      final lock = AppLock(prefs: Prefs(_ThrowingStore()), platform: platform);
      await lock.start();
      expect(lock.state, AppLockState.open);
    });
  });

  group('LockGate and the shell', () {
    void phone(WidgetTester t) {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
    }

    testWidgets('a widget link while locked opens only after "Unlock"', (t) async {
      phone(t);
      await lockOn();
      final lock = AppLock(prefs: prefs, platform: platform, autoPrompt: false);
      addTearDown(lock.dispose);
      final links = StaticLinks(const AddRoute());
      addTearDown(links.dispose);
      final opened = <AppRoute>[];
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          builder: (context, child) => LockGate(lock: lock, child: child!),
          home: Builder(
            builder: (context) => AppShell(
              pages: (go) => [for (final n in ['T0', 'T1', 'T2', 'T3']) Center(child: Text(n))],
              links: links,
              gate: AppLockScope.maybeOf(context)!.gate,
              onRoute: (context, r) async => opened.add(r),
            ),
          ),
        ),
      );
      await lock.start();
      await t.pumpAndSettle();
      expect(find.text('Money is locked'), findsOneWidget);
      expect(find.text('T0').hitTestable(), findsNothing, reason: 'nothing behind the lock is reachable');
      expect(opened, isEmpty);

      links.open(const ReviewRoute());
      await t.pumpAndSettle();
      expect(opened, isEmpty);

      await t.tap(find.text('Unlock'));
      await t.pump();
      platform.answer(LockAuthResult.cancelled);
      await t.pumpAndSettle();
      expect(find.text('Unlock was cancelled.'), findsOneWidget);
      expect(opened, isEmpty);

      await t.tap(find.text('Unlock'));
      await t.pump();
      platform.answer(LockAuthResult.success);
      await t.pumpAndSettle();
      expect(find.text('Money is locked'), findsNothing);
      expect(opened, [const ReviewRoute()], reason: 'the newest link, after the unlock');
      expect(find.text('T3').hitTestable(), findsOneWidget);
    });
  });

  group('Settings → Security', () {
    Future<AppLock> pump(WidgetTester t) async {
      final lock = AppLock(prefs: prefs, platform: platform, autoPrompt: false);
      await lock.start();
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: ListView(children: [SecuritySection(prefs: prefs, lock: lock)]),
          ),
        ),
      );
      await t.pumpAndSettle();
      return lock;
    }

    testWidgets('turning the lock on asks first; then the timeout shows', (t) async {
      final lock = await pump(t);
      addTearDown(lock.dispose);
      expect(find.text('Lock again after'), findsNothing);
      await t.tap(find.byKey(const ValueKey('app-lock')));
      await t.pump();
      expect(platform.asked, hasLength(1));
      platform.answer(LockAuthResult.success);
      await t.pumpAndSettle();
      expect((await prefs.read(Prefs.lock)).on, isTrue);
      expect(find.text('Lock again after'), findsOneWidget);
      await t.tap(find.text('5 min'));
      await t.pumpAndSettle();
      expect((await prefs.read(Prefs.lock)).timeout, const Duration(minutes: 5));
    });

    testWidgets('a phone with no screen lock cannot turn it on, and says why', (t) async {
      platform.available = LockAvailability.noScreenLock;
      final lock = await pump(t);
      addTearDown(lock.dispose);
      expect(find.textContaining('Needs a screen lock'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('app-lock')));
      await t.pumpAndSettle();
      expect(platform.asked, isEmpty);
      expect((await prefs.read(Prefs.lock)).on, isFalse);
    });

    testWidgets('hide in Recents and privacy mode are saved settings', (t) async {
      final lock = await pump(t);
      addTearDown(lock.dispose);
      await t.tap(find.byKey(const ValueKey('hide-in-recents')));
      await t.pumpAndSettle();
      expect(await prefs.read(Prefs.hideInRecents), isTrue);
      await t.tap(find.byKey(const ValueKey('privacy-mode')));
      await t.pumpAndSettle();
      expect(await prefs.read(Prefs.privacyMode), isTrue);
    });
  });
}

class _ThrowingStore implements KeyValueStore {
  @override
  Future<Map<String, String>> read(String prefix) => throw UnsupportedError('core');
  @override
  Future<void> write(String key, String json) => throw UnsupportedError('core');
  @override
  Future<void> delete(String key) => throw UnsupportedError('core');
  @override
  Future<bool> update(String key, String? expected, String json) => throw UnsupportedError('core');
}
