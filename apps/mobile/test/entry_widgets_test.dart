// All payments, payees and notes in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/groups.dart' show Groups;
import 'package:money_app/app/paybacks.dart';
import 'package:money_app/app/entry_actions.dart';
import 'package:money_app/app/review_actions.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/payee_memory.dart' show Undo;
import 'package:money_app/app/people.dart';
import 'package:money_app/app/prefs.dart' show QuickLabel;
import 'package:money_app/app/split_actions.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/txn_row.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/entry/entry_sheet.dart';
import 'package:money_app/features/review/review_page.dart';
import 'package:money_app/features/splits/split_editor.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_app/preview/sample_source.dart';

class FakeEntries implements EntryActions {
  final added = <EntryInput>[];
  var inReview = false;

  @override
  Future<EntrySaved> addEntry(EntryInput input) async {
    added.add(input);
    return EntrySaved('manual:${added.length}', inReview: inReview);
  }

  @override
  Future<EntrySaved> editEntry(String entryId, EntryInput input) async => EntrySaved(entryId);

  final notSame = <String>[];
  final same = <(String, String, List<String>)>[];

  @override
  Future<List<String>> notSamePayment(String entryId) async {
    notSame.add(entryId);
    return const ['sms:7'];
  }

  @override
  Future<void> samePayment(String entryId, String txnId, {List<String> restore = const []}) async =>
      same.add((entryId, txnId, restore));

  @override
  Future<void> deleteEntry(String entryId) async {}

  @override
  Future<void> restoreEntry(String entryId) async {}

  @override
  Future<void> choosePaymentCategory(String txnId, Category? category) async =>
      paymentCategories.add((txnId, category));
  final paymentCategories = <(String, Category?)>[];

  /// Notes set (F5), in order: (txn id, note).
  final notes = <(String, String?)>[];

  @override
  Future<void> setPaymentNote(String txnId, String? note, {bool restoring = false}) async {
    notes.add((txnId, note));
    if (restoring) restored.add((txnId, note));
  }

  /// Notes put back by Undo (F5 R1).
  final restored = <(String, String?)>[];

  final labelled = <(String?, String)>[];
  final unlabelled = <String?>[];

  @override
  Future<Undo> labelPayment(Txn txn, QuickLabel label) async {
    labelled.add((txn.id, label.name));
    return () async => unlabelled.add(txn.id);
  }

  @override
  Future<void> unlabelPayment(Txn txn) async => unlabelled.add(txn.id);

  final named = <(String?, String?)>[];
  @override
  Future<Undo> namePayments(List<(Txn, String?)> names) async {
    named.addAll([for (final (t, n) in names) (t.id, n)]);
    return () async {};
  }

