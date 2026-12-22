// All payees, UPI ids and amounts in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/quick_labels/quick_labels_page.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_app/preview/sample_snapshot.dart' show samplePersonLike, sampleLabelled;
import 'package:money_app/preview/sample_source.dart';

import 'ask_once_test.dart' show FakePayees;
import 'entry_widgets_test.dart' show FakeEntries;

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  final rapido = QuickLabel('Rapido', Category.transport);
  final uber = QuickLabel('Uber', Category.transport);
  final ride = Txn(
    id: 'txn-ride',
    at: DateTime(2026, 12, 15, 11, 30),
    title: 'Ramesh Kumar',
    payee: 'ramesh.kumar@okexample',
    amountMinor: 14000,
    category: Category.other,
    labelOptions: [uber, rapido],
  );

  Future<void> sheet(WidgetTester t, Txn txn, FakeEntries entries, {FakePayees? payees}) async {
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showTxnSheet(context, txn, entries: entries, payees: payees),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets('the sheet offers the labels (most used first); a tap labels this payment, Undo takes it back', (
    t,
  ) async {
    final entries = FakeEntries();
    await sheet(t, ride, entries);
    expect(find.text('What was it?'), findsOneWidget);
    expect(
      t.getTopLeft(find.byKey(const ValueKey('txn-label-uber'))).dx,
      lessThan(t.getTopLeft(find.byKey(const ValueKey('txn-label-rapido'))).dx),
    );
    await t.tap(find.byKey(const ValueKey('txn-label-rapido')));
    await t.pumpAndSettle();
    expect(entries.labelled, [('txn-ride', 'Rapido')]);
    expect(find.text('Labelled Rapido'), findsOneWidget);
    expect(find.text('Transport'), findsOneWidget, reason: "the label's category shows");
    // The title is the label now; the message's payee is still shown under it.
    expect(find.text('ramesh.kumar@okexample'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('txn-label-undo')));
    await t.pumpAndSettle();
    expect(entries.unlabelled, ['txn-ride']);
    expect(find.text('What was it?'), findsOneWidget);
    // The title and the Name row.
    expect(find.text('Ramesh Kumar'), findsNWidgets(2));
  });

  testWidgets('a labelled payment says so with Undo; a business payment offers nothing', (t) async {
    final entries = FakeEntries();
    final driver = ride.payeeRef;
    await sheet(t, ride.copyWith(labelOptions: const []).labelledAs(TxnLabel('Rapido', payee: driver)), entries);
    expect(find.text('Labelled Rapido'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('txn-label-undo')));
    await t.pumpAndSettle();
    expect(entries.unlabelled, ['txn-ride']);
    expect(find.text('Ramesh Kumar'), findsNWidgets(2), reason: "the payee's own name again (title, Name row)");
  });

  for (final labelHere in [false, true]) {
    testWidgets(
      'a category picked on a labelled payment is for it alone, not every Rapido ride (labelled here: $labelHere)',
      (t) async {
        final entries = FakeEntries();
        final payees = FakePayees();
        final txn = labelHere ? ride : ride.copyWith(labelOptions: const []).labelledAs(const TxnLabel('Rapido'));
        await sheet(t, txn, entries, payees: payees);
        if (labelHere) {
          await t.tap(find.byKey(const ValueKey('txn-label-rapido')));
          await t.pumpAndSettle();
        }
        await t.tap(find.byKey(const ValueKey('txn-category')));
        await t.pumpAndSettle();
        expect(find.text('For this payment.'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('pick-food')));
        await t.pumpAndSettle();
        expect(entries.paymentCategories, [('txn-ride', Category.food)]);
        expect(payees.chosen, isEmpty);
        expect(
          find.text('Category set to Food for this payment.'),
          findsOneWidget,
          reason: 'no "for every payment to Rapido"',
        );
      },
    );
  }

  group('Name, on every payment (tester feedback)', () {
    final unnamed = Txn(
      id: 'txn-atm',
      at: DateTime(2026, 12, 15, 11, 30),
      title: 'Payment',
      amountMinor: 50000,
      category: Category.other,
      named: false,
    );

    testWidgets('a payment with no payee is named for itself alone, said in the sheet with Undo', (t) async {
      final entries = FakeEntries();
      await sheet(t, unnamed, entries, payees: FakePayees());
      final name = find.byKey(const ValueKey('txn-name'));
      expect(find.descendant(of: name, matching: find.text('Payment')), findsOneWidget, reason: 'the name it shows');
      await t.tap(name);
      await t.pumpAndSettle();
      expect(find.text('Only this payment shows this name.'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('rename-text')), 'Rent cash');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('rename-save')));
      await t.pumpAndSettle();
      expect(entries.named, [('txn-atm', 'Rent cash')]);
      expect(find.text('Rent cash'), findsNWidgets(2), reason: 'the title and the Name row');
      expect(find.text('Renamed for this payment only.'), findsOneWidget);
      expect(find.text('Your name for this payment'), findsOneWidget);
      expect(find.byKey(const ValueKey('txn-quick-label')), findsNothing, reason: 'a name is not a label');
      await t.tap(find.byKey(const ValueKey('txn-said-undo')));
      await t.pumpAndSettle();
      expect(find.text('Payment'), findsNWidgets(2));
      expect(find.text('Undone.'), findsOneWidget);
    });

    testWidgets('a labelled payment renames its label, this payment only', (t) async {
      final entries = FakeEntries();
      await sheet(t, ride.copyWith(labelOptions: const []).labelledAs(const TxnLabel('Rapido')), entries, payees: FakePayees());
      await t.tap(find.byKey(const ValueKey('txn-name')));
      await t.pumpAndSettle();
      expect(find.text('Only this payment shows this name.'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('rename-text')), 'Rapido bike');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('rename-save')));
      await t.pumpAndSettle();
      expect(entries.named, [('txn-ride', 'Rapido bike')]);
      expect(find.text('Labelled Rapido bike'), findsOneWidget);
    });
  });

  testWidgets('no card without labels offered or without a source', (t) async {
    await sheet(t, ride.copyWith(labelOptions: const []), FakeEntries());
    expect(find.byKey(const ValueKey('txn-quick-label')), findsNothing);
  });

  testWidgets('Quick labels page: add, edit (Remember), reorder and delete, through Prefs', (t) async {
    phone(t);
    final prefs = Prefs(MemoryKeyValueStore());
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: QuickLabelsPage(prefs: prefs),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Rapido'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('quick-label-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('quick-label-name')), ' Chai  stall ');
    await t.tap(find.byKey(const ValueKey('quick-label-cat-food')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('quick-label-remember')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('quick-label-save')));
    await t.pumpAndSettle();
    expect((await prefs.read(Prefs.quickLabels)).last, QuickLabel('Chai stall', Category.food, remember: true));
    expect(find.text('Food · remembers the UPI ID'), findsOneWidget);

    // A name taken (case aside) cannot be saved.
    await t.tap(find.byKey(const ValueKey('quick-label-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('quick-label-name')), 'uber');
    await t.tap(find.byKey(const ValueKey('quick-label-cat-food')));
    await t.pumpAndSettle();
    expect(find.text('There is a label with that name.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('quick-label-save'))).onPressed, isNull);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();

    // Edit Ola into Auto.
    await t.tap(find.text('Ola'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('quick-label-name')), 'Auto');
    await t.tap(find.byKey(const ValueKey('quick-label-save')));
    await t.pumpAndSettle();
    expect([for (final l in await prefs.read(Prefs.quickLabels)) l.name], ['Rapido', 'Uber', 'Auto', 'Chai stall']);

    // Drag Chai stall to the top.
    final handle = find.descendant(
      of: find.byKey(const ValueKey('quick-label-chai stall')),
      matching: find.byIcon(Icons.drag_handle),
    );
    final drag = await t.startGesture(t.getCenter(handle));
    await t.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await drag.moveBy(const Offset(0, -30));
      await t.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await t.pumpAndSettle();
    expect([for (final l in await prefs.read(Prefs.quickLabels)) l.name], ['Chai stall', 'Rapido', 'Uber', 'Auto']);

    // Delete Uber.
    await t.tap(find.text('Uber'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('quick-label-delete')));
    await t.pumpAndSettle();
    expect([for (final l in await prefs.read(Prefs.quickLabels)) l.name], ['Chai stall', 'Rapido', 'Auto']);
  });

  testWidgets('preview: the sample person-like payment offers labels; labelling it moves it to Transport', (t) async {
    phone(t);
    final source = SampleMoneySource(SampleState.data, Prefs(MemoryKeyValueStore()));
    final s = await source.load();
    final person = s.txns.firstWhere((x) => x.id == samplePersonLike);
    expect(person.labelOptions.map((l) => l.name), ['Rapido', 'Uber', 'Ola']);
    final labelled = s.txns.firstWhere((x) => x.id == sampleLabelled);
    expect((labelled.title, labelled.category), ('Auto', Category.transport));
    final undo = await source.labelPayment(person, rapido);
    final after = (await source.load()).txns.firstWhere((x) => x.id == samplePersonLike);
    expect((after.title, after.category, after.payeeRef?.key), ('Rapido', Category.transport, 'rapido'));
    await undo();
    expect((await source.load()).txns.firstWhere((x) => x.id == samplePersonLike).title, 'Ramesh Kumar');
    // The preview app still builds with them.
    await t.pumpWidget(const PreviewApp());
    await t.pumpAndSettle();
  });
}
