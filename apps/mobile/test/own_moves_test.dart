// F4h moves between the owner's own accounts, and cash withdrawals.
// Every message, account and amount here is synthetic.
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/own_moves.dart';
import 'package:money_app/app/quick_labels.dart' show leftAsOther, quickLabelable;
import 'package:money_app/app/review_actions.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/review/review_page.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show AccountType;
import 'package:money_storage/money_storage.dart';

final now = DateTime(2026, 12, 20, 12);

class _Moves implements MoveActions {
  final calls = <String>[];
  @override
  Future<void> pairMove(String debitTxnId, String creditTxnId) async => calls.add('pair $debitTxnId $creditTxnId');
  @override
  Future<void> notMove(String debitTxnId, List<String> creditTxnIds) async => calls.add('not $debitTxnId $creditTxnIds');
  @override
  Future<void> forgetMove(String debitTxnId, String creditTxnId) async => calls.add('forget $debitTxnId $creditTxnId');
}

class _Review implements ReviewActions {
  @override
  Future<void> settle(String messageId, Settlement settlement) async {}
  @override
  Future<void> undo(String messageId) async {}
}

class _Details implements TxnDetailSource {
  @override
  Future<TxnDetail> detail(String txnId) async => const TxnDetail();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore ledger;
  setUp(() => ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => now));
  tearDown(() async {
    activeMoves = null;
    await ledger.close();
  });

  var n = 0;
  Future<void> sms(
    String body,
    int amount,
    Direction direction, {
    required String account,
    String institution = 'acme',
    required DateTime at,
    String? counterparty,
    String? reference,
  }) => ledger.record(
    SourceMessage(id: 'sms:${n++}', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: institution, sentAt: at, receivedAt: at, body: body),
    Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:g',
      amountMinor: amount,
      direction: direction,
      accountLast4: account,
      counterparty: counterparty,
      reference: reference,
    ),
  );

  Future<MoneySnapshot> snap() => snapshotFromLedger(ledger, trackFrom: DateTime(2026, 11), now: now);
  Txn byAmount(MoneySnapshot s, int amount, {required bool credit}) =>
      s.txns.singleWhere((t) => t.amountMinor == amount && t.credit == credit);

  test('a clear move (the debit names the other account) is a transfer on both legs, with undo', () async {
    await sms('IMPS of Rs.25,000.00 to A/c XX3333', 2500000, Direction.debit, account: '2222', at: DateTime(2026, 12, 4, 10), counterparty: 'A/c XX3333');
    await sms('Rs.25,000.00 credited to A/c XX3333', 2500000, Direction.credit, account: '3333', institution: 'north', at: DateTime(2026, 12, 5, 9));
    await sms('Rs.649.00 spent at SAMPLE MART', 64900, Direction.debit, account: '2222', at: DateTime(2026, 12, 6, 9), counterparty: 'SAMPLE MART');
    var s = await snap();
    final d = byAmount(s, 2500000, credit: false);
    final c = byAmount(s, 2500000, credit: true);
    expect((d.transfer, c.transfer), (true, true));
    expect(d.move!.otherTxnId, c.id);
    expect(c.move!.out, isFalse);
    expect((s.spentMinor, s.incomeMinor), (64900, 0), reason: 'only the purchase is spend; nothing is income');
    expect(s.review.where((r) => r.moveDebitId != null), isEmpty);

    // "Not a move": spend and income again; Undo: the rules pair them again.
    await ledger.decideOwnMove(d.id!, c.id!, paired: false);
    s = await snap();
    expect((s.spentMinor, s.incomeMinor), (64900 + 2500000, 2500000));
    expect(s.review.where((r) => r.moveDebitId != null), isEmpty, reason: 'not asked again');
    await ledger.forgetOwnMove(d.id!, c.id!);
    expect((await snap()).spentMinor, 64900);
  });

  test('an unclear pair is a question; the owner\'s Yes makes it a move', () async {
    await sms('Rs.5,000.00 debited from A/c XX2222', 500000, Direction.debit, account: '2222', at: DateTime(2026, 12, 1, 18));
    await sms('Rs.5,000.00 added to your wallet', 500000, Direction.credit, account: '0101', institution: 'paywallet', at: DateTime(2026, 12, 1, 18, 5));
    var s = await snap();
    final q = s.review.singleWhere((r) => r.moveDebitId != null);
    expect(q.title, 'Moved between your accounts?');
    expect(q.candidates.single.credit, isTrue);
    expect(byAmount(s, 500000, credit: false).transfer, isFalse, reason: 'asked, not decided');
    await ledger.decideOwnMove(q.moveDebitId!, q.candidates.single.txnId, paired: true);
    s = await snap();
    expect((s.spentMinor, s.incomeMinor), (0, 0));
    expect(byAmount(s, 500000, credit: true).move!.confirmed, isTrue);
  });

  test('legs from a statement and an SMS pair the same way (the narration names the account)', () async {
    final f = await ledger.saveStatementFormat(
      signature: 'shape-1',
      name: 'Acme savings',
      institutionId: 'acme',
      accountMask: '2222',
      accountType: AccountType.bank,
      mappingJson: '{"v":2,"roles":{},"directionConfirmed":true}',
    );
    final at = DateTime(2026, 12, 8, 12);
    final m = SourceMessage(id: 'stmt:k1', source: MessageSource.statement, sender: f.name, senderKey: 'statement', institutionId: 'acme', sentAt: at, receivedAt: at, body: 'NEFT DR-XXXXXXXX3333-OWN');
    final id = await ledger.stageImportUnverified(
      formatId: f.id,
      mode: StatementImportMode.checked,
      fileKind: 'csv',
      rows: [
        StatementRowInput(
          message: m,
          reading: Observation(
            status: ObservationStatus.parsed,
            parser: f.readerFor(StatementImportMode.checked),
            amountMinor: 1200000,
            direction: Direction.debit,
            accountLast4: '2222',
            counterparty: 'NEFT DR-XXXXXXXX3333-OWN',
            amountChecked: true,
          ).withMessage(m),
        ),
      ],
    );
    await ledger.decideImportRows(id, max: 10);
    await sms('Rs.12,000.00 credited to A/c XX3333 by NEFT', 1200000, Direction.credit, account: '3333', institution: 'north', at: DateTime(2026, 12, 10, 9));
    final s = await snap();
    expect(byAmount(s, 1200000, credit: false).move, isNotNull);
    expect(s.incomeMinor, 0);
  });

  test('a card bill: the bank leg and the card leg pair', () async {
    await sms('Rs.23,180.00 debited from A/c XX2222 towards Credit Card XX2391 payment', 2318000, Direction.debit, account: '2222', at: DateTime(2026, 12, 12, 9));
    await sms('Payment of Rs.23,180.00 received on your Orbit Credit Card XX2391', 2318000, Direction.credit, account: '2391', institution: 'orbit', at: DateTime(2026, 12, 12, 11));
    final s = await snap();
    expect(byAmount(s, 2318000, credit: false).move?.otherTxnId, byAmount(s, 2318000, credit: true).id);
    expect((s.spentMinor, s.incomeMinor), (0, 0));
  });

  test('owner 2026-12-07: a cash withdrawal is spend, in Cash, that day; never a quick label; never a move leg', () async {
    await sms('Rs.2,000.00 withdrawn at ATM SAMPLE CITY from A/c XX2222', 200000, Direction.debit, account: '2222', at: DateTime(2026, 12, 9, 9));
    // A same-amount credit elsewhere: still no question about the withdrawal.
    await sms('Rs.2,000.00 credited to A/c XX3333', 200000, Direction.credit, account: '3333', institution: 'north', at: DateTime(2026, 12, 9, 12));
    final s = await snap();
    final t = byAmount(s, 200000, credit: false);
    expect((t.cash, t.transfer, t.category), (true, false, Category.cash));
    expect(s.spentMinor, 200000);
    expect(leftAsOther(t, const []), isFalse);
    expect(quickLabelable(t, null, const []), isFalse);
    expect(s.review.where((r) => r.moveDebitId != null), isEmpty);
    // The bank's charge for it is spend in its own category, not Cash.
    await sms('Rs.21.00 debited towards ATM withdrawal charges', 2100, Direction.debit, account: '2222', at: DateTime(2026, 12, 9, 10));
    expect(byAmount(await snap(), 2100, credit: false).cash, isFalse);
  });

  test('owner 2026-12-07: a mandate EMI or insurance premium is Loans & EMIs, never a subscription; the owner can change it', () async {
    await sms('Rs.12,500.00 debited from A/c XX2222 for NACH: SAMPLE FINANCE LOAN EMI', 1250000, Direction.debit, account: '2222', at: DateTime(2026, 12, 5, 9), counterparty: 'SAMPLE FINANCE');
    await sms('UPI Mandate: Sent Rs.649.00 to STREAMCO', 64900, Direction.debit, account: '2222', at: DateTime(2026, 12, 6, 9), counterparty: 'STREAMCO');
    var s = await snap();
    expect(byAmount(s, 1250000, credit: false).category, Category.loans);
    expect(byAmount(s, 64900, credit: false).category, isNot(Category.loans));
    await ledger.chooseCategory(txnCategoryKey(byAmount(s, 1250000, credit: false).id!), Category.bills.name);
    s = await snap();
    expect(byAmount(s, 1250000, credit: false).category, Category.bills, reason: "the owner's choice wins");
  });

  test('I3: paybacks, refunds and purchases are never asked about as moves; a payback stays income', () async {
    await ledger.personWithVpa('asha@okbank', name: 'Asha');
    // A ₹500 card purchase, and Asha's ₹500 payback to the bank.
    await sms('Rs.500.00 spent on Card XX2391 at SAMPLE MART', 50000, Direction.debit, account: '2391', institution: 'orbit', at: DateTime(2026, 12, 3, 9), counterparty: 'SAMPLE MART');
    await sms('Rs.500.00 received from asha@okbank', 50000, Direction.credit, account: '2222', at: DateTime(2026, 12, 3, 20), counterparty: 'asha@okbank');
    // A ₹1,000 UPI spend from the bank, and a ₹1,000 refund to the card.
    await sms('Rs.1,000.00 paid to shop.x@okbank', 100000, Direction.debit, account: '2222', at: DateTime(2026, 12, 4, 9), counterparty: 'shop.x@okbank');
    await sms('Refund of Rs.1,000.00 from SAMPLE STORE on Card XX2391', 100000, Direction.credit, account: '2391', institution: 'orbit', at: DateTime(2026, 12, 5, 9), counterparty: 'SAMPLE STORE');
    final s = await snap();
    expect(s.review.where((r) => r.moveDebitId != null), isEmpty);
    expect(s.txns.where((t) => t.transfer), isEmpty);
    expect(s.incomeMinor, 150000, reason: 'the payback and the refund stay money in');
  });

  test('property: spend and income change only by the paired legs, whatever the order the messages came in', () async {
    final r = Random(3);
    for (var round = 0; round < 6; round++) {
      await ledger.close();
      ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
      final messages = <Future<void> Function()>[
        for (var i = 0; i < 6; i++)
          () => sms('Rs. spent at SAMPLE SHOP $i', 1000 + i * 101, Direction.debit, account: '2222', at: DateTime(2026, 12, 2 + i, 9), counterparty: 'SAMPLE SHOP $i'),
        () => sms('Salary credited', 9000000, Direction.credit, account: '2222', at: DateTime(2026, 12, 1, 9), counterparty: 'ACME CORP'),
        () => sms('IMPS to A/c XX3333', 777700, Direction.debit, account: '2222', at: DateTime(2026, 12, 14, 9), counterparty: 'A/c XX3333'),
        () => sms('Credited to A/c XX3333', 777700, Direction.credit, account: '3333', institution: 'north', at: DateTime(2026, 12, 15, 9)),
      ]..shuffle(r);
      for (final m in messages) {
        await m();
      }
      final s = await snap();
      expect(s.spentMinor, [for (var i = 0; i < 6; i++) 1000 + i * 101].reduce((a, b) => a + b), reason: 'round $round');
      expect(s.incomeMinor, 9000000, reason: 'round $round');
      expect(s.txns.where((t) => t.move != null), hasLength(2));
    }
  });

  test('F4h re-review: a UPI self-transfer to the owner\'s id at another bank is asked; a merchant UPI id still is not', () async {
    await sms('Rs.7,000.00 paid to me@okotherbank', 700000, Direction.debit, account: '2222', at: DateTime(2026, 12, 7, 9), counterparty: 'me@okotherbank');
    await sms('Rs.7,000.00 received from me@okotherbank', 700000, Direction.credit, account: '3333', institution: 'north', at: DateTime(2026, 12, 7, 9, 1), counterparty: 'me@okotherbank');
    await sms('Rs.300.00 paid to shop.x@okbank', 30000, Direction.debit, account: '2222', at: DateTime(2026, 12, 8, 9), counterparty: 'shop.x@okbank');
    await sms('Rs.300.00 credited to A/c XX3333', 30000, Direction.credit, account: '3333', institution: 'north', at: DateTime(2026, 12, 8, 10));
    final s = await snap();
    final q = s.review.where((r) => r.moveDebitId != null).toList();
    expect(q, hasLength(1));
    expect(q.single.amountMinor, 700000);
  });

  group('screens', () {
    Future<void> show(WidgetTester t, Widget page) async {
      t.view.physicalSize = const Size(412 * 3, 915 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: page)));
      await t.pumpAndSettle();
    }

    ReviewItem question(List<String> credits) => ReviewItem(
      id: 'move:d',
      kind: ReviewKind.check,
      title: 'Moved between your accounts?',
      detail: 'Out of Acme Bank ••2222 · 3 Dec.',
      amountMinor: 500000,
      canPost: false,
      moveDebitId: 'd',
      candidates: [
        for (final c in credits)
          ReviewCandidate(txnId: c, title: 'Money received', amountMinor: 500000, at: DateTime(2026, 12, 4), credit: true),
      ],
    );

    testWidgets('one candidate: Yes pairs, No keeps them apart, each with Undo', (t) async {
      final moves = _Moves();
      await show(t, ReviewPage(items: [question(['c'])], actions: _Review(), moves: moves));
      expect(find.text('Not a payment'), findsNothing, reason: 'a move question, not a message');
      await t.tap(find.byKey(const ValueKey('move-yes-d')));
      await t.pumpAndSettle();
      expect(moves.calls, ['pair d c']);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(moves.calls.last, 'forget d c');
      await t.tap(find.byKey(const ValueKey('move-no-d')));
      await t.pumpAndSettle();
      expect(moves.calls.last, 'not d [c]');
    });

    testWidgets('several candidates: Yes on one pairs it; None of these says no to all', (t) async {
      final moves = _Moves();
      await show(t, ReviewPage(items: [question(['c1', 'c2'])], actions: _Review(), moves: moves));
      expect(find.byKey(const ValueKey('move-yes-d')), findsNothing);
      await t.tap(find.descendant(of: find.byKey(const ValueKey('move-candidate-c2')), matching: find.text('Yes')));
      await t.pumpAndSettle();
      expect(moves.calls, ['pair d c2']);
      await t.tap(find.text('None of these'));
      await t.pumpAndSettle();
      expect(moves.calls.last, 'not d [c1, c2]');
    });

    testWidgets('the payment sheet says what a move is, and Not a move undoes it', (t) async {
      final moves = _Moves();
      activeMoves = moves;
      final txn = Txn(
        id: 'd',
        at: DateTime(2026, 12, 4, 10),
        title: 'IMPS to A/c XX3333',
        amountMinor: 2500000,
        category: Category.transfers,
        transfer: true,
        move: const TxnMove(otherTxnId: 'c', out: true, otherAccount: 'North Bank ••3333'),
      );
      await show(t, Builder(builder: (context) => TextButton(onPressed: () => showTxnSheet(context, txn, details: _Details()), child: const Text('open'))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('txn-move-not')),
        200,
        scrollable: find.descendant(of: find.byType(TxnSheet), matching: find.byType(Scrollable)).first,
      );
      await t.pumpAndSettle();
      expect(find.text('Moved to North Bank ••3333, found by the matching money in and out. Neither spend nor income.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('txn-move-not')));
      await t.pumpAndSettle();
      expect(moves.calls, ['not d [c]']);
    });
  });

}
