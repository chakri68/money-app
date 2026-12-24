// A payment's own name (Name → this payment) through the real ledger
// source: saved, then shown on the next load. Synthetic data only.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/own_categories.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/quick_labels.dart' show PaymentLabel;
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/capture/capture_kv.dart' show prefsOf;
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;

class _Api extends CaptureApi {
  final kv = <String, String>{Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 12))!};

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => const [];

  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true);

  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in kv.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  @override
  Future<void> aiPut(String key, String json) async => kv[key] = json;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  // An own category, saved in the settings as the app saves it.
  const own = OwnCategory(id: 'fun', label: 'Fun');
  final fun = own.category;
  tearDown(() => Category.use());
  test("a payment's own name outlives a category the app doesn't know; a quick label with one is still dropped", () {
    final j = {'name': 'Movie night', 'cat': 'own:gone', 'at': 1, 'paid': 2, 'amount': 3, 'only': 'name'};
    expect(PaymentLabel.fromJson('t', j)?.name, 'Movie night');
    expect(PaymentLabel.fromJson('t', j)?.category, Category.other);
    expect(PaymentLabel.fromJson('t', {...j}..remove('only')), isNull);
  });

  for (final payee in [null, 'Acme Cinemas']) {
    test('a name for this payment alone shows on the next load (payee: $payee)', () async {
      final store = LedgerStore.open(NativeDatabase.memory());
      addTearDown(store.close);
      final o = reading(amount: 106396, at: DateTime(2026, 12, 14, 19), payee: payee);
      await store.record(message('sms:1', o), o);
      final api = _Api();
      final source = LedgerMoneySource(api, now: () => now, ledger: store, jobs: MemoryJobScheduler());
      await prefsOf(api).setOwnerUpi('me@okexample', name: 'Sam');
      await prefsOf(api).write(Prefs.categories, const CategorySettings(own: [own]));
      Category.use(own: [fun]);
      var txn = (await source.load()).txns.single;
      await source.choosePaymentCategories({txn.id!: fun});
      await source.saveSplit(
        txn.id!,
        TxnSplit(totalMinor: 106396, method: SplitMethod.equal, yourMinor: 53198, shares: [SplitShare('Neha', 53198)]),
      );
      txn = (await source.load()).txns.single;
      expect(txn.split, isNotNull);
      expect(txn.category, fun);
      await source.namePayments([(txn, 'Movie night')]);
      // As in the phone's snapshot worker: a fresh isolate knows only the
      // built-ins until it reads the settings (2026-12-24: names saved on a
      // payment in an own category were dropped).
      Category.use();
      final after = (await source.load()).txns.single;
      expect(after.title, 'Movie night');
      expect(after.label?.nameOnly, isTrue);
    });
  }

  testWidgets('Name in the sheet: typed, saved, shown there and on the next load', (t) async {
    t.view.physicalSize = const Size(412 * 3, 1400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final store = LedgerStore.open(NativeDatabase.memory());
    addTearDown(store.close);
    final api = _Api();
    final source = LedgerMoneySource(api, now: () => now, ledger: store, jobs: MemoryJobScheduler());
    late Txn txn;
    await t.runAsync(() async {
      final o = reading(amount: 106396, at: DateTime(2026, 12, 14, 19));
      await store.record(message('sms:1', o), o);
      txn = (await source.load()).txns.single;
    });
    expect(txn.title, 'Payment');
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTxnSheet(context, txn, entries: source, payees: source),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('txn-name')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('rename-text')), 'Movie night');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('rename-save')));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(find.text('Movie night'), findsWidgets, reason: 'shown in the sheet');
    late Txn after;
    await t.runAsync(() async => after = (await source.load()).txns.single);
    expect(after.title, 'Movie night');
  });
}
