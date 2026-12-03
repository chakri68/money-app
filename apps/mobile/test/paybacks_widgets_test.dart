// Auto-settle on screen (T13), over the preview's sample data (synthetic).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/paybacks.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/txn_row.dart';
import 'package:money_app/features/splits/remind.dart';
import 'package:money_app/preview/sample_snapshot.dart';
import 'package:money_app/preview/sample_source.dart';

void main() {
  Future<void> sheet(WidgetTester t, SampleMoneySource source, String name) async {
    t.view.physicalSize = const Size(412 * 3, 915 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = await source.load();
    final balance = s.people.firstWhere((p) => p.name == name);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSplitsPerson(
                context,
                people: source.people,
                name: name,
                balance: balance,
                paybacks: source.paybacks,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets('the sheet shows what a payment settled; Undo reopens it', (t) async {
    final source = SampleMoneySource();
    await sheet(t, source, 'Asha');
    expect(find.text('Zomato'), findsOneWidget);
    expect(find.text('Settled by their payment on 20 Nov'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('payback-undo-$samplePaybackSettled')));
    await t.pumpAndSettle();
    expect(find.text('₹300 is open again.'), findsNWidgets(2), reason: 'the row and the snack bar');
    final s = await source.load();
    final asha = s.people.firstWhere((p) => p.name == 'Asha');
    expect(asha.payments.firstWhere((x) => x.payment.txnId == 'sample-11').settled, isFalse);
    expect(s.txns.firstWhere((x) => x.id == samplePaybackSettled).payback, isNull);
    expect((await source.paybacks.log.read(samplePaybackSettled))!.state, PaybackState.undone);
  });

  testWidgets('a part payment: applied to one split, it pays what it was and the rest stays owed', (t) async {
    final source = SampleMoneySource();
    await sheet(t, source, 'Ravi');
    expect(find.text('₹500 from Ravi on 23 Nov'), findsOneWidget);
    expect(find.text('Not an exact match for any split.'), findsOneWidget);
    // His ₹200 earlier paid part of PVR.
    expect(find.text('Part paid by their payment on 19 Nov'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('payback-settle-$samplePaybackSuggested')));
    await t.pumpAndSettle();
    expect(find.text('What did ₹500 pay for?'), findsOneWidget);
    expect(find.textContaining('Pays ₹216 of'), findsNothing);
    expect(find.textContaining('₹284 more than owed'), findsOneWidget, reason: 'Swiggy: ₹216 open');
    expect(find.textContaining('₹40 more than owed'), findsOneWidget, reason: 'PVR: ₹460 open');
    expect(find.textContaining('Oldest first · Pays ₹500 of ₹676'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('payback-part-all')));
    await t.pumpAndSettle();
    final ravi = (await source.load()).people.firstWhere((p) => p.name == 'Ravi');
    expect(ravi.amountMinor, 17600, reason: '₹676 less the ₹500');
    final pvr = ravi.payments.firstWhere((x) => x.payment.txnId == 'sample-12');
    final swiggy = ravi.payments.firstWhere((x) => x.payment.txnId == 'sample-1');
    expect((pvr.settled, pvr.settledBy?.creditId), (true, samplePaybackSuggested), reason: 'the older one first');
    expect((swiggy.paidMinor, swiggy.partPaid), (4000, true));
    expect(ravi.suggestions, isEmpty);
    expect(find.text('Applied ₹500 to PVR Cinemas and Swiggy.'), findsWidgets);
  });

  testWidgets('more than owed: the rest is noted, never applied', (t) async {
    final source = SampleMoneySource();
    await sheet(t, source, 'Ravi');
    await t.tap(find.byKey(const ValueKey('payback-settle-$samplePaybackSuggested')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('payback-part-sample-1')));
    await t.pumpAndSettle();
    final s = await source.load();
    final ravi = s.people.firstWhere((p) => p.name == 'Ravi');
    expect(ravi.amountMinor, 46000);
    expect(s.txns.firstWhere((x) => x.id == samplePaybackSuggested).payback?.leftMinor, 28400);
    expect(find.text('Applied ₹216 to Swiggy. ₹284 more than owed, kept as money received.'), findsWidgets);
  });

  testWidgets('Splits row: a part paid shows how much of it was paid back', (t) async {
    final s = await SampleMoneySource().load();
    final pvr = s.people.firstWhere((p) => p.name == 'Ravi').payments.firstWhere((x) => x.payment.txnId == 'sample-12');
    expect(
      (pvr.amountMinor, pvr.paidMinor, pvr.openMinor, pvr.settledBy?.creditId),
      (66000, 20000, 46000, samplePaybackPart),
    );
  });

  testWidgets('a part payment can be put aside', (t) async {
    final source = SampleMoneySource();
    await sheet(t, source, 'Ravi');
    await t.tap(find.byKey(const ValueKey('payback-dismiss-$samplePaybackSuggested')));
    await t.pumpAndSettle();
    final ravi = (await source.load()).people.firstWhere((p) => p.name == 'Ravi');
    expect(ravi.suggestions, isEmpty);
    expect(ravi.amountMinor, 67600, reason: 'nothing settled');
  });

  test('preview: editing a split keeps what was paid; a smaller part notes the rest on the payment', () async {
    final source = SampleMoneySource();
    await source.load();
    TxnSplit pvr(int ravi) => TxnSplit(
      totalMinor: 92000,
      method: SplitMethod.amounts,
      yourMinor: 92000 - ravi,
      shares: [SplitShare('Ravi', ravi)],
    );
    await source.saveSplit('sample-12', pvr(50000));
    var s = await source.load();
    var x = s.people.firstWhere((p) => p.name == 'Ravi').payments.firstWhere((p) => p.payment.txnId == 'sample-12');
    expect((x.amountMinor, x.paidMinor), (50000, 20000));
    await source.saveSplit('sample-12', pvr(15000));
    s = await source.load();
    x = s.people.firstWhere((p) => p.name == 'Ravi').payments.firstWhere((p) => p.payment.txnId == 'sample-12');
    expect((x.paidMinor, x.settled), (15000, true));
    final r = (await source.paybacks.log.read(samplePaybackPart))!;
    expect((r.appliedMinor, r.leftMinor), (15000, 5000));
  });

  testWidgets('Activity labels the payment "Paid back"; it stays money received', (t) async {
    final s = await SampleMoneySource().load();
    final paid = s.txns.firstWhere((x) => x.id == samplePaybackSettled);
    expect(paid.credit, isTrue);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: TxnRow(paid)),
      ),
    );
    expect(find.textContaining('Paid back · Zomato'), findsOneWidget);
  });

  testWidgets('Settings → Reminders: auto-settle is on by default and can be turned off', (t) async {
    final prefs = Prefs(MemoryKeyValueStore());
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: ListView(children: [PayToSettingsSection(prefs: prefs)]),
        ),
      ),
    );
    await t.pumpAndSettle();
    final tile = find.byKey(const ValueKey('settings-autosettle'));
    expect(t.widget<SwitchListTile>(tile).value, isTrue);
    await t.tap(tile);
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.autoSettle), isFalse);
    expect(t.widget<SwitchListTile>(tile).value, isFalse);
  });

  test('marks: settled shares by person, suggestions only while they owe', () async {
    final s = await SampleMoneySource().load();
    final asha = s.people.firstWhere((p) => p.name == 'Asha');
    expect(asha.payments.firstWhere((x) => x.payment.txnId == 'sample-11').settledBy?.creditId, samplePaybackSettled);
    final ravi = s.people.firstWhere((p) => p.name == 'Ravi');
    expect([for (final x in ravi.suggestions) x.amountMinor], [50000]);
    expect(PaybackMarks.settledKey('t', 1), 't|1');
  });
}
