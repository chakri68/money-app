// All data in this file is synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/device_pages.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/capture/session.dart';
import 'package:money_app/capture/setup.dart';
import 'package:money_app/capture/track_from.dart';
import 'package:money_app/features/setup/first_run_page.dart';
import 'package:money_app/features/setup/intro_carousel.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_storage/money_storage.dart';

import 'device_shell_test.dart' show settleLoads;
import 'ledger_snapshot_test.dart' show now;

/// The native side of a capture build: a fresh install unless told otherwise.
class _Api extends CaptureApi {
  _Api({this.grant = true, this.stored = 0, this.supported = true});
  final bool grant;
  final int stored;
  final bool supported;
  final kv = <String, String>{};
  final calls = <String>[];
  var granted = false;
  var models = <LlmModel>[];
  DateTime? importedSince;

  @override
  Future<CaptureStatus> capabilities() async =>
      CaptureStatus(supported: supported, smsGranted: granted, processed: stored);

  @override
  Future<bool> requestPermissions() async {
    calls.add('requestPermissions');
    granted = grant;
    return grant;
  }

  @override
  Future<HistoryImport> importHistory({required DateTime since}) async {
    calls.add('importHistory');
    importedSince = since;
    return const HistoryImport(scanned: 40, candidates: 12, added: 11);
  }

  @override
  Future<String?> llmImport() async {
    calls.add('llmImport');
    models = [
      LlmModel.fromMap({'name': 'test.litertlm', 'bytes': 1, 'active': true, 'loaded': false}),
    ];
    return 'test.litertlm';
  }

  @override
  Future<List<LlmModel>> llmModels() async => models;

  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in kv.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  @override
  Future<void> aiPut(String key, String json) async => kv[key] = json;

  @override
  Future<AiJobStatus> aiJobStatus() async => const AiJobStatus();

