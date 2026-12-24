// All messages and observations in this file are synthetic test data, not real messages.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/device_pages.dart';
import 'package:money_app/app/controls.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/capture/session.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show NotPayment;
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;
import 'review_settle_test.dart' show reviewLedger;
import 'package:money_app/app/studio.dart' show StudioLoader;

/// The native side of a capture build with nothing pending and no jobs.
class _Api extends CaptureApi {
  final kv = <String, String>{
    Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 12))!,
    // No model here, but Overview's card offering one was closed (its own
    // tests: first_run_test, onboarding_test), so the page reads as before.
    Prefs.modelCardClosed.key: Prefs.modelCardClosed.encode(true)!,
    // Past the intro (its own tests: onboarding_test).
    Prefs.introSeen.key: Prefs.introSeen.encode(true)!,
  };
  final started = <String>[];

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => [
    for (final id in ids)
      QueuedMessage(id: id, sentAt: DateTime(2026, 12, 14, 9), sender: 'XX-TESTBK', body: 'Synthetic text $id'),
  ];

  @override
  Future<List<LlmModel>> llmModels() async => const [];

  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true, smsGranted: true);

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
    started.add(kind);
    return true;
  }
}

/// Lets the ledger loads (real async: the in-memory database) finish: real
/// time in short windows, a frame after each, until no progress indicator is
/// left and [until] (if given) is shown, capped. Never `pumpAndSettle` while
/// a load's spinner animates: it would never settle.
Future<void> settleLoads(WidgetTester t, {Finder? until, int max = 250}) async {
  for (var i = 0; i < max; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump();
    final busy = find.byType(CircularProgressIndicator).evaluate().isNotEmpty ||
        find.byType(StudioLoader).evaluate().isNotEmpty;
    if (i >= 3 && !busy && (until == null || until.evaluate().isNotEmpty)) break;
  }
  await t.pumpAndSettle();
}

/// The transaction sheet's scrolling list.
Finder _sheetList() => find.descendant(of: find.byType(TxnSheet), matching: find.byType(Scrollable)).first;

/// Job status as the Kotlin side lists it: [listed] while a chained run
/// waits or runs.
class _JobsApi extends _Api {
  var listed = <String>[];

  @override
  Future<AiJobStatus> aiJobStatus() async => AiJobStatus({for (final k in listed) k: JobProgress(k, 0, 0)});
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('a chained insights run is watched until it ends; then the screens reload', (t) async {
    final store = LedgerStore.open(NativeDatabase.memory());
    final api = _JobsApi();
    final session = DeviceSession(
      api: api,
      source: LedgerMoneySource(api, now: () => now, ledger: store),
    );
    addTearDown(() async {
      session.dispose();
      await store.close();
    });
    var told = 0;
    session.source.addListener(() => told++);
    // A write chained insights: the run is listed while it waits.
    api.listed = ['insights'];
    session.source.onChained!();
    await t.pump(const Duration(seconds: 3));
    expect(session.jobs.runningKind('insights'), isTrue);
    expect(told, 0);
    api.listed = [];
    await t.pump(const Duration(seconds: 3));
    expect(told, 1, reason: 'jobFinished(insights) reloads what Upcoming and Subscriptions show');
    await t.pump(const Duration(seconds: 3));
    expect(told, 1, reason: 'the poll stopped');
  });

