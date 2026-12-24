// All payments and names in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/controls.dart';
import 'package:money_app/app/groups.dart' show Groups;
import 'package:money_app/app/paybacks.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/people.dart';
import 'package:money_app/app/split_actions.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/activity/txn_row.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/splits/splits_page.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_app/preview/sample_source.dart';

class FakeSplits implements SplitActions {
  @override
  People? get people => null;
  @override
  Paybacks? get paybacks => null;

  @override
  Groups? get groups => null;

  final saved = <(String, TxnSplit)>[];
  final deleted = <String>[];
  final settled = <(String, String, bool)>[];

  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async => saved.add((txnId, split));

  @override
  Future<void> deleteSplit(String txnId) async => deleted.add(txnId);

  @override
  Future<void> settleShare(String txnId, String person, {required bool settled, int? personId}) async =>
      this.settled.add((txnId, person, settled));

  final paid = <(String, String, int, int?)>[];

  @override
  Future<ShareChange> payShare(
    String txnId,
    String person,
    int deltaMinor, {
    int? personId,
    int? expectedPaid,
    DateTime? at,
  }) async {
    paid.add((txnId, person, deltaMinor, expectedPaid));
    return ShareChange(appliedMinor: deltaMinor, paidMinor: 0, amountMinor: 30000);
  }
}

final dinner = Txn(
  id: 'txn-1',
  at: DateTime(2026, 12, 3, 20),
  title: 'Dinner Place',
  amountMinor: 90001,
  category: Category.food,
);

const _split = TxnSplit(
  totalMinor: 90001,
  method: SplitMethod.equal,
  yourMinor: 30001,
  shares: [SplitShare('Asha', 30000), SplitShare('Ravi', 30000, settled: true)],
);