  @override
  Future<bool> aiJobStart(String kind, {bool now = false}) async {
    calls.add('start $kind');
    return true;
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('loadSetupState', () {
    test('a new install sees the flow, marked started so a restart shows it again', () async {
      final api = _Api();
      expect(await loadSetupState(api), SetupState.show);
      expect(api.kv[Prefs.setupDone.key], '{"done":false}');
      // A message arrived and a job saved Track-from meanwhile: still unfinished.
      api.kv[Prefs.trackFrom.key] = Prefs.trackFrom.encode(DateTime(2026, 12))!;
      expect(await loadSetupState(api), SetupState.show);
    });

    test('an existing install (Track-from saved, or stored messages) is marked done silently', () async {
      final saved = _Api()..kv[Prefs.trackFrom.key] = Prefs.trackFrom.encode(DateTime(2026, 12))!;
      expect(await loadSetupState(saved), SetupState.done);
      expect(saved.kv[Prefs.setupDone.key], '{"done":true}');
      final messages = _Api(stored: 3);
      expect(await loadSetupState(messages), SetupState.done);
      expect(messages.kv[Prefs.setupDone.key], '{"done":true}');
    });

    test('no capture (core), or the setting unreadable: no flow, the app opens', () async {
      expect(await loadSetupState(_Api(supported: false)), SetupState.notNeeded);
      expect(await loadSetupState(_Failing()), SetupState.notNeeded);
    });
  });

  Future<(DeviceSession, LedgerStore)> session(WidgetTester t, _Api api) async {
    final store = LedgerStore.open(NativeDatabase.memory());
    final s = DeviceSession(
      api: api,
      source: LedgerMoneySource(api, now: () => now, ledger: store),
    );
    addTearDown(() async {
      s.dispose();
      await store.close();
    });
    return (s, store);
  }

  /// Opens the app; a new install's intro slides are skipped (their own
  /// tests are in onboarding_test.dart), once, as a person would.
  Future<void> open(WidgetTester t, DeviceSession s) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: DeviceShell(session: s),
      ),
    );
    await settleLoads(t, until: find.textContaining(RegExp('Set up Money|No payments yet|from your bank SMS')));
    if (find.byType(IntroCarousel).evaluate().isNotEmpty) {
      await t.tap(find.byKey(const ValueKey('intro-skip')));
      await t.pumpAndSettle();
    }
  }

  testWidgets('a new install walks the flow; each step calls its API; the flag persists', (t) async {
    final api = _Api();
    final (s, _) = await session(t, api);
    await open(t, s);
    expect(find.byType(FirstRunPage), findsOneWidget);
    expect(find.text('Read your bank messages'), findsOneWidget);
    expect(api.calls, isEmpty, reason: 'nothing runs before the user acts (no apply job yet)');

    // SMS permission: allowed, on to Track from.
    await t.tap(find.text('Allow SMS access'));
    await t.pumpAndSettle();
    expect(api.calls, ['requestPermissions']);
    // That dialog asked for notifications too: not asked again later.
    expect(api.kv[Prefs.notificationsAsked.key], '{"v":true}');
    expect(find.text('Track from'), findsOneWidget);

    // Track from: the default is the start of this month; choose 3 months.
    final today = DateTime.now();
    final threeMonths = DateTime(today.year, today.month - 2);
    expect(find.text(dayLabel(DateTime(today.year, today.month))), findsOneWidget);
    await t.tap(find.text('Last 3 months'));
    await t.pumpAndSettle();
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(api.kv[Prefs.trackFrom.key], Prefs.trackFrom.encode(threeMonths)!);

    // Import: from the chosen date; the count shows.
    expect(find.text('Import the bank messages already on this phone since ${dayLabel(threeMonths)}.'), findsOneWidget);
    await t.tap(find.text('Import'));
    await t.pumpAndSettle();
    expect(api.importedSince, threeMonths);
    expect(find.textContaining('Found 12 bank messages in 40 SMS · 11 new.'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();

    // Model: the picker; the new model is told to read (it waits for the charger).
    expect(find.textContaining('Long reads run while the phone charges with the screen off.'), findsOneWidget);
    await t.tap(find.text('Import a model'));
    await t.pumpAndSettle();
    expect(api.calls, containsAllInOrder(['llmImport', 'start read']));
    expect(find.text('Installed test.litertlm.'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();

    // Done: says the model reads on the charger; Start opens the app.
    expect(find.text("You're set"), findsOneWidget);
    expect(
      find.text('The model reads your messages on the charger; some may wait on Review until then.'),
      findsOneWidget,
    );
    expect(api.kv[Prefs.setupDone.key], '{"done":false}', reason: 'only Start finishes setup');
    await t.tap(find.text('Start'));
    await settleLoads(t, until: find.text('No payments yet'));
    expect(api.kv[Prefs.setupDone.key], '{"done":true}');
    expect(api.kv[Prefs.introSeen.key], '{"v":true}', reason: 'the intro was skipped: not again');
    expect(find.byType(FirstRunPage), findsNothing);
    expect(api.calls.where((c) => c == 'start apply'), hasLength(1), reason: 'the session starts after setup');
    expect(find.text('Add the AI model?'), findsNothing, reason: 'a model is installed: no offer');
    expect(find.byKey(const ValueKey('model-nudge-card')), findsNothing);

    // The next start skips it.
    await t.pumpWidget(const SizedBox());
    final (again, _) = await session(t, api);
    await open(t, again);
    expect(find.byType(FirstRunPage), findsNothing);
  });

  testWidgets('permission denied: the flow goes on, nothing to import, Settings is named', (t) async {
    final api = _Api(grant: false);
    final (s, _) = await session(t, api);
    await open(t, s);
    await t.tap(find.text('Allow SMS access'));
    await t.pumpAndSettle();
    expect(find.textContaining('SMS access was not allowed. You can go on'), findsOneWidget);
    expect(find.text('Ask again'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    // Track from: a choice, then Skip: nothing saved (the default applies later).
    await t.tap(find.text('Last 3 months'));
    await t.pumpAndSettle();
    await t.tap(find.text('Skip'));
    await t.pumpAndSettle();
    expect(api.kv.containsKey(Prefs.trackFrom.key), isFalse);
    expect(find.textContaining('SMS access is off, so there is nothing to import'), findsOneWidget);
    expect(find.text('Import'), findsNothing);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    // Model: skipped.
    await t.tap(find.text('Skip'));
    await t.pumpAndSettle();
    expect(find.textContaining('allow it in Settings to start recording payments'), findsOneWidget);
    expect(find.textContaining('The model reads your messages'), findsNothing);
    // Back works, then forward again.
    await t.tap(find.text('Back'));
    await t.pumpAndSettle();
    expect(find.text('Local model'), findsOneWidget);
    // The system back goes one step back too, not out of the app.
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Past messages'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    await t.tap(find.text('Skip'));
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await settleLoads(t, until: find.text('No payments yet'));
    expect(api.calls, isNot(contains('importHistory')));
    expect(api.calls, isNot(contains('llmImport')));
    expect(api.kv[Prefs.setupDone.key], '{"done":true}');
    expect(find.byType(FirstRunPage), findsNothing);
    // No model: offered once, over the first screen; the card stays after.
    expect(find.text('Add the AI model?'), findsOneWidget);
    expect(api.kv[Prefs.modelSheetShown.key], '{"v":true}');
    await t.tap(find.byKey(const ValueKey('model-not-now')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('model-nudge-card')), findsOneWidget);
  });

  testWidgets('after a restart mid-setup, the saved Track-from date is the one shown and imported', (t) async {
    final today = DateTime.now();
    final threeMonths = DateTime(today.year, today.month - 2);
    final api = _Api()
      ..granted = true
      ..kv[Prefs.setupDone.key] = '{"done":false}'
      ..kv[Prefs.trackFrom.key] = Prefs.trackFrom.encode(threeMonths)!;
    final (s, _) = await session(t, api);
    await open(t, s);
    expect(find.byType(FirstRunPage), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    final radio = t.widget<RadioGroup<int>>(find.byType(RadioGroup<int>));
    expect(radio.groupValue, 1, reason: 'Last 3 months, as saved');
    await t.tap(find.text('Skip'));
    await t.pumpAndSettle();
    expect(find.text('Import the bank messages already on this phone since ${dayLabel(threeMonths)}.'), findsOneWidget);
    await t.tap(find.text('Import'));
    await t.pumpAndSettle();
    expect(api.importedSince, threeMonths);
  });

  testWidgets('Start opens the app even when saving "done" fails', (t) async {
    final api = _FailingDone()..granted = true;
    final (s, _) = await session(t, api);
    await open(t, s);
    for (final step in ['Continue', 'Skip', 'Skip', 'Skip']) {
      await t.tap(find.text(step));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Start'));
    await settleLoads(t, until: find.text('No payments yet'));
    expect(find.byType(FirstRunPage), findsNothing);
  });

  testWidgets('an existing install opens straight on Overview', (t) async {
    final api = _Api(stored: 120)..granted = true;
    final (s, _) = await session(t, api);
    await open(t, s);
    expect(find.byType(FirstRunPage), findsNothing);
    expect(find.text('No payments yet'), findsOneWidget);
    expect(api.kv[Prefs.setupDone.key], '{"done":true}');
  });

  testWidgets('the preview shows the flow with sample actions, then the app', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const PreviewApp(firstRun: true));
    await t.pumpAndSettle();
    // The intro slides first.
    await t.tap(find.text('Skip'));
    await t.pumpAndSettle();
    expect(find.text('Read your bank messages'), findsOneWidget);
    for (final step in ['Allow SMS access', 'Continue', 'Import', 'Continue', 'Import a model', 'Continue']) {
      await t.tap(find.text(step));
      await t.pumpAndSettle();
    }
    expect(find.textContaining('The model reads your messages on the charger'), findsOneWidget);
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(find.text('Spent this month'), findsOneWidget);
  });
}

/// A capture build whose settings cannot be read.
class _Failing extends _Api {
  @override
  Future<Map<String, String>> aiGet(String prefix) async => throw PlatformException(code: 'BROKEN');
}

/// A new install whose "setup done" cannot be saved.
class _FailingDone extends _Api {
  @override
  Future<void> aiPut(String key, String json) async {
    if (key == Prefs.setupDone.key && json.contains('true')) throw PlatformException(code: 'BROKEN');
    return super.aiPut(key, json);
  }
}
