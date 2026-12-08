import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey, StringCodec;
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

  /// Kotlin's onStop/onStart, with elapsedRealtime's time away.
  final presenceEvents = StreamController<LockPresence>.broadcast(sync: true);

  @override
  Stream<LockPresence> get presence => presenceEvents.stream;

  void wentAway() => presenceEvents.add(const WentAway());
  void cameBack(Duration? away) => presenceEvents.add(CameBack(away));

  /// Away for [away] (null: unknown) and back.
  void trip(Duration? away) {
    wentAway();
    cameBack(away);
  }
}

void main() {
  late MemoryKeyValueStore kv;
  late Prefs prefs;
  late FakeLockPlatform platform;

  setUp(() {
    kv = MemoryKeyValueStore();
    prefs = Prefs(kv);
    platform = FakeLockPlatform();
  });

  AppLock lockOf() => AppLock(prefs: prefs, platform: platform);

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
      // Away an hour and back: still open, nothing asked.
      platform.trip(const Duration(hours: 1));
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

    test("locks again only after the timeout away (the phone's elapsed time)", () async {
      await lockOn(timeout: const Duration(minutes: 5));
      final lock = lockOf();
      await lock.start();
      platform.answer(LockAuthResult.success);
      await settle();
      expect(lock.state, AppLockState.open);

      // Away 4:59: covered while away, open again on return, nothing asked.
      platform.wentAway();
      expect(lock.state, AppLockState.covered);
      platform.cameBack(const Duration(minutes: 4, seconds: 59));
      expect(lock.state, AppLockState.open);
      expect(platform.asked, isEmpty);

      // Away exactly 5:00: locked and asked.
      platform.trip(const Duration(minutes: 5));
      expect(lock.state, AppLockState.locked);
      expect(platform.asked, hasLength(1));
      platform.answer(LockAuthResult.success);
      await settle();
      expect(lock.state, AppLockState.open);
    });

    for (final timeout in [Duration.zero, const Duration(minutes: 5)]) {
      test('a clock set back, or an unknown time away, locks (timeout $timeout)', () async {
        await lockOn(timeout: timeout);
        final lock = lockOf();
        await lock.start();
        platform.answer(LockAuthResult.success);
        await settle();
        // The wall clock moved back a minute while away: negative time.
        platform.trip(const Duration(minutes: -1));
        expect(lock.state, AppLockState.locked);
        platform.answer(LockAuthResult.success);
        await settle();
        platform.trip(null);
        expect(lock.state, AppLockState.locked);
      });
    }

    test("back without having left (a cold start's onStart) changes nothing", () async {
      await lockOn();
      final lock = lockOf();
      await lock.start();
      platform.answer(LockAuthResult.success);
      await settle();
      platform.cameBack(null);
      expect(lock.state, AppLockState.open);
    });

    test('timeout "at once" locks on every return; a locked screen left and resumed asks again', () async {
      await lockOn(timeout: Duration.zero);
      final lock = lockOf();
      await lock.start();
      platform.answer(LockAuthResult.cancelled);
      await settle();
      // Left on the lock screen and back: asked again.
      platform.trip(const Duration(seconds: 3));
      expect(platform.asked, hasLength(1));
      platform.answer(LockAuthResult.success);
      await settle();
      platform.trip(const Duration(seconds: 1));
      expect(lock.state, AppLockState.locked);
    });

    test('the prompt going over the app is not a trip away', () async {
      await lockOn(timeout: Duration.zero);
      final lock = lockOf();
      await lock.start();
      // Should a stop/start reach Dart while it asks: ignored.
      platform.trip(Duration.zero);
      expect(platform.asked, hasLength(1), reason: 'no second prompt');
      platform.answer(LockAuthResult.success);
      await settle();
      // A late "back" after the answer does not lock again.
      platform.cameBack(Duration.zero);
      expect(lock.state, AppLockState.open);
    });

    test('a cancelled unlock whose screen stopped the app (Back on the PIN screen) stays locked, asked once', () async {
      await lockOn(timeout: Duration.zero);
      final lock = lockOf();
      await lock.start();
      // API 24–29: the PIN screen stops Money (onStop), Back starts it
      // (onStart) before the answer (onActivityResult).
      platform.trip(const Duration(seconds: 4));
      platform.answer(LockAuthResult.cancelled);
      await settle();
      expect(lock.state, AppLockState.locked);
      expect(platform.asked, isEmpty, reason: 'no prompt loop after a cancel');
      // Left during the prompt and not back yet: the next return asks.
      final again = lock.unlock();
      platform.wentAway();
      platform.answer(LockAuthResult.cancelled);
      await again;
      platform.cameBack(const Duration(minutes: 1));
      expect(platform.asked, hasLength(1));
    });

    for (final (name, backDuringPrompt) in [('back after the answer', false), ('back before the answer', true)]) {
      test('leaving during the turn-off prompt is a trip away: cancelled, an hour later it locks ($name)', () async {
        await lockOn(timeout: const Duration(minutes: 5));
        final lock = lockOf();
        await lock.start();
        platform.answer(LockAuthResult.success);
        await settle();
        expect(lock.state, AppLockState.open);

        final off = lock.turnOff();
        await settle();
        platform.wentAway(); // Home, with the prompt up.
        if (backDuringPrompt) platform.cameBack(const Duration(hours: 1));
        platform.answer(LockAuthResult.cancelled);
        expect(await off, isFalse);
        if (!backDuringPrompt) {
          expect(lock.state, AppLockState.covered, reason: 'away: covered, as any trip');
          platform.cameBack(const Duration(hours: 1));
        }
        expect(lock.state, AppLockState.locked);
        expect((await prefs.read(Prefs.lock)).on, isTrue, reason: 'a cancelled turn-off never unlocks');
      });
    }

    test('the turn-off prompt cancelled with Back on the PIN screen: decided by the time it was up', () async {
      await lockOn(timeout: const Duration(minutes: 5));
      final lock = lockOf();
      await lock.start();
      platform.answer(LockAuthResult.success);
      await settle();
      final quick = lock.turnOff();
      await settle();
      platform.trip(const Duration(seconds: 3));
      platform.answer(LockAuthResult.cancelled);
      expect(await quick, isFalse);
      expect(lock.state, AppLockState.open, reason: '3 s is under the timeout');

      final slow = lock.turnOff();
      await settle();
      platform.trip(const Duration(hours: 3));
      platform.answer(LockAuthResult.cancelled);
      expect(await slow, isFalse);
      expect(lock.state, AppLockState.locked, reason: 'the PIN screen left up for 3 h, then Back');
    });

    test('switching the lock off while locked keeps it locked', () async {
      await lockOn();
      final lock = lockOf();
      await lock.start();
      platform.answer(LockAuthResult.cancelled);
      await settle();
      await prefs.write(Prefs.lock, const LockPref());
      await settle();
      expect(lock.state, AppLockState.locked, reason: 'only an unlock opens it');
    });

    test('an unreadable lock setting counts as on', () async {
      kv.entries[Prefs.lock.key] = 'not json';
      final lock = lockOf();
      await lock.start();
      expect(lock.state, AppLockState.locked);
      kv.entries[Prefs.lock.key] = '{"on":false}';
      expect((await prefs.read(Prefs.lock)).on, isTrue, reason: 'not the shape Prefs writes');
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

      // Off asks too: cancelled stays on, unlocked turns it off.
      final notOff = lock.turnOff();
      await settle();
      platform.answer(LockAuthResult.cancelled);
      expect(await notOff, isFalse);
      expect((await prefs.read(Prefs.lock)).on, isTrue);
      final off = lock.turnOff();
      await settle();
      platform.answer(LockAuthResult.success);
      expect(await off, isTrue);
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
      expect(find.text('The Money App is locked'), findsOneWidget);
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
      expect(find.text('The Money App is locked'), findsNothing);
      expect(opened, [const ReviewRoute()], reason: 'the newest link, after the unlock');
      expect(find.text('T3').hitTestable(), findsOneWidget);
    });
  });

  group('LockGate guards', () {
    Future<(AppLock, List<String>)> pumpLocked(WidgetTester t, {Duration timeout = const Duration(minutes: 1)}) async {
      await lockOn(timeout: timeout);
      final lock = AppLock(prefs: prefs, platform: platform);
      final pressed = <String>[];
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          builder: (context, child) => LockGate(lock: lock, child: child!),
          home: Scaffold(
            body: Column(
              children: [
                TextButton(onPressed: () => pressed.add('hidden button'), child: const Text('Hidden')),
                const TextField(key: ValueKey('hidden-field')),
              ],
            ),
          ),
        ),
      );
      return (lock, pressed);
    }

    testWidgets('a keyboard cannot reach the app under the lock; a focused field loses focus', (t) async {
      final (lock, pressed) = await pumpLocked(t);
      addTearDown(lock.dispose);
      // Open first, a field focused (an add sheet being typed in).
      platform.available = LockAvailability.available;
      await lock.start();
      platform.answer(LockAuthResult.success);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('hidden-field')));
      await t.pump();
      bool fieldFocused() => t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;
      expect(fieldFocused(), isTrue);

      // Away past the timeout: locked (and asking).
      platform.trip(const Duration(minutes: 2));
      await t.pump();
      expect(find.text('The Money App is locked'), findsOneWidget);
      expect(fieldFocused(), isFalse, reason: 'unfocused: the soft keyboard goes');
      platform.answer(LockAuthResult.cancelled);
      await t.pumpAndSettle();

      for (var i = 0; i < 6; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyEvent(LogicalKeyboardKey.space);
        await t.pump();
      }
      expect(pressed, isEmpty, reason: 'Tab and Enter never reach the hidden app');
      expect(lock.state, AppLockState.locked);
    });

    testWidgets('the real lifecycle: turn-off prompt, PIN screen left up, Back: locked', (t) async {
      final (lock, pressed) = await pumpLocked(t, timeout: const Duration(minutes: 5));
      addTearDown(lock.dispose);
      await lock.start();
      platform.answer(LockAuthResult.success);
      await t.pumpAndSettle();
      Future<void> lifecycle(AppLifecycleState s) => t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec().encodeMessage(s.toString()),
        (_) {},
      );
      final off = lock.turnOff();
      await t.pump();
      // The keyguard's PIN screen over Money: onPause, onStop (Kotlin
      // records it and says so even while prompting).
      await lifecycle(AppLifecycleState.inactive);
      await lifecycle(AppLifecycleState.paused);
      platform.wentAway();
      await t.pump();
      // Hours later, opened from Recents: Back on the PIN screen. Money's
      // onStart (cameBack), the answer (onActivityResult), then onResume.
      platform.cameBack(const Duration(hours: 2));
      platform.answer(LockAuthResult.cancelled);
      expect(await off, isFalse);
      await lifecycle(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('The Money App is locked'), findsOneWidget);
      expect(lock.state, AppLockState.locked);
      expect(platform.asked, hasLength(1), reason: 'asks for the unlock');
      expect(pressed, isEmpty);
    });

    testWidgets('"At once": the real lifecycle around the unlock prompt does not lock again', (t) async {
      final (lock, _) = await pumpLocked(t, timeout: Duration.zero);
      addTearDown(lock.dispose);
      await lock.start();
      expect(platform.asked, hasLength(1));
      // The keyguard confirm screen (API 24–28) or Android 10's PIN screen
      // is an activity over the app: Flutter hears inactive, hidden, paused;
      // Kotlin says wentAway (onStop) and cameBack (onStart, before the
      // answer); Dart holds them while it asks.
      // As the engine sends it (`flutter/lifecycle`); Flutter fills in the
      // states between.
      Future<void> lifecycle(AppLifecycleState s) => t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec().encodeMessage(s.toString()),
        (_) {},
      );
      await lifecycle(AppLifecycleState.inactive);
      await lifecycle(AppLifecycleState.paused);
      platform.wentAway();
      await t.pump();
      platform.cameBack(const Duration(seconds: 5));
      // onActivityResult (the answer) comes before onResume.
      platform.answer(LockAuthResult.success);
      await t.pump();
      // onResume: Flutter replays hidden → inactive → resumed.
      await lifecycle(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(lock.state, AppLockState.open);
      expect(platform.asked, isEmpty, reason: 'asked once, not again');
      expect(find.text('The Money App is locked'), findsNothing);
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
