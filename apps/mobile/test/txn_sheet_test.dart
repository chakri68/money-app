// All messages in this file are synthetic test data, not real messages.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/activity/txn_row.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/overview/overview_page.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_app/preview/sample_source.dart';
import 'package:money_app/app/studio.dart' show StudioLoader;

const body = 'Synthetic: Rs 648.00 spent on card x2391 at TESTSHOP.';

final swiggy = Txn(
  id: 'txn-1',
  at: DateTime(2026, 12, 3, 19, 42),
  title: 'Swiggy',
  payee: 'swiggy.food@testbank',
  amountMinor: 64800,
  category: Category.food,
  account: 'Test Bank ••2391',
  source: TxnSource.ai,
  verified: false,
);

final salary = Txn(
  id: 'txn-2',
  at: DateTime(2026, 12, 1, 9),
  title: 'ACME PAYROLL',
  amountMinor: 10000000,
  credit: true,
  category: Category.income,
  source: TxnSource.rule,
);

class FakeDetails implements TxnDetailSource {
  FakeDetails([this.fail = 0]);

  /// How many loads fail before one succeeds.
  int fail;
  final asked = <String>[];

  @override
  Future<TxnDetail> detail(String txnId) async {
    asked.add(txnId);
    if (fail > 0) {
      fail--;
      throw StateError('no ledger');
    }
    return TxnDetail(
      messages: [
        LinkedMessage(
          at: DateTime(2026, 12, 3, 19, 42),
          sender: 'XX-TESTBK',
          institution: 'Test Bank',
          kind: MessageKind.sms,
          reader: TxnSource.parser,
          body: body,
        ),
        LinkedMessage(
          at: DateTime(2026, 12, 3, 19, 50),
          sender: 'receipts@shop.test',
          kind: MessageKind.email,
          reader: TxnSource.ai,
        ),
      ],
    );
  }
}

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  Future<void> show(WidgetTester t, Widget page, {ValueNotifier<bool>? privacy}) async {
    phone(t);
    Widget home = Scaffold(body: page);
    if (privacy != null) home = PrivacyMode(notifier: privacy, child: home);
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: home));
    await t.pumpAndSettle();
  }

  Finder inSheet(Finder f) => find.descendant(of: find.byType(TxnSheet), matching: f);

  testWidgets('tapping a row in Activity opens the sheet with its fields and messages', (t) async {
    final details = FakeDetails();
    await show(t, TransactionsPage(txns: [swiggy, salary], details: details, now: DateTime(2026, 12, 3, 22)));
    expect(find.byType(TxnSheet), findsNothing);

    await t.tap(find.text('Swiggy'));
    await t.pumpAndSettle();

    expect(details.asked, ['txn-1']);
    expect(inSheet(find.text('Swiggy')), findsOneWidget);
    expect(inSheet(find.text('swiggy.food@testbank')), findsOneWidget, reason: 'the payee as written');
    // One sign convention with the list: a debit has no sign, a credit "+".
    expect(inSheet(find.text('₹648.00')), findsOneWidget);
    expect(find.descendant(of: find.byType(TxnRow), matching: find.text('₹648.00')), findsWidgets);
    expect(inSheet(find.text('Paid')), findsOneWidget);
    expect(inSheet(find.text('Thu, 3 Dec 2026 · 19:42')), findsOneWidget);
    expect(inSheet(find.text('Test Bank ••2391')), findsOneWidget);
    expect(inSheet(find.text('Food')), findsWidgets);
    // Where it came from, at the top: the message, who sent it and when,
    // and how it was read.
    expect(inSheet(find.text("From your bank's message")), findsOneWidget);
    expect(inSheet(find.text('Test Bank · XX-TESTBK · 3 Dec 19:42')), findsOneWidget);
    expect(inSheet(find.text(body)), findsOneWidget);
    expect(inSheet(find.text('Read by the AI model.')), findsOneWidget);
    // What was read is marked: the amount and the account (the payee is
    // not in this text).
    expect(inSheet(find.text('Amount')), findsOneWidget);
    expect(inSheet(find.text('Account')), findsOneWidget);
    expect(inSheet(find.text('Payee')), findsNothing);

    // The other linked messages: time, sender, kind, reader and the text.
    final also = inSheet(find.text('Also linked'));
    await t.scrollUntilVisible(also, 200, scrollable: inSheet(find.byType(Scrollable)).first);
    expect(inSheet(find.text('receipts@shop.test')), findsOneWidget);
    expect(inSheet(find.text('Email · 3 Dec 19:50 · AI')), findsOneWidget);
    expect(inSheet(find.text('The message text is no longer stored.')), findsOneWidget);
  });

  testWidgets('a credit shows as received, verified, read by your format', (t) async {
    await show(t, TransactionsPage(txns: [swiggy, salary], details: FakeDetails(), now: DateTime(2026, 12, 3, 22)));
    await t.tap(find.text('ACME PAYROLL'));
    await t.pumpAndSettle();
    expect(inSheet(find.text('+₹1,00,000.00')), findsOneWidget);
    expect(inSheet(find.text('Received')), findsOneWidget);
    expect(inSheet(find.text('Read using a format you set up.')), findsOneWidget);
    // No last 4 digits: the linked message names a card.
    expect(inSheet(find.text('Test Bank card')), findsOneWidget);
    expect(inSheet(find.text('Account not named')), findsNothing);
  });

  testWidgets('the date and the account sit under the amount; an unnamed account says so', (t) async {
    // No id: no messages to name the account from.
    final noAccount = Txn(
      at: DateTime(2026, 12, 2, 14, 5),
      title: 'Kiosk',
      amountMinor: 5000,
      category: Category.other,
    );
    await show(t, TransactionsPage(txns: [swiggy, noAccount], details: FakeDetails(), now: DateTime(2026, 12, 3, 22)));
    await t.tap(find.text('Swiggy'));
    await t.pumpAndSettle();
    expect(t.widget<Text>(inSheet(find.byKey(const ValueKey('txn-when')))).data, 'Thu, 3 Dec 2026 · 19:42');
    expect(t.widget<Text>(inSheet(find.byKey(const ValueKey('txn-account')))).data, 'Test Bank ••2391');
    Navigator.of(t.element(find.byType(TxnSheet))).pop();
    await t.pumpAndSettle();
    await t.tap(find.text('Kiosk'));
    await t.pumpAndSettle();
    // No last 4 digits and no message naming one: labelled, not a bare "Not named".
    expect(t.widget<Text>(inSheet(find.byKey(const ValueKey('txn-account')))).data, 'Account not named');
  });

  testWidgets('the sheet stops above the system navigation bar', (t) async {
    t.view.padding = const FakeViewPadding(bottom: 96);
    t.view.viewPadding = const FakeViewPadding(bottom: 96);
    addTearDown(t.view.resetPadding);
    addTearDown(t.view.resetViewPadding);
    await show(t, TransactionsPage(txns: [swiggy], details: FakeDetails(), now: DateTime(2026, 12, 3, 22)));
    await t.tap(find.text('Swiggy'));
    await t.pumpAndSettle();
    final sheet = find.byType(TxnSheet);
    final list = t.getRect(find.descendant(of: sheet, matching: find.byType(Scrollable)).first);
    // 915 logical px tall, a 48 px navigation bar (96 physical at 2x).
    expect(list.bottom, lessThanOrEqualTo(915 - 48));
    // The sheet's fill still runs behind the bar.
    expect(t.getRect(find.descendant(of: sheet, matching: find.byType(SheetFrame))).bottom, 915);
  });

  test('an account named only by kind, from the messages', () {
    LinkedMessage sms(String? text, {String? institution = 'Test Bank'}) => LinkedMessage(
      sender: 'XX-TESTBK',
      institution: institution,
      kind: MessageKind.sms,
      reader: TxnSource.ai,
      body: text,
    );
    expect(accountFromMessages([sms('Rs.20 spent on your Test Bank Credit Card at SHOP')]), 'Test Bank credit card');
    expect(accountFromMessages([sms('Rs.20 debited via Debit Card at SHOP')]), 'Test Bank debit card');
    expect(accountFromMessages([sms('Rs.20 debited from your A/c for SHOP')]), 'Test Bank account');
    expect(accountFromMessages([sms('Rs.20 debited from A/c for SHOP. Not you? Block your card')]), 'Test Bank account');
    expect(accountFromMessages([sms('Rs.20 debited from your account', institution: null)]), 'Bank account');
    expect(accountFromMessages([sms('Rs.20 spent on credit card', institution: null)]), 'Credit card');
    // Gone or silent messages: nothing to say.
    expect(accountFromMessages([sms(null), sms('Rs.20 paid to SHOP')]), isNull);
    expect(accountFromMessages(const []), isNull);
  });

  testWidgets("tapping a row in Overview's Recent opens the sheet", (t) async {
    final details = FakeDetails();
    final data = MoneySnapshot(
      month: DateTime(2026, 12),
      spentMinor: 64800,
      spentLastMonthMinor: null,
      incomeMinor: 10000000,
      dailySpendMinor: const [0, 0, 64800],
      upcoming: const [],
      coverage: null,
      people: const [],
      txns: [swiggy, salary],
      review: const [],
    );
    await show(t, OverviewPage(data: data, details: details));
    await t.ensureVisible(find.text('Swiggy'));
    await t.tap(find.text('Swiggy'));
    await t.pumpAndSettle();
    expect(details.asked, ['txn-1']);
    expect(inSheet(find.text(body)), findsOneWidget);
  });

  testWidgets('privacy mode blurs the amount and the message text in the sheet', (t) async {
    final privacy = ValueNotifier(true);
    addTearDown(privacy.dispose);
    await show(
      t,
      TransactionsPage(txns: [swiggy], details: FakeDetails(), now: DateTime(2026, 12, 3, 22)),
      privacy: privacy,
    );
    await t.tap(find.text('Swiggy'));
    await t.pumpAndSettle();
    expect(find.ancestor(of: inSheet(find.text('₹648.00')), matching: find.byType(ImageFiltered)), findsOneWidget);
    expect(find.ancestor(of: inSheet(find.text(body)), matching: find.byType(ImageFiltered)), findsOneWidget);

    privacy.value = false;
    await t.pumpAndSettle();
    expect(find.ancestor(of: inSheet(find.text('₹648.00')), matching: find.byType(ImageFiltered)), findsNothing);
    expect(find.ancestor(of: inSheet(find.text(body)), matching: find.byType(ImageFiltered)), findsNothing);
  });

  testWidgets('a failed load says so and Retry loads again', (t) async {
    final details = FakeDetails(1);
    await show(t, TransactionsPage(txns: [swiggy], details: details, now: DateTime(2026, 12, 3, 22)));
    await t.tap(find.text('Swiggy'));
    await t.pumpAndSettle();
    expect(inSheet(find.text("Couldn't load the messages.")), findsOneWidget);
    expect(inSheet(find.text(body)), findsNothing);
    await t.ensureVisible(inSheet(find.text('Retry')));
    await t.pumpAndSettle();
    await t.tap(inSheet(find.text('Retry')));
    await t.pumpAndSettle();
    expect(details.asked, ['txn-1', 'txn-1']);
    expect(inSheet(find.text(body)), findsOneWidget);
  });

  testWidgets('messages load on demand: a spinner until they come', (t) async {
    final gate = Completer<TxnDetail>();
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTxnSheet(context, swiggy, details: _Gate(gate)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(inSheet(find.byType(StudioLoader)), findsOneWidget);
    gate.complete(const TxnDetail());
    await t.pumpAndSettle();
    expect(inSheet(find.text('No messages linked to this payment.')), findsOneWidget);
  });

  testWidgets('without an id or a source there is nothing to load', (t) async {
    final noId = Txn(at: DateTime(2026, 12, 2, 14), title: 'Cash', amountMinor: 200000, category: Category.other);
    final details = FakeDetails();
    await show(t, TransactionsPage(txns: [noId], details: details, now: DateTime(2026, 12, 3, 22)));
    await t.tap(find.text('Cash'));
    await t.pumpAndSettle();
    expect(details.asked, isEmpty);
    // Where its message would be, under the amount.
    final none = inSheet(find.text('No messages linked to this payment.'));
    await t.scrollUntilVisible(none, 200, scrollable: inSheet(find.byType(Scrollable)).first);
    expect(none, findsOneWidget);
  });

  testWidgets('actions go at the foot of the sheet', (t) async {
    phone(t);
    var tapped = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTxnSheet(
                context,
                swiggy,
                details: FakeDetails(),
                actions: (context, detail) => [
                  OutlinedButton(onPressed: () => tapped++, child: Text('Do it (${detail.messages.length})')),
                ],
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // Built from the loaded detail.
    await t.ensureVisible(inSheet(find.text('Do it (2)')));
    await t.pumpAndSettle();
    await t.tap(inSheet(find.text('Do it (2)')));
    expect(tapped, 1);
  });

  testWidgets('the preview opens a sample sheet with sample messages', (t) async {
    t.view.physicalSize = const Size(1200 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const PreviewApp(state: SampleState.data));
    await t.pumpAndSettle();
    await t.tap(find.text('Activity'));
    await t.pumpAndSettle();
    await t.tap(find.text('Rapido'));
    await t.pumpAndSettle();
    // The title and the Name row.
    expect(inSheet(find.text('Rapido')), findsNWidgets(2));
    // The sheet's list is lazy: scroll down to the messages.
    final list = find.descendant(of: find.byType(TxnSheet), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(inSheet(find.textContaining('RAPIDO')), 200, scrollable: list);
    expect(inSheet(find.text("From your bank's message")), findsOneWidget);
    expect(inSheet(find.textContaining('RAPIDO')), findsOneWidget);
  });
}

class _Gate implements TxnDetailSource {
  _Gate(this.gate);
  final Completer<TxnDetail> gate;

  @override
  Future<TxnDetail> detail(String txnId) => gate.future;
}