  testWidgets('the phone shows the ledger, starts the apply job once, and shows new payments', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final store = LedgerStore.open(NativeDatabase.memory());
    final api = _Api();
    final session = DeviceSession(
      api: api,
      source: LedgerMoneySource(api, now: () => now, ledger: store),
    );
    addTearDown(() async {
      session.dispose();
      await store.close();
    });
    Future<void> rec(String id, int amount, DateTime at, String payee) async {
      final o = reading(amount: amount, at: at, payee: payee);
      await t.runAsync(() => store.record(message(id, o), o));
    }

    await rec('sms:1', 50000, DateTime(2026, 12, 3, 13), 'SWIGGY');
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: DeviceShell(session: session),
      ),
    );
    await settleLoads(t, until: find.text('Spent this month'));
    expect(find.text('Spent this month'), findsOneWidget);
    // Spent, Food and, with no income yet, a negative net (never "left":
    // that is a budget's word).
    expect(find.text('₹500'), findsNWidgets(2));
    expect(find.text('−₹500'), findsOneWidget);
    expect(find.text('Net this month'), findsOneWidget);
    expect(find.text('Left this month'), findsNothing);
    expect(find.byKey(const ValueKey('overview-set-budget')), findsOneWidget, reason: 'no budget set');
    expect(find.text('₹620'), findsNothing);
    expect(api.started, ['apply'], reason: 'once per app start, whether or not Settings opens');

    // A job recorded another payment: the session tells the screens.
    await rec('sms:2', 12050, DateTime(2026, 12, 14, 9), 'Uber');
    session.source.changed();
    await settleLoads(t, until: find.text('₹620'));
    // Spent, and the net below zero.
    expect(find.text('₹620'), findsOneWidget);
    expect(find.text('−₹620'), findsOneWidget);
    await t.tap(find.text('Activity'));
    await t.pumpAndSettle();
    expect(find.text('Uber'), findsOneWidget);

    // Tapping it opens its detail sheet, with the linked message's text.
    await t.tap(find.text('Uber'));
    await settleLoads(t, until: find.byType(TxnSheet));
    // The sheet's list is lazy: scroll to the message (guide-sized body text).
    await t.scrollUntilVisible(find.text('Synthetic text 2'), 200, scrollable: _sheetList());
    expect(find.descendant(of: find.byType(TxnSheet), matching: find.text('Synthetic text 2')), findsOneWidget);
    await t.tapAt(const Offset(200, 40));
    await t.pumpAndSettle();
    expect(find.byType(TxnSheet), findsNothing);

    // In the background, a job ending refreshes nothing; resuming does.
    session.foreground = false;
    var told = 0;
    session.source.addListener(() => told++);
    session.jobFinished('apply');
    expect(told, 0);
    session.foreground = true;
    session.jobFinished('apply');
    expect(told, 1);
    await settleLoads(t);

    // A resume catches up again but does not start the apply job twice.
    await t.runAsync(session.catchUp);
    expect(api.started, ['apply']);
    // Let the load it asked for finish before the ledger closes.
    await settleLoads(t);
  });

  testWidgets('Review on the phone: settle, undo from Settled and from the sheet, screens reload', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final store = await t.runAsync(reviewLedger);
    final api = _Api();
    final session = DeviceSession(
      api: api,
      source: LedgerMoneySource(api, now: () => now, ledger: store),
    );
    addTearDown(() async {
      session.dispose();
      await store!.close();
    });
    Future<void> settle([Finder? until]) => settleLoads(t, until: until);

    Future<void> tab(String name, [Finder? until]) async {
      await t.tap(find.descendant(of: find.byType(FrostedNavBar), matching: find.text(name)));
      await settle(until);
    }

    Finder card(String title) => find.ancestor(of: find.text(title), matching: find.byType(Surface)).first;

    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: DeviceShell(session: session),
      ),
    );
    await settle(find.text('Spent this month'));
    await tab('Review');
    expect(find.text('2 to check · about 20 s in all', skipOffstage: false), findsOneWidget);

    // Not a payment: the Cafe conflict moves to the settled list.
    final notPayment = find.descendant(of: card('Same reference, different amount'), matching: find.text('Not a payment'));
    await t.ensureVisible(notPayment);
    await t.pumpAndSettle();
    await t.tap(notPayment);
    await settle(find.text('1 to check · about 10 s in all', skipOffstage: false));
    expect(find.text('1 to check · about 10 s in all', skipOffstage: false), findsOneWidget);
    expect(find.text('Not payments (settled by you)'), findsOneWidget);
    expect((await t.runAsync(() => store!.userDecision('sms:4'))), const NotPayment());

    // Undo from the settled list: back in review.
    final settledUndo = find.descendant(of: find.byType(ListRow), matching: find.text('Undo'));
    await t.ensureVisible(settledUndo);
    await t.pumpAndSettle();
    await t.tap(settledUndo);
    await settle(find.text('2 to check · about 20 s in all', skipOffstage: false));
    expect(find.text('2 to check · about 20 s in all', skipOffstage: false), findsOneWidget);
    expect(find.text('Not payments (settled by you)'), findsNothing);

    // Same as Uber: the email joins it, the review clears, still two ₹300 payments.
    final same = find.descendant(of: card('Possible duplicate'), matching: find.text('Same')).first;
    await t.ensureVisible(same);
    await t.pumpAndSettle();
    await t.tap(same);
    await settle(find.text('1 to check · about 10 s in all', skipOffstage: false));
    expect(find.text('Possible duplicate'), findsNothing);
    expect((await t.runAsync(() => store!.posted()))!.where((p) => p.amountMinor == 30000), hasLength(2));

    // Undo from Uber's sheet on Activity: the sheet closes, the item is back.
    await tab('Activity');
    await t.tap(find.text('Uber'));
    await settle(find.byType(TxnSheet));
    await t.scrollUntilVisible(find.text('Decided by you'), 200, scrollable: _sheetList());
    final undo = find.descendant(of: find.byType(TxnSheet), matching: find.text('Undo'));
    expect(find.text('Decided by you'), findsOneWidget);
    await t.ensureVisible(undo);
    await t.pumpAndSettle();
    await t.tap(undo);
    await settle();
    expect(find.byType(TxnSheet), findsNothing);
    await tab('Review', find.text('Possible duplicate'));
    expect(find.text('Possible duplicate'), findsOneWidget);
    expect(find.text('2 to check · about 20 s in all', skipOffstage: false), findsOneWidget);
  });
}
