// All data in this file is synthetic test data, not real messages.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/controls.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/review_actions.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/review/review_page.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_app/preview/sample_source.dart';

class FakeActions implements ReviewActions {
  final calls = <String>[];
  var fail = false;

  @override
  Future<void> settle(String messageId, Settlement settlement) async {
    calls.add('settle $messageId $settlement');
    if (fail) throw StateError('synthetic failure');
  }

  @override
  Future<void> undo(String messageId) async {
    calls.add('undo $messageId');
    if (fail) throw StateError('synthetic failure');
  }
}

final duplicate = ReviewItem(
  id: 'email:1',
  kind: ReviewKind.check,
  title: 'Possible duplicate',
  detail: 'Ride receipt · 14 Dec. It matches 2 recorded payments: which one is it?',
  amountMinor: 30000,
  candidates: [
    ReviewCandidate(
      txnId: 'txn:1',
      title: 'Uber',
      amountMinor: 30000,
      at: DateTime(2026, 12, 14, 10),
      account: 'Bank ••1234',
    ),
    ReviewCandidate(txnId: 'txn:2', title: 'Ola', amountMinor: 30000, at: DateTime(2026, 12, 14, 10, 10)),
  ],
);

const noAmount = ReviewItem(
  id: 'sms:9',
  kind: ReviewKind.check,
  title: 'No amount read',
  detail: "You said it's a payment, but its reading has no amount.",
);

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  Future<void> show(WidgetTester t, Widget page) async {
    phone(t);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: page),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('each item shows its candidates with payee, time, account and amount', (t) async {
    await show(t, ReviewPage(items: [duplicate], actions: FakeActions()));
    expect(find.text('Same as one of these?'), findsOneWidget);
    expect(find.text('Uber'), findsOneWidget);
    expect(find.text('14 Dec 10:00 · Bank ••1234'), findsOneWidget);
    expect(find.text('Ola'), findsOneWidget);
    expect(find.text('14 Dec 10:10'), findsOneWidget);
    expect(find.text('₹300.00'), findsNWidgets(3));
    expect(find.text("It's a payment"), findsOneWidget);
    expect(find.text('Not a payment'), findsOneWidget);
    expect(find.text('Same'), findsNWidgets(2));
  });

  testWidgets("It's a payment, Same as and Not a payment settle the item, with Undo in the message", (t) async {
    final actions = FakeActions();
    await show(t, ReviewPage(items: [duplicate], actions: actions));
    await t.tap(find.text("It's a payment"));
    await t.pumpAndSettle();
    expect(actions.calls, ['settle email:1 Settlement(payment)']);
    expect(find.text('Recorded as a payment.'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(actions.calls.last, 'undo email:1');

    await t.tap(find.text('Same').last);
    await t.pumpAndSettle();
    expect(actions.calls.last, 'settle email:1 Settlement(sameAs, txn:2)');
    expect(find.text('Matched to Ola. Counted once.'), findsOneWidget);

    await t.tap(find.text('Not a payment'));
    await t.pumpAndSettle();
    expect(actions.calls.last, 'settle email:1 Settlement(notPayment)');
  });

  testWidgets('the actions share one row: Not a payment (tonal) then It\'s a payment (primary) at the right', (t) async {
    await show(t, ReviewPage(items: [duplicate], actions: FakeActions()));
    final payment = find.widgetWithText(FilledButton, "It's a payment");
    final notPayment = find.widgetWithText(FilledButton, 'Not a payment');
    expect(t.getTopRight(payment).dx, greaterThan(412 * 0.85));
    expect(t.getTopRight(notPayment).dx, lessThan(t.getTopLeft(payment).dx));
    expect(t.getTopLeft(notPayment).dy, t.getTopLeft(payment).dy);
    expect(find.ancestor(of: find.text('Not a payment'), matching: find.byType(TonalButton)), findsOneWidget);
    expect(t.getSize(payment).height, greaterThanOrEqualTo(48));
  });

  testWidgets('an item back in review under your decision offers "Undo your decision"', (t) async {
    final actions = FakeActions();
    const back = ReviewItem(
      id: 'sms:9',
      kind: ReviewKind.check,
      title: 'Amount not confirmed',
      detail: 'You settled it, but its latest reading has no amount checked against the message.',
      decided: true,
    );
    await show(t, ReviewPage(items: const [back, noAmount], actions: actions));
    expect(find.text('Undo your decision'), findsOneWidget);
    await t.tap(find.text('Undo your decision'));
    await t.pumpAndSettle();
    expect(actions.calls, ['undo sms:9']);
    expect(find.text('Undone. The message is checked again.'), findsOneWidget);
  });

  testWidgets("no amount read: It's a payment is not offered", (t) async {
    await show(t, ReviewPage(items: [noAmount], actions: FakeActions()));
    expect(find.text("It's a payment"), findsNothing);
    expect(find.text('Not a payment'), findsOneWidget);
    expect(find.text('Same as one of these?'), findsNothing);
  });

  testWidgets('a failed write says so and the buttons work again', (t) async {
    final actions = FakeActions()..fail = true;
    await show(t, ReviewPage(items: [duplicate], actions: actions));
    await t.tap(find.text('Not a payment'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't save. Try again."), findsOneWidget);
    final button = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Not a payment'));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('settled items are listed with Undo', (t) async {
    final actions = FakeActions();
    await show(
      t,
      ReviewPage(
        items: const [],
        settled: const [
          SettledItem(id: 'sms:4', title: 'Cafe', detail: 'You said this is not a payment.', amountMinor: 200),
        ],
        actions: actions,
      ),
    );
    expect(find.text('Not payments (settled by you)'), findsOneWidget);
    expect(find.text('Cafe'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(actions.calls, ['undo sms:4']);
    expect(find.text('Undone. The message is checked again.'), findsOneWidget);
  });

  testWidgets('read-only without actions', (t) async {
    await show(t, ReviewPage(items: [duplicate]));
    expect(find.text("It's a payment"), findsNothing);
    expect(find.text('Not a payment'), findsNothing);
    expect(find.text('Same'), findsNothing);
  });

  group('detail sheet', () {
    final txn = Txn(
      id: 'txn:3',
      at: DateTime(2026, 12, 10, 10),
      title: 'Cafe',
      amountMinor: 200,
      category: Category.food,
    );

    Future<void> open(WidgetTester t, FakeActions actions) async {
      await show(
        t,
        TransactionsPage(txns: [txn], details: _Details(), decisions: actions, now: DateTime(2026, 12, 15)),
      );
      await t.tap(find.text('Cafe'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Decided by you'));
      await t.pumpAndSettle();
    }

    testWidgets('"Decided by you · Undo" undoes the decision and closes the sheet', (t) async {
      final actions = FakeActions();
      await open(t, actions);
      expect(find.text("You said it's a payment"), findsOneWidget);
      await t.tap(find.descendant(of: find.byType(TxnSheet), matching: find.text('Undo')));
      await t.pumpAndSettle();
      expect(actions.calls, ['undo sms:4']);
      expect(find.byType(TxnSheet), findsNothing);
      expect(find.text('Undone. The message is checked again.'), findsOneWidget);
    });

    testWidgets('a failed undo keeps the sheet open', (t) async {
      final actions = FakeActions()..fail = true;
      await open(t, actions);
      await t.tap(find.descendant(of: find.byType(TxnSheet), matching: find.text('Undo')));
      await t.pumpAndSettle();
      expect(find.byType(TxnSheet), findsOneWidget);
      expect(find.text("Couldn't undo. Try again."), findsOneWidget);
    });
  });

  testWidgets('preview: settle the sample duplicate, see it in its sheet, undo it there', (t) async {
    t.view.physicalSize = const Size(1200 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const PreviewApp(state: SampleState.data));
    await t.pumpAndSettle();
    Future<void> tab(String name) async {
      await t.tap(find.descendant(of: find.byType(FrostedNavBar), matching: find.text(name)));
      await t.pumpAndSettle();
    }

    await tab('Review');
    expect(find.text('Possible duplicate'), findsOneWidget);
    // Review items have sample messages.
    await t.tap(find.text('Show message').first);
    await t.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(MessageTile), matching: find.textContaining('(sample message)')),
      findsOneWidget,
    );
    await t.tapAt(const Offset(600, 40));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Same'));
    await t.pumpAndSettle();
    await t.tap(find.text('Same'));
    await t.pumpAndSettle();
    expect(find.text('Possible duplicate'), findsNothing);

    await tab('Activity');
    await t.scrollUntilVisible(find.text('DMart'), 200, scrollable: find.byType(Scrollable).first);
    // Mid-screen: clear of the floating nav bar and the top bar.
    await Scrollable.ensureVisible(t.element(find.text('DMart')), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(find.text('DMart'));
    await t.pumpAndSettle();
    // The sheet's list is lazy: scroll down to the decision.
    await t.scrollUntilVisible(
      find.text('Decided by you'),
      200,
      scrollable: find.descendant(of: find.byType(TxnSheet), matching: find.byType(Scrollable)).first,
    );
    await t.pumpAndSettle();
    await t.ensureVisible(find.descendant(of: find.byType(TxnSheet), matching: find.text('Undo')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(TxnSheet), matching: find.text('Undo')));
    await t.pumpAndSettle();
    await tab('Review');
    expect(find.text('Possible duplicate'), findsOneWidget);
  });
}

class _Details implements TxnDetailSource {
  @override
  Future<TxnDetail> detail(String txnId) async => const TxnDetail(
    decisions: [TxnDecision(messageId: 'sms:4', kind: SettleKind.payment)],
  );
}
