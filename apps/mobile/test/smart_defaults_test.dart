// All payees, amounts and accounts in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/insights.dart' show paymentsOf;
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/entry/entry_sheet.dart';
import 'package:money_app/main_preview.dart';

import 'entry_widgets_test.dart' show FakeEntries;

final _now = DateTime(2026, 12, 3, 20);
DateTime _ago(int days) => DateTime(2026, 12, 3 - days, 12);

const _accounts = [
  AccountChoice('acct:cash', 'Cash'),
  AccountChoice('acct:card', 'Card ••0001'),
  AccountChoice('acct:bank', 'A/c ••0002'),
];

Txn _txn(
  String title,
  int minor,
  int daysAgo, {
  Category category = Category.other,
  String? account,
  bool credit = false,
}) => Txn(
  id: 'id-$title-$minor-$daysAgo',
  at: _ago(daysAgo),
  title: title,
  amountMinor: minor,
  category: category,
  account: account,
  credit: credit,
);

/// Tea Point: paid most, a steady ₹18, on the card. Corner Shop: groceries,
/// amounts all over the place, from the bank. Book Nook: once, long ago.
/// Friend A: money received.
PayeeMemory _memory({Map<PayeeRef, PayeeChoices> choices = const {}}) => PayeeMemory(
  choices,
  paymentsOf([
    _txn('Tea Point', 1800, 0, category: Category.food, account: 'Card ••0001'),
    _txn('Tea Point', 1800, 2, category: Category.food, account: 'Card ••0001'),
    _txn('Tea Point', 1850, 5, category: Category.food, account: 'Card ••0001'),
    _txn('Corner Shop', 12000, 1, category: Category.groceries, account: 'A/c ••0002'),
    _txn('Corner Shop', 54000, 9, category: Category.groceries, account: 'A/c ••0002'),
    _txn('Book Nook', 30000, 150, category: Category.shopping),
    _txn('Friend A', 50000, 1, credit: true),
  ]),
);

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  late FakeEntries fake;

  Future<void> open(
    WidgetTester t, {
    PayeeMemory? memory,
    String? lastAccount,
    String? account,
    bool credit = false,
  }) async {
    phone(t);
    fake = FakeEntries();
    // A fresh app each time (a sheet left open would cover the button).
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showEntrySheet(
                context,
                actions: fake,
                accounts: _accounts,
                payees: memory ?? _memory(),
                lastAccount: lastAccount,
                account: account,
                credit: credit,
                now: () => _now,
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

  List<String> chips(WidgetTester t) => [
    for (final c in t.widgetList<ActionChip>(
      find.byWidgetPredicate((w) => w is ActionChip && '${w.key}'.contains('entry-payee-')),
    ))
      ((c.label as Text).data!),
  ];

  bool account(WidgetTester t, String id) => t.widget<ChoiceChip>(find.byKey(ValueKey('entry-account-$id'))).selected;

  bool category(WidgetTester t, Category c) =>
      t.widget<ChoiceChip>(find.byKey(ValueKey('entry-category-${c.name}'))).selected;

  Future<void> tapKey(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
  }

  Future<void> save(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('entry-save')));
    await t.pumpAndSettle();
  }

  final usual = find.byKey(const ValueKey('entry-usual'));

  testWidgets('payee chips: ranked, filtered as the user types, a tap fills the payee', (t) async {
    await open(t);
    // Shown before anything is typed, with the keypad up; Book Nook (paid
    // 150 days ago) only when typed.
    expect(chips(t), ['Tea Point', 'Corner Shop']);
    expect(find.byKey(const ValueKey('key-1')), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'sh');
    await t.pump();
    expect(chips(t), ['Corner Shop'], reason: 'a word of the name starts with it');
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'b');
    await t.pump();
    expect(chips(t), ['Book Nook']);

    await t.tap(find.text('Book Nook'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byKey(const ValueKey('entry-payee'))).controller!.text, 'Book Nook');
    // Picked: the chips go, the keypad is back.
    expect(chips(t), isEmpty);
    expect(find.byKey(const ValueKey('key-1')), findsOneWidget);
  });

  testWidgets('money received suggests who paid you', (t) async {
    await open(t, credit: true);
    expect(chips(t), ['Friend A']);
  });

  testWidgets("a known payee: their category, and their usual amount as a hint the user taps", (t) async {
    await open(t);
    expect(usual, findsNothing);
    await t.tap(find.text('Tea Point'));
    await t.pumpAndSettle();
    expect(category(t, Category.food), isTrue);
    // A hint, not filled in.
    expect(find.descendant(of: usual, matching: find.text('₹18')), findsOneWidget);
    expect(find.text(' usual'), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-amount')), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('entry-save'))).onPressed, isNull);

    await t.tap(usual);
    await t.pumpAndSettle();
    expect(find.text('₹18'), findsOneWidget, reason: 'the amount, the hint gone');
    expect(usual, findsNothing);
    await save(t);
    expect(fake.added.single.amountMinor, 1800);
    expect(fake.added.single.payee, 'Tea Point');
    expect(fake.added.single.category, isNull, reason: 'the category was not changed');
  });

  testWidgets('no hint for a payee whose amounts vary; a confirmed usual amount is offered', (t) async {
    await open(t);
    await t.tap(find.text('Corner Shop'));
    await t.pumpAndSettle();
    expect(category(t, Category.groceries), isTrue);
    expect(usual, findsNothing);

    await open(
      t,
      memory: _memory(choices: {PayeeRef.named('Corner Shop', credit: false)!: const PayeeChoices(usualMinor: 45050)}),
    );
    await t.tap(find.text('Corner Shop'));
    await t.pumpAndSettle();
    expect(find.descendant(of: usual, matching: find.text('₹450.50')), findsOneWidget);
    await t.tap(usual);
    await t.pumpAndSettle();
    // As if typed on the keypad.
    expect(find.text('₹450.5'), findsOneWidget);
  });

  testWidgets("typing a known payee's name works like the chip", (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'tea point ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(category(t, Category.food), isTrue);
    expect(usual, findsOneWidget);
    expect(account(t, 'acct:card'), isTrue);
  });

  testWidgets("account: the payee's last, else the last entry's, else cash; a pick sticks", (t) async {
    await open(t);
    expect(account(t, 'acct:cash'), isTrue, reason: 'nothing else known');

    await open(t, lastAccount: 'acct:bank');
    expect(account(t, 'acct:bank'), isTrue);
    await t.tap(find.text('Tea Point'));
    await t.pumpAndSettle();
    expect(account(t, 'acct:card'), isTrue, reason: "the payee's last account");
    // Book Nook was never paid from a known account: the last entry's.
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'Book Nook');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(account(t, 'acct:bank'), isTrue);

    // The user's pick wins over any payee picked after.
    await tapKey(t, 'entry-account-acct:cash');
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'Tea Point');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(account(t, 'acct:cash'), isTrue);
    await t.tap(find.byKey(const ValueKey('key-5')));
    await t.pump();
    await save(t);
    expect(fake.added.single.accountId, 'acct:cash');
  });

  testWidgets("opened for cash (widget, tile, shortcut): the route's choice wins over the payee's", (t) async {
    await open(t, account: 'acct:cash', lastAccount: 'acct:bank');
    expect(account(t, 'acct:cash'), isTrue);
    await t.tap(find.text('Tea Point'));
    await t.pumpAndSettle();
    expect(account(t, 'acct:cash'), isTrue);
  });

  testWidgets('the preview: sample payees as chips; Zomato shows its usual amount and its card', (t) async {
    phone(t);
    await t.pumpWidget(const PreviewApp());
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('add-payment')));
    await t.pumpAndSettle();
    expect(chips(t), hasLength(6));
    expect(chips(t), isNot(contains('Index fund SIP')), reason: 'an investment is not entered by hand');
    await t.enterText(find.byKey(const ValueKey('entry-payee')), 'zom');
    await t.pump();
    await t.tap(find.text('Zomato'));
    await t.pumpAndSettle();
    expect(find.descendant(of: usual, matching: find.text('₹450')), findsOneWidget);
    expect(account(t, 'acct:sample:2391'), isTrue);
    expect(category(t, Category.food), isTrue);
  });
}