  final paymentCategoryBatches = <Map<String, Category?>>[];
  @override
  Future<Undo> choosePaymentCategories(Map<String, Category?> choices) async {
    paymentCategoryBatches.add(choices);
    return () async {};
  }
}

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  Future<void> preview(WidgetTester t, {SampleState state = SampleState.data}) async {
    phone(t);
    await t.pumpWidget(PreviewApp(state: state));
    await t.pumpAndSettle();
  }

  Future<void> tab(WidgetTester t, String name) async {
    await t.tap(find.descendant(of: find.byType(FrostedNavBar), matching: find.text(name)));
    await t.pumpAndSettle();
  }

  Future<void> keys(WidgetTester t, String digits) async {
    for (final k in digits.split('')) {
      await t.tap(find.byKey(ValueKey('key-${k == '<' ? 'back' : k}')));
      await t.pump();
    }
  }

  /// Lets the snackbar go.
  Future<void> settle(WidgetTester t) async {
    await t.pump(const Duration(seconds: 7));
    await t.pumpAndSettle();
  }

  Finder row(String title) => find.widgetWithText(TxnRow, title);

  /// Scrolls a chip into view in its row and taps it.
  Future<void> chip(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey(key)));
    await t.pump();
  }

  testWidgets('quick cash expense: "+", the amount, Save; listed under Today and counted', (t) async {
    await preview(t);
    await tab(t, 'Activity');
    await t.tap(find.byKey(const ValueKey('add-payment')));
    await t.pumpAndSettle();
    expect(find.text('Add payment'), findsOneWidget);
    // Save is off until there is an amount.
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('entry-save'))).onPressed, isNull);
    await keys(t, '2509<0.5');
    expect(find.text('₹2,500.5'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('entry-save')));
    await t.pumpAndSettle();
    expect(find.text('Payment added.'), findsOneWidget);
    // No payee: "Payment", paid in cash (the default account).
    final added = row('Payment');
    expect(added, findsOneWidget);
    expect(find.descendant(of: added, matching: find.textContaining('Cash')), findsOneWidget);
    expect(find.descendant(of: added, matching: find.text('₹2,500.50')), findsOneWidget);

    // Undo from the snackbar removes it again.
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(row('Payment'), findsNothing);
  });

  testWidgets('received, with a payee, a category and a note', (t) async {
    await preview(t);
    await t.tap(find.byKey(const ValueKey('add-payment')));
    await t.pumpAndSettle();
    await keys(t, '1200');
    await t.tap(find.text('Received'));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'Neighbour');
    await t.enterText(find.byKey(const ValueKey('entry-note')), 'Paid back for groceries');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    // The keypad is back once no text field has focus.
    expect(find.byKey(const ValueKey('key-1')), findsOneWidget);
    await chip(t, 'entry-account-acct:sample:2539');
    await t.tap(find.byKey(const ValueKey('entry-save')));
    await t.pumpAndSettle();
    await tab(t, 'Activity');
    final added = row('Neighbour');
    expect(added, findsOneWidget);
    expect(find.descendant(of: added, matching: find.text('+₹1,200.00')), findsOneWidget);
    await t.tap(added);
    await t.pumpAndSettle();
    expect(find.text('Paid back for groceries'), findsWidgets);
    expect(find.text('A/c ••2539'), findsOneWidget);
    expect(find.descendant(of: find.byType(TxnSheet), matching: find.text('Received')), findsOneWidget);
  });

  testWidgets('edit a payment entered by hand from its sheet', (t) async {
    await preview(t);
    await tab(t, 'Activity');
    await t.tap(row('Chai stall'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('txn-edit')));
    await t.pumpAndSettle();
    expect(find.text('Edit payment'), findsOneWidget);
    expect(find.text('₹40'), findsOneWidget);
    await keys(t, '<<60');
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'Tea corner');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('entry-save')));
    await t.pumpAndSettle();
    expect(find.text('Payment updated.'), findsOneWidget);
    expect(row('Chai stall'), findsNothing);
    expect(find.descendant(of: row('Tea corner'), matching: find.text('₹60.00')), findsOneWidget);
  });

  testWidgets('delete a payment entered by hand, then Undo', (t) async {
    await preview(t);
    await tab(t, 'Activity');
    await t.tap(row('Chai stall'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('txn-delete')));
    await t.pumpAndSettle();
    expect(find.text('Payment deleted.'), findsOneWidget);
    expect(row('Chai stall'), findsNothing);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(row('Chai stall'), findsOneWidget);
  });

  testWidgets('a payment read from a message has no Edit; its Delete asks why', (t) async {
    await preview(t);
    await tab(t, 'Activity');
    await t.tap(row('Rapido'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('txn-category')), findsOneWidget);
    await scrollSheetTo(t, find.byKey(const ValueKey('txn-delete')));
    expect(find.byKey(const ValueKey('txn-edit')), findsNothing);
    await t.tap(find.byKey(const ValueKey('txn-delete')));
    await t.pumpAndSettle();
    expect(find.text('Why delete it?'), findsOneWidget);
  });

  testWidgets("change a category: remembered for the payee, Undo, and the app's pick again", (t) async {
    await preview(t);
    await tab(t, 'Activity');
    Icon badge(String title) => t.widget<Icon>(
      find.descendant(
        of: find.descendant(of: row(title).first, matching: find.byType(CategoryBadge)),
        matching: find.byType(Icon),
      ),
    );
    expect(badge('Swiggy').icon, Category.food.icon);
    await t.tap(row('Swiggy'));
    await t.pumpAndSettle();
    await tapInSheet(t, const ValueKey('txn-category'));
    await t.pumpAndSettle();
    expect(find.text('Next, pick which payments. Gifts: this payment only.'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('pick-groceries')));
    await t.pumpAndSettle();
    expect(find.text('Which payments?'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('scope-all')));
    await t.pumpAndSettle();
    expect(find.text('Category set to Groceries for every payment to Swiggy.'), findsOneWidget);
    expect(find.text('Your choice'), findsOneWidget);
    await t.tapAt(const Offset(200, 40)); // close the sheet
    await t.pumpAndSettle();
    expect(badge('Swiggy').icon, Category.groceries.icon);
    await settle(t);

    // A new payment to the same payee starts with the payee's category.
    await t.tap(find.byKey(const ValueKey('add-payment')));
    await t.pumpAndSettle();
    await keys(t, '300');
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'Swiggy');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(t.widget<ChoiceChip>(find.byKey(const ValueKey('entry-category-groceries'))).selected, isTrue);
    await t.tap(find.byKey(const ValueKey('entry-save')));
    await t.pumpAndSettle();
    await settle(t);
    expect(find.descendant(of: row('Swiggy'), matching: find.byIcon(Category.groceries.icon)), findsNWidgets(2));

    // The app's pick again.
    await t.tap(row('Swiggy').last);
    await t.pumpAndSettle();
    await tapInSheet(t, const ValueKey('txn-category'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pick-auto')));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(200, 40));
    await t.pumpAndSettle();
    expect(badge('Swiggy').icon, Category.food.icon);
  });

  testWidgets('Gifts is for this payment only, not its payee', (t) async {
    await preview(t);
    await tab(t, 'Activity');
    await t.tap(row('Swiggy'));
    await t.pumpAndSettle();
    await tapInSheet(t, const ValueKey('txn-category'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('pick-gifts')));
    await t.tap(find.byKey(const ValueKey('pick-gifts')));
    await t.pumpAndSettle();
    expect(find.text('Category set to Gifts for this payment.'), findsOneWidget, reason: 'not "for every payment to Swiggy"');
    await t.tapAt(const Offset(200, 40)); // close the sheet
    await t.pumpAndSettle();
    await settle(t);
    expect(find.descendant(of: row('Swiggy'), matching: find.byIcon(Category.gifts.icon)), findsOneWidget);

    // A new payment to the same payee keeps the payee's category.
    await t.tap(find.byKey(const ValueKey('add-payment')));
    await t.pumpAndSettle();
    await keys(t, '300');
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'Swiggy');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(t.widget<ChoiceChip>(find.byKey(const ValueKey('entry-category-food'))).selected, isTrue);
  });

  testWidgets("rename a payee from a payment's sheet, then Undo", (t) async {
    await preview(t);
    await tab(t, 'Activity');
    await t.tap(row('Swiggy'));
    await t.pumpAndSettle();
    await tapInSheet(t, const ValueKey('txn-name'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('rename-save'))).onPressed, isNull, reason: 'nothing changed yet');
    await t.enterText(find.byKey(const ValueKey('rename-text')), '  Late dinners ');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('rename-save')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('scope-all')));
    await t.pumpAndSettle();
    // Said in the sheet, under the rows, with Undo; the row shows the name.
    expect(find.text('Renamed for every payment to them.'), findsOneWidget);
    expect(find.text('Your name for every payment to them'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('txn-name')), matching: find.text('Late dinners')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('txn-said-undo')));
    await t.pumpAndSettle();
    expect(find.text('Undone.'), findsOneWidget);
    await t.tapAt(const Offset(200, 40)); // close the sheet
    await t.pumpAndSettle();
    await settle(t);
    expect(row('Swiggy'), findsOneWidget);
    expect(row('Late dinners'), findsNothing);

    // Named again: the list shows the name.
    await t.tap(row('Swiggy'));
    await t.pumpAndSettle();
    await tapInSheet(t, const ValueKey('txn-name'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('rename-text')), 'Late dinners');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('rename-save')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('scope-all')));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(200, 40));
    await t.pumpAndSettle();
    await settle(t);
    expect(row('Late dinners'), findsOneWidget);
    expect(row('Swiggy'), findsNothing);

    // And back to the app's name.
    await t.tap(row('Late dinners'));
    await t.pumpAndSettle();
    await tapInSheet(t, const ValueKey('txn-name'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('rename-reset')));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(200, 40));
    await t.pumpAndSettle();
    await settle(t);
    expect(row('Swiggy'), findsOneWidget);
  });

  testWidgets('a category picked in the add sheet is sent only when changed', (t) async {
    phone(t);
    final fake = FakeEntries();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showEntrySheet(
                context,
                actions: fake,
                accounts: const [AccountChoice('acct:cash', 'Cash')],
                now: () => DateTime(2026, 12, 3, 9),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    Future<void> add(String payee, {String? pick}) async {
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await keys(t, '99');
      await t.enterText(find.byKey(const ValueKey('entry-payee')), payee);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      if (pick != null) await chip(t, 'entry-category-$pick');
      await t.tap(find.byKey(const ValueKey('entry-save')));
      await t.pumpAndSettle();
      await settle(t);
    }

    await add('Zomato');
    await add('Zomato', pick: 'food');
    await add('Zomato', pick: 'bills');
    expect(fake.added.map((i) => i.category), [null, null, Category.bills]);
    expect(fake.added.first.accountId, 'acct:cash');
    expect(fake.added.first.at, DateTime(2026, 12, 3, 9));
    expect(fake.added.first.amountMinor, 9900);

    fake.inReview = true;
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await keys(t, '5');
    await t.tap(find.byKey(const ValueKey('entry-save')));
    await t.pumpAndSettle();
    expect(fake.added, hasLength(4));
    expect(find.textContaining('settle it on Review'), findsOneWidget);
  });

  testWidgets('no "+" when there is no ledger (core build)', (t) async {
    await preview(t, state: SampleState.unavailable);
    expect(find.text('No ledger in this build'), findsOneWidget);
    expect(find.byKey(const ValueKey('add-payment')), findsNothing);
  });

  testWidgets('the split editor: a person just added is not called out at ₹0 until their amount is typed', (t) async {
    phone(t);
    final txn = Txn(id: 't1', at: DateTime(2026, 12, 3), title: 'Dinner', amountMinor: 90000, category: Category.food);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSplitEditor(context, txn, actions: _NoSplits()),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Amounts'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Asha');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    const message = 'Everyone needs a part above ₹0; remove them instead.';
    expect(find.text(message), findsNothing);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save split')).onPressed, isNull);
    await t.enterText(find.byKey(const ValueKey('amount-Asha')), '0');
    await t.pump();
    expect(find.text(message), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('amount-Asha')), '300');
    await t.pump();
    expect(find.text(message), findsNothing);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save split')).onPressed, isNotNull);
  });

  testWidgets('the sheet of a payment entered by hand says so', (t) async {
    phone(t);
    final txn = Txn(
      id: 'txn:1',
      at: DateTime(2026, 12, 3, 9),
      title: 'Chai stall',
      amountMinor: 4000,
      category: Category.food,
      source: TxnSource.manual,
      verified: false,
      account: 'Cash',
      entry: const TxnEntry(id: 'manual:1', payee: 'Chai stall', accountId: 'acct:cash'),
      note: 'Two teas',
    );
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTxnSheet(context, txn, entries: FakeEntries()),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Entered by you'), findsOneWidget);
    expect(find.text('Two teas'), findsOneWidget);
    expect(find.text('Cash'), findsOneWidget);
    expect(find.byKey(const ValueKey('txn-edit')), findsOneWidget);
  });

  Widget opener(Widget Function(BuildContext) open, {Brightness b = Brightness.dark}) => MaterialApp(
    theme: buildTheme(b),
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(onPressed: () => open(context), child: const Text('open')),
      ),
    ),
  );

  for (final b in Brightness.values) {
    testWidgets('the selected segment stands out ($b), like a selected chip', (t) async {
      phone(t);
      await t.pumpWidget(
        opener((context) {
          showEntrySheet(context, actions: FakeEntries(), now: () => DateTime(2026, 12, 3, 9));
          return const SizedBox();
        }, b: b),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      Color? fill(String label) {
        final m = t.widget<Material>(find.ancestor(of: find.text(label), matching: find.byType(Material)).first);
        return m.color;
      }

      Color? ink(String label) =>
          t.widget<RichText>(find.descendant(of: find.text(label), matching: find.byType(RichText))).text.style?.color;
      final c = AppColors.of(t.element(find.text('Spent')));
      // The action colour with its text colour (forest in light, pear in dark).
      expect(fill('Spent'), c.accent);
      expect(ink('Spent'), c.onAccent);
      expect(fill('Received'), isNot(c.accent));
      expect(ink('Received'), c.text);
      await t.tap(find.text('Received'));
      await t.pumpAndSettle();
      expect(fill('Received'), c.accent);
      expect(fill('Spent'), isNot(c.accent));
    });
  }

  testWidgets('the date starts at Track-from and ends today; a later time today becomes now', (t) async {
    phone(t);
    await t.pumpWidget(
      opener((context) {
        showEntrySheet(
          context,
          actions: FakeEntries(),
          trackedFrom: DateTime(2026, 12),
          now: () => DateTime(2026, 12, 3, 9),
        );
        return const SizedBox();
      }),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('entry-when')));
    await t.tap(find.byKey(const ValueKey('entry-when')));
    await t.pumpAndSettle();
    final picker = t.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    expect(picker.firstDate, DateTime(2026, 12));
    expect(picker.lastDate, DateTime(2026, 12, 3));
    final now = DateTime(2026, 12, 3, 9);
    expect(clampEntryTime(DateTime(2026, 12, 3, 22), now: now), now);
    expect(clampEntryTime(DateTime(2026, 12, 2, 22), now: now), DateTime(2026, 12, 2, 22));
  });

  testWidgets('"Not the same payment" on a merged payment, with Undo', (t) async {
    phone(t);
    final fake = FakeEntries();
    final txn = Txn(
      id: 'txn:4',
      at: DateTime(2026, 12, 3, 9),
      title: 'Bakery',
      amountMinor: 12300,
      category: Category.food,
      source: TxnSource.rule,
      entry: const TxnEntry(id: 'manual:2', payee: 'Bakery'),
    );
    await t.pumpWidget(
      opener((context) {
        showTxnSheet(context, txn, entries: fake);
        return const SizedBox();
      }),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('txn-edit')), findsNothing);
    await t.ensureVisible(find.byKey(const ValueKey('txn-not-same')));
    await t.tap(find.byKey(const ValueKey('txn-not-same')));
    await t.pumpAndSettle();
    expect(fake.notSame, ['manual:2']);
    expect(find.text('Kept as two payments.'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(fake.same, [
      ('manual:2', 'txn:4', const ['sms:7']),
    ]);
  });

  testWidgets('a message that may be a payment added by hand: Same, or Not the same', (t) async {
    phone(t);
    final settled = <Settlement>[];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ReviewPage(
            items: [
              ReviewItem(
                id: 'sms:3',
                kind: ReviewKind.check,
                title: 'Is this the payment you added by hand?',
                detail: 'Bakery.',
                amountMinor: 12300,
                maybeByHand: true,
                candidates: [
                  ReviewCandidate(txnId: 'txn:4', title: 'Bakery', at: DateTime(2026, 12, 3, 9), amountMinor: 12300),
                ],
              ),
            ],
            actions: _Settle(settled),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('The payment you added:'), findsOneWidget);
    expect(find.text("It's a payment"), findsNothing);
    await t.tap(find.text('Not the same'));
    await t.pumpAndSettle();
    expect(settled.single.kind, SettleKind.payment);
  });

  testWidgets('the split editor: parts above the payment are said even while a person is untyped', (t) async {
    phone(t);
    final txn = Txn(id: 't1', at: DateTime(2026, 12, 3), title: 'Dinner', amountMinor: 90000, category: Category.food);
    await t.pumpWidget(
      opener((context) {
        showSplitEditor(context, txn, actions: _NoSplits());
        return const SizedBox();
      }),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Amounts'));
    await t.pumpAndSettle();
    for (final name in ['Asha', 'Ravi']) {
      await t.enterText(find.byType(TextField).first, name);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
    }
    await t.enterText(find.byKey(const ValueKey('amount-Asha')), '1000');
    await t.pump();
    expect(find.textContaining('more than the payment'), findsOneWidget);
  });
}

class _NoSplits implements SplitActions {
  @override
  People? get people => null;
  @override
  Paybacks? get paybacks => null;

  @override
  Groups? get groups => null;

  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async {}
  @override
  Future<void> deleteSplit(String txnId) async {}
  @override
  Future<void> settleShare(String txnId, String person, {required bool settled, int? personId}) async {}

  @override
  Future<ShareChange> payShare(String txnId, String person, int deltaMinor, {int? personId, int? expectedPaid, DateTime? at}) async =>
      throw StateError('no such share');
}

class _Settle implements ReviewActions {
  _Settle(this.settled);
  final List<Settlement> settled;
  @override
  Future<void> settle(String messageId, Settlement settlement) async => settled.add(settlement);
  @override
  Future<void> undo(String messageId) async {}
}

/// Scrolls the payment sheet's lazy list until [f] is built and on screen.
Future<void> scrollSheetTo(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(
    f,
    200,
    scrollable: find.descendant(of: find.byType(TxnSheet), matching: find.byType(Scrollable)).first,
  );
  await t.pumpAndSettle();
}

/// Taps the sheet's row [key], scrolled into view first (the message card
/// sits above the rows).
Future<void> tapInSheet(WidgetTester t, Key key) async {
  await scrollSheetTo(t, find.byKey(key));
  await t.tap(find.byKey(key));
}
