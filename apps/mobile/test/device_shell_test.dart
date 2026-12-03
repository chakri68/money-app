// All messages and observations in this file are synthetic test data, not real messages.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/device_pages.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/capture/session.dart';
import 'package:money_app/capture/track_from.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;

/// The native side of a capture build with nothing pending and no jobs.
class _Api extends CaptureApi {
  final kv = <String, String>{trackFromKey: trackFromJson(DateTime(2026, 12))};
  final started = <String>[];

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => [
    for (final id in ids)
      QueuedMessage(id: id, sentAt: DateTime(2026, 12, 14, 9), sender: 'XX-TESTBK', body: 'Synthetic text $id'),
  ];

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

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('the phone shows the ledger, starts the apply job once, and shows new payments', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final store = LedgerStore.open(NativeDatabase.memory());
    final api = _Api();
    final session = DeviceSession(api: api, source: LedgerMoneySource(api, now: () => now, ledger: store));
    addTearDown(() async {
      session.dispose();
      await store.close();
    });
    Future<void> rec(String id, int amount, DateTime at, String payee) async {
      final o = reading(amount: amount, at: at, payee: payee);
      await t.runAsync(() => store.record(message(id, o), o));
    }

    await rec('sms:1', 50000, DateTime(2026, 12, 3, 13), 'SWIGGY');
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: DeviceShell(session: session)));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pumpAndSettle();
    }
    expect(find.text('Spent this month'), findsOneWidget);
    // Spent, Food and, with no income yet, "Over by" (never "left").
    expect(find.text('₹500'), findsNWidgets(3));
    expect(find.text('Over by'), findsOneWidget);
    expect(find.text('Left this month'), findsNothing);
    expect(find.text('₹620'), findsNothing);
    expect(api.started, ['apply'], reason: 'once per app start, whether or not Settings opens');

    // A job recorded another payment: the session tells the screens.
    await rec('sms:2', 12050, DateTime(2026, 12, 14, 9), 'Uber');
    session.source.changed();
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pumpAndSettle();
    }
    // Spent and Over by.
    expect(find.text('₹620'), findsNWidgets(2));
    expect(find.text('Over by'), findsOneWidget);
    await t.tap(find.text('Activity'));
    await t.pumpAndSettle();
    expect(find.text('Uber'), findsOneWidget);

    // Tapping it opens its detail sheet, with the linked message's text.
    await t.tap(find.text('Uber'));
    for (var i = 0; i < 3; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pumpAndSettle();
    }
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
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();

    // A resume catches up again but does not start the apply job twice.
    await t.runAsync(session.catchUp);
    expect(api.started, ['apply']);
    // Let the load it asked for finish before the ledger closes.
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
  });
}