void main() {
  late FakeSplits splits;
  setUp(() => splits = FakeSplits());

  Future<void> host(WidgetTester t, Widget Function(BuildContext) child) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: Builder(builder: child)),
      ),
    );
  }

  /// Taps [name]'s row on the Spaces tab: their sheet, with their splits.
  Future<void> openPerson(WidgetTester t, String name) async {
    await t.tap(find.byKey(ValueKey('person-row-$name')));
    await t.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester t, Txn txn, {List<String> known = const []}) async {
    await host(
      t,
      (context) => TextButton(
        onPressed: () => showTxnSheet(context, txn, splits: splits, knownPeople: known),
        child: const Text('open'),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets('split from the sheet: add by name and from remembered people, equal, remainder paisa yours', (t) async {
    await openSheet(t, dinner, known: const ['Ravi', 'Meera']);
    await t.tap(find.text('Split this payment'));
    await t.pumpAndSettle();
    expect(find.text('Split payment'), findsOneWidget);
    // Nobody yet: Save is off.
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save split')).onPressed, isNull);

    await t.enterText(find.byType(TextField).first, '  Asha ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ActionChip, 'Ravi'));
    await t.pumpAndSettle();
    // Remembered names already added are not suggested again.
    expect(find.widgetWithText(ActionChip, 'Ravi'), findsNothing);
    expect(find.widgetWithText(ActionChip, 'Meera'), findsOneWidget);
    expect(find.text('₹300.01'), findsOneWidget, reason: 'your part');
    expect(find.text('₹300.00'), findsNWidgets(2));

    await t.tap(find.text('Save split'));
    await t.pumpAndSettle();
    final (id, s) = splits.saved.single;
    expect(id, 'txn-1');
    expect(s.method, SplitMethod.equal);
    expect(s.totalMinor, 90001);
    expect(s.yourMinor, 30001);
    expect([for (final x in s.shares) (x.name, x.amountMinor)], [('Asha', 30000), ('Ravi', 30000)]);
    // The editor and the sheet close; the screens reload from the source.
    expect(find.text('Split payment'), findsNothing);
    expect(find.text('Split saved.'), findsOneWidget);
  });

  testWidgets('edit a split by amounts: yours is the rest; too much is refused', (t) async {
    await openSheet(t, dinner.withSplit(_split));
    // The sheet shows the split, settled shares marked.
    expect(find.text('Settled'), findsOneWidget);
    expect(find.text('Owes you'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Edit'));
    await t.pumpAndSettle();
    expect(find.text('Edit split'), findsOneWidget);

    await t.tap(find.text('Amounts'));
    await t.pumpAndSettle();
    // Prefilled from the equal split.
    expect(find.widgetWithText(TextField, '300'), findsNWidgets(2));
    await t.enterText(find.byKey(const ValueKey('amount-Asha')), '600');
    await t.enterText(find.byKey(const ValueKey('amount-Ravi')), '400');
    await t.pump();
    expect(find.text('₹99.99 more than the payment.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save split')).onPressed, isNull);

    await t.enterText(find.byKey(const ValueKey('amount-Ravi')), '250.5');
    await t.pump();
    expect(find.text('₹49.51'), findsOneWidget, reason: 'your part: 900.01 - 600 - 250.50');
    await t.tap(find.text('Save split'));
    await t.pumpAndSettle();
    final s = splits.saved.single.$2;
    expect(s.method, SplitMethod.amounts);
    expect(s.yourMinor, 4951);
    expect([for (final x in s.shares) x.amountMinor], [60000, 25050]);
  });

  testWidgets('a huge amount, a zero part: explained, never thrown; typed amounts survive a method switch', (t) async {
    await openSheet(t, dinner.withSplit(_split));
    await t.tap(find.widgetWithText(TextButton, 'Edit'));
    await t.pumpAndSettle();
    await t.tap(find.text('Amounts'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('amount-Asha')), '99999999999999');
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('That amount is too large.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save split')).onPressed, isNull);

    await t.enterText(find.byKey(const ValueKey('amount-Asha')), '');
    await t.pump();
    expect(find.text('Everyone needs a part above ₹0; remove them instead.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save split')).onPressed, isNull);

    await t.enterText(find.byKey(const ValueKey('amount-Asha')), '123');
    await t.tap(find.text('Shares'));
    await t.pumpAndSettle();
    await t.tap(find.text('Amounts'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, '123'), findsOneWidget);
  });

  testWidgets('shares: more shares for you; remove a person', (t) async {
    await openSheet(t, dinner.withSplit(_split));
    await t.tap(find.widgetWithText(TextButton, 'Edit'));
    await t.pumpAndSettle();
    await t.tap(find.text('Shares'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More your shares'));
    await t.tap(find.byTooltip('Remove Ravi'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save split'));
    await t.pumpAndSettle();
    final s = splits.saved.single.$2;
    expect(s.method, SplitMethod.shares);
    expect(s.yourWeight, 2);
    // 900.01 by 2:1: Asha floor(300.003) = 300.00, you the rest.
    expect(s.yourMinor, 60001);
    expect([for (final x in s.shares) '${x.name} ${x.amountMinor} ${x.weight}'], ['Asha 30000 1']);
  });

  testWidgets('delete a split from the sheet, after confirming', (t) async {
    await openSheet(t, dinner.withSplit(_split));
    await t.tap(find.widgetWithText(TextButton, 'Edit'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete split'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(splits.deleted, isEmpty);
    await t.tap(find.text('Delete split'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Delete'));
    await t.pumpAndSettle();
    expect(splits.deleted, ['txn-1']);
    expect(find.text('Split deleted.'), findsOneWidget);
  });

  testWidgets('Activity: long press opens the split editor; the Split filter shows split payments only', (t) async {
    final cab = Txn(
      id: 'txn-2',
      at: DateTime(2026, 12, 3, 9),
      title: 'Cab Co',
      amountMinor: 20000,
      category: Category.transport,
    );
    await host(
      t,
      (_) => TransactionsPage(
        txns: [dinner.withSplit(_split), cab],
        now: DateTime(2026, 12, 3, 21),
        splits: splits,
        knownPeople: const ['Asha'],
      ),
    );
    await t.pumpAndSettle();
    // The split icon and "3" (you and two others), inline in the second line.
    final dinnerRow = find.widgetWithText(TxnRow, 'Dinner Place');
    expect(find.descendant(of: dinnerRow, matching: find.byIcon(Icons.call_split)), findsOneWidget);
    // " 3" on screen (the text itself, semantics labels left out) …
    expect(
      find.descendant(
        of: dinnerRow,
        matching: find.byWidgetPredicate(
          (w) => w is RichText && RegExp(r'\uFFFC 3\b').hasMatch(w.text.toPlainText(includeSemanticsLabels: false)),
        ),
      ),
      findsOneWidget,
    );
    // … and read as "split with 2 people".
    expect(
      find.descendant(of: dinnerRow, matching: find.textContaining('split with 2 people', findRichText: true)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.widgetWithText(TxnRow, 'Cab Co'), matching: find.byIcon(Icons.call_split)),
      findsNothing,
    );
    final chips = find
        .descendant(
          of: find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
          matching: find.byType(Scrollable),
        )
        .first;
    await t.scrollUntilVisible(find.widgetWithText(ActionChip, 'Split'), 80, scrollable: chips);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ActionChip, 'Split'));
    await t.pumpAndSettle();
    expect(find.text('Dinner Place'), findsOneWidget);
    expect(find.text('Cab Co'), findsNothing);
    await t.ensureVisible(find.byKey(const ValueKey('activity-clear')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('activity-clear')));
    await t.pumpAndSettle();

    await t.longPress(find.text('Cab Co'));
    await t.pumpAndSettle();
    expect(find.text('Split payment'), findsOneWidget);
    await t.tap(find.widgetWithText(ActionChip, 'Asha'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save split'));
    await t.pumpAndSettle();
    expect(splits.saved.single.$1, 'txn-2');
    expect(splits.saved.single.$2.parts, const SplitParts(10000, [10000]));
  });

  testWidgets('Splits tab: Settle and Undo per payment', (t) async {
    final people = balancesOf([dinner.withSplit(_split).splitPayment!]);
    await host(t, (_) => SplitsPage(people: people, txns: [dinner.withSplit(_split)], actions: splits));
    await t.pumpAndSettle();
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('owes you · 1 split'), findsOneWidget);
    expect(find.text('settled up'), findsOneWidget, reason: "Ravi's only share is settled");
    expect(find.text('Dinner Place'), findsNothing, reason: 'payments are on the sheet');
    await openPerson(t, 'Asha');
    await t.tap(find.widgetWithText(TonalButton, 'Settle'));
    await t.pumpAndSettle();
    expect(splits.settled, [('txn-1', 'Asha', true)]);
    expect(find.text('Settled with Asha.'), findsOneWidget);
    // The sheet is not rebuilt by the reload: the row says it itself.
    expect(find.widgetWithText(TonalButton, 'Settle'), findsNothing);
    await t.tap(
      find.descendant(of: find.byKey(const ValueKey('person-splits')), matching: find.widgetWithText(TextButton, 'Undo')),
    );
    await t.pumpAndSettle();
    // Back to what was paid before (nothing): only while it is still paid in full.
    expect(splits.paid.single, ('txn-1', 'Asha', -30000, 30000));
    expect(find.widgetWithText(TonalButton, 'Settle'), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    await openPerson(t, 'Ravi');
    await t.tap(
      find.descendant(of: find.byKey(const ValueKey('person-splits')), matching: find.widgetWithText(TextButton, 'Undo')),
    );
    await t.pumpAndSettle();
    expect(splits.settled.last, ('txn-1', 'Ravi', false));
  });

  testWidgets('Splits tab: a part paid shows what is still owed; Undo of a hand settle keeps the payment', (t) async {
    const split = TxnSplit(
      totalMinor: 200000,
      method: SplitMethod.amounts,
      yourMinor: 34000,
      shares: [
        // Settled by hand after a friend's ₹400 paid part of it.
        SplitShare('Asha', 100000, paidMinor: 100000, personId: 1),
        SplitShare('Ravi', 66000, paidMinor: 20000, personId: 2),
      ],
    );
    final txn = dinner.withSplit(split);
    final people = balancesOf(
      [txn.splitPayment!],
      ids: const {'asha': 1, 'ravi': 2},
      paybacks: PaybackMarks(
        settledBy: {
          PaybackMarks.settledKey('txn-1', 1): SettledBy(
            creditId: 'c1',
            at: DateTime(2026, 12, 3),
            amountMinor: 40000,
            paidAfterMinor: 40000,
          ),
        },
      ),
    );
    await host(t, (_) => SplitsPage(people: people, txns: [txn], actions: splits));
    await t.pumpAndSettle();
    expect(find.text('₹460.00'), findsNWidgets(2), reason: 'his row and owed to you');
    await openPerson(t, 'Ravi');
    expect(find.text('₹660.00'), findsNothing, reason: "Ravi's split shows his open ₹460, not his ₹660 part");
    expect(find.textContaining('₹200 of ₹660 paid back'), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    await openPerson(t, 'Asha');
    expect(find.textContaining('Paid back 3 Dec'), findsNothing, reason: 'the hand settled it, not the payment');
    await t.tap(find.widgetWithText(TextButton, 'Undo'));
    await t.pumpAndSettle();
    expect(splits.paid.single, ('txn-1', 'Asha', -60000, 100000), reason: 'back to the ₹400 the payment paid');
  });

  testWidgets('Splits tab: an orphaned split is shown and can be deleted', (t) async {
    final orphan = SplitPayment(
      txnId: 'txn-9',
      title: 'Gone Shop',
      at: DateTime(2026, 11, 2),
      orphaned: true,
      split: _split,
    );
    final live = dinner.withSplit(_split).splitPayment!;
    final people = balancesOf([orphan, live]);
    // Shown, not counted: only the live split's open share.
    expect({for (final p in people) p.name: p.amountMinor}, {'Asha': 30000, 'Ravi': 0});
    expect(owedToYou(people), 30000);
    await host(t, (_) => SplitsPage(people: people, actions: splits));
    await t.pumpAndSettle();
    await openPerson(t, 'Asha');
    expect(find.textContaining('No longer recorded, not counted'), findsOneWidget);
    // An orphan is deleted, not settled: only the live open share has Settle.
    expect(find.widgetWithText(TonalButton, 'Settle'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Delete').first);
    await t.pumpAndSettle();
    expect(find.text('Payment no longer recorded'), findsOneWidget);
    await t.tap(find.text('Delete split'));
    await t.pumpAndSettle();
    expect(splits.deleted, ['txn-9']);
  });

  test('balances: debits owed to you, credits owed by you, settled shares left out', () {
    final p = balancesOf([
      dinner.withSplit(_split).splitPayment!,
      SplitPayment(
        txnId: 'txn-3',
        title: 'Refund',
        credit: true,
        at: DateTime(2026, 12, 1),
        split: const TxnSplit(
          totalMinor: 1000,
          method: SplitMethod.equal,
          yourMinor: 500,
          shares: [SplitShare('asha', 500)],
        ),
      ),
    ]);
    expect({for (final x in p) x.name: x.amountMinor}, {'Asha': 29500, 'Ravi': 0});
    expect(p.first.payments.map((x) => x.payment.txnId), ['txn-1', 'txn-3']);
    expect(owedToYou(p), 29500);
  });

  testWidgets('preview: split from Activity, then it shows on Splits and the Overview', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const PreviewApp(state: SampleState.data));
    await t.pumpAndSettle();
    // Sample: Asha 216 + Ravi 676, and Zoya 376.62 + Arjun 53.24 in the Goa
    // trip's plan; Meera's orphaned 900 is not counted.
    expect(find.text(' owed to you, all time'), findsOneWidget);
    expect(find.text('₹1,321'), findsOneWidget, reason: '₹1,321.86');
    await t.tap(find.descendant(of: find.byType(FrostedNavBar), matching: find.text('Activity')));
    await t.pumpAndSettle();
    await t.longPress(find.widgetWithText(TxnRow, 'Rapido'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Kabir');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await t.tap(find.text('Save split'));
    await t.pumpAndSettle();
    expect(
      find.descendant(of: find.widgetWithText(TxnRow, 'Rapido'), matching: find.byIcon(Icons.call_split)),
      findsOneWidget,
    );
    // Let "Split saved." go.
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(FrostedNavBar), matching: find.text('Spaces')));
    await t.pumpAndSettle();
    final kabir = find.byKey(const ValueKey('person-row-Kabir'));
    await t.scrollUntilVisible(kabir, 200, scrollable: find.byType(Scrollable).first);
    // Clear of the floating tab bar.
    await t.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await t.pumpAndSettle();
    await t.tap(kabir);
    await t.pumpAndSettle();
    final settle = find.descendant(of: find.byKey(const ValueKey('person-splits')), matching: find.text('Settle'));
    await t.ensureVisible(settle);
    await t.pumpAndSettle();
    await t.tap(settle);
    await t.pumpAndSettle();
    expect(find.text('Settled with Kabir.'), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.descendant(of: kabir, matching: find.text('settled up')), findsOneWidget);
  });
}
