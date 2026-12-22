// All payees, messages and amounts in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/txn_sheet.dart';

import 'ask_once_test.dart' show FakePayees;
import 'entry_widgets_test.dart' show FakeEntries;
import 'whats_off_test.dart' show Decisions, Details;

/// "Which payments?" after a change (tester feedback wave 2): only this
/// payment, all with its payee, or this and new ones.
void main() {
  Txn pay(String id, int day, {Category category = Category.shopping, bool chosen = false, TxnLabel? label}) {
    final t = Txn(
      id: id,
      at: DateTime(2026, 12, day, 10),
      title: 'Testmart',
      payee: 'TESTMART',
      amountMinor: 125000,
      category: category,
      categoryChosen: chosen,
      account: 'Test Bank ••4321',
      source: TxnSource.ai,
    );
    return label == null ? t : t.labelledAs(label);
  }

  final now = pay('txn:3', 3);
  final earlier = pay('txn:1', 1);
  final gift = pay('txn:2', 2, category: Category.gifts, chosen: true);
  final payee = now.payeeRef!;

  Future<void> open(WidgetTester t, FakeEntries entries, FakePayees payees, {Txn? txn, bool details = false}) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showTxnSheet(
                context,
                txn ?? now,
                entries: entries,
                payees: payees,
                payments: [now, earlier, gift],
                details: details ? Details() : null,
                decisions: details ? Decisions() : null,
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

  Future<void> pickCategory(WidgetTester t, String scope) async {
    await t.tap(find.byKey(const ValueKey('txn-category')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('pick-food')));
    await t.pumpAndSettle();
    expect(find.text('Category: Food'), findsOneWidget);
    await t.tap(find.byKey(ValueKey('scope-$scope')));
    await t.pumpAndSettle();
  }

  group('category', () {
    testWidgets('only this payment: its own choice, the payee untouched', (t) async {
      final (entries, payees) = (FakeEntries(), FakePayees());
      await open(t, entries, payees);
      await pickCategory(t, 'thisOne');
      expect(entries.paymentCategoryBatches, [
        {'txn:3': Category.food},
      ]);
      expect(payees.chosen, isEmpty);
      expect(find.text('Category set to Food for this payment.'), findsOneWidget);
    });

    testWidgets('all: the payee, and earlier own choices go (Gifts stays)', (t) async {
      final (entries, payees) = (FakeEntries(), FakePayees());
      await open(t, entries, payees);
      await pickCategory(t, 'all');
      expect(payees.chosen, [(payee, Category.food)]);
      expect(entries.paymentCategoryBatches, isEmpty, reason: 'no own choice but the gift, which stays');
      expect(find.text('Category set to Food for every payment to Testmart.'), findsOneWidget);
    });

    testWidgets('this and new ones: earlier payments keep what they show', (t) async {
      final (entries, payees) = (FakeEntries(), FakePayees());
      await open(t, entries, payees);
      await pickCategory(t, 'future');
      expect(entries.paymentCategoryBatches, [
        {'txn:1': Category.shopping},
      ], reason: 'the gift is already its own');
      expect(payees.chosen, [(payee, Category.food)]);
      expect(find.text('Category set to Food for this and new payments to Testmart.'), findsOneWidget);
    });

    testWidgets('closing "Which payments?" changes nothing', (t) async {
      final (entries, payees) = (FakeEntries(), FakePayees());
      await open(t, entries, payees);
      await t.tap(find.byKey(const ValueKey('txn-category')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pick-food')));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(200, 40));
      await t.pumpAndSettle();
      expect(entries.paymentCategoryBatches, isEmpty);
      expect(payees.chosen, isEmpty);
    });
  });

  group('name', () {
    Future<void> rename(WidgetTester t, String scope) async {
      await t.tap(find.byKey(const ValueKey('txn-name')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('rename-text')), 'Test Mart Daily');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('rename-save')));
      await t.pumpAndSettle();
      expect(find.text('Name: Test Mart Daily'), findsOneWidget);
      await t.tap(find.byKey(ValueKey('scope-$scope')));
      await t.pumpAndSettle();
    }

    testWidgets('only this payment: named alone, the payee keeps its name', (t) async {
      final (entries, payees) = (FakeEntries(), FakePayees());
      await open(t, entries, payees);
      await rename(t, 'thisOne');
      expect(entries.named, [('txn:3', 'Test Mart Daily')]);
      expect(payees.renamed, isEmpty);
      expect(find.text('Renamed for this payment only.'), findsOneWidget);
    });

    testWidgets('this and new ones: earlier payments keep the name they show', (t) async {
      final (entries, payees) = (FakeEntries(), FakePayees());
      await open(t, entries, payees);
      await rename(t, 'future');
      expect(entries.named, [('txn:1', 'Testmart'), ('txn:2', 'Testmart')]);
      expect(payees.renamed, [(payee, 'Test Mart Daily')]);
      expect(find.text('Renamed for this and new payments to them.'), findsOneWidget);
    });

    testWidgets('all: names given to single payments go', (t) async {
      final (entries, payees) = (FakeEntries(), FakePayees());
      final alone = pay('txn:1', 1, label: const TxnLabel('Corner shop', nameOnly: true));
      expect(alone.payeeRef, payee, reason: 'a name given alone keeps the payee');
      await open(t, entries, payees);
      await rename(t, 'all');
      expect(payees.renamed, [(payee, 'Test Mart Daily')]);
      expect(find.text('Renamed for every payment to them.'), findsOneWidget);
    });
  });

  testWidgets('not a payment, for all their payments: the payee is hidden', (t) async {
    final (entries, payees) = (FakeEntries(), FakePayees());
    await open(t, entries, payees, details: true);
    final list = find.descendant(of: find.byKey(const ValueKey('txn-sheet-list')), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.byKey(const ValueKey('txn-whats-off')), 200, scrollable: list);
    await t.drag(list, const Offset(0, -300));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('txn-whats-off')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('off-notPayment')));
    await t.pumpAndSettle();
    expect(find.text('Not a payment'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('scope-all')));
    await t.pumpAndSettle();
    expect(payees.hidden, [(payee, true, true)]);
    expect(find.text('Hidden: every payment to Testmart.'), findsOneWidget);
  });

  test('a payee hidden from a day on hides its payments from then', () {
    final from = DateTime(2026, 12, 2);
    final c = PayeeChoices(hiddenFrom: from);
    expect(c.hides(DateTime(2026, 12, 1)), isFalse);
    expect(c.hides(from), isTrue);
    expect(const PayeeChoices(hiddenAll: true).hides(DateTime(2020)), isTrue);
    expect(PayeeChoices.none.hidden, isFalse);
  });
}
