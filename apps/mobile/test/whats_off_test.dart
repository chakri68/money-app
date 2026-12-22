// All messages, payees and amounts in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/message_fixes.dart';
import 'package:money_app/app/model_notes.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/review_actions.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/features/activity/activity_tip.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/review/review_page.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_app/preview/sample_source.dart';

const body = 'Synthetic: Rs.1,250.00 debited from a/c **4321 to TESTMART on 01-12-26.';

Txn txn({String id = 'txn:1', DateTime? at, int amountMinor = 125000, String? payee = 'TESTMART', TxnSource source = TxnSource.ai}) =>
    Txn(
      id: id,
      at: at ?? DateTime(2026, 12, 1, 10),
      title: 'Testmart',
      payee: payee,
      amountMinor: amountMinor,
      category: Category.shopping,
      account: 'Test Bank ••4321',
      source: source,
      verified: true,
    );

class Details implements TxnDetailSource {
  Details({this.decisions = const []});
  final List<TxnDecision> decisions;

  @override
  Future<TxnDetail> detail(String txnId) async => TxnDetail(
    messages: [
      LinkedMessage(
        at: DateTime(2026, 12, 1, 10),
        sender: 'XX-TESTBK',
        institution: 'Test Bank',
        kind: MessageKind.sms,
        reader: TxnSource.ai,
        body: body,
        messageId: 'sms:7',
      ),
    ],
    decisions: decisions,
  );
}

class Decisions implements ReviewActions {
  final log = <String>[];
  bool fail = false;

  @override
  Future<void> settle(String messageId, Settlement settlement) async {
    if (fail) throw StateError('no ledger');
    log.add('settle $messageId $settlement');
  }

  @override
  Future<void> undo(String messageId) async => log.add('undo $messageId');
}

class Fixes implements MessageFixes {
  Fixes({this.notes});
  final asked = <String>[];

  @override
  final ModelNotes? notes;

  @override
  bool canFix(String messageId) => messageId.startsWith('sms:');

  @override
  Future<FormatFixed?> fixFormat(BuildContext context, String messageId) async {
    asked.add(messageId);
    return const FormatFixed(messages: 14);
  }
}

class Jobs implements NotesJobs {
  var rereads = 0;
  @override
  Future<void> cancelTry() async {}
  @override
  Future<bool> startReread() async {
    rereads++;
    return true;
  }

  @override
  Future<bool> startTry() async => true;
  @override
  Future<bool> tryRunning() async => false;
}

void main() {
  tearDown(() => activeFixes = null);

  group('readMarks', () {
    test('marks the amount with its currency word, the payee and the account', () {
      final marks = readMarks(body, txn());
      String text(ReadField f) {
        final m = marks.firstWhere((m) => m.field == f);
        return body.substring(m.start, m.end);
      }

      expect(text(ReadField.amount), 'Rs.1,250.00');
      expect(text(ReadField.payee), 'TESTMART');
      expect(text(ReadField.account), '**4321');
      expect(marks.map((m) => m.start), orderedEquals([...marks.map((m) => m.start)]..sort()));
    });

    test('prefers a number with a currency word; leaves out what is not in the text', () {
      const text = 'Ref 500 then INR 500 paid. Avl bal 9,000.';
      final marks = readMarks(text, txn(amountMinor: 50000, payee: null));
      final at = text.indexOf('INR');
      expect(marks, [ReadMark(ReadField.amount, at, at + 'INR 500'.length)]);
    });

    test('never marks digits inside a longer number or word', () {
      expect(readMarks('Code A1250 sent', txn(amountMinor: 125000, payee: null)), isEmpty);
    });
  });

  test('duplicate candidates: same amount and direction, near in time, closest first', () {
    final me = txn();
    final near = txn(id: 'txn:2', at: DateTime(2026, 12, 1, 11));
    final far = txn(id: 'txn:3', at: DateTime(2026, 12, 3, 10));
    final tooFar = txn(id: 'txn:4', at: DateTime(2026, 12, 9));
    final other = txn(id: 'txn:5', amountMinor: 9900);
    expect(duplicateCandidates(me, [far, me, tooFar, near, other]).map((t) => t.id), ['txn:2', 'txn:3']);
  });

  test('settleMessages settles each message; Undo puts back what was decided before', () async {
    final d = Decisions();
    final detail = TxnDetail(
      messages: const [
        LinkedMessage(sender: 's', kind: MessageKind.sms, reader: TxnSource.ai, messageId: 'sms:1'),
        LinkedMessage(sender: 's', kind: MessageKind.sms, reader: TxnSource.ai, messageId: 'sms:2'),
        LinkedMessage(sender: 'You', kind: MessageKind.manual, reader: TxnSource.manual, messageId: 'manual:3'),
      ],
      decisions: const [TxnDecision(messageId: 'sms:2', kind: SettleKind.sameAs)],
    );
    final undo = await settleMessages(d, 'txn:9', detail, const Settlement.notPayment());
    expect(d.log, ['settle sms:1 Settlement(notPayment)', 'settle sms:2 Settlement(notPayment)']);
    d.log.clear();
    await undo();
    expect(d.log, ['settle sms:2 Settlement(sameAs, txn:9)', 'undo sms:1']);
  });

  test('wording: how it was read, the note to finish, a learned format', () {
    expect(howRead(TxnSource.rule, verified: true), 'Read using a format you set up.');
    expect(howRead(TxnSource.parser, verified: false), 'Read by the app\'s built-in reader.');
    expect(notePrefill(payee: 'Testmart'), 'Payments to Testmart are ');
    expect(notePrefill(payee: ' ', credit: true, sender: 'Test Bank'), 'Messages from Test Bank like this are ');
    expect(const FormatFixed(messages: 14).said, 'Saved. 14 similar messages are being read again this way.');
    expect(const FormatFixed(messages: 1).said, isNot(contains('1 similar')));
  });

  group('the payment sheet', () {
    void phone(WidgetTester t) {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
    }

    Future<void> open(WidgetTester t, {ReviewActions? decisions, List<Txn> payments = const [], Details? details}) async {
      phone(t);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showTxnSheet(
                  context,
                  txn(),
                  details: details ?? Details(),
                  decisions: decisions,
                  payments: payments,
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

    Future<void> tapKey(WidgetTester t, String key) async {
      final f = find.byKey(ValueKey(key));
      await t.scrollUntilVisible(
        f,
        200,
        scrollable: find.descendant(of: find.byType(TxnSheet), matching: find.byType(Scrollable)).first,
      );
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    testWidgets('shows where it came from, with how it was read', (t) async {
      await open(t);
      expect(find.text("From your bank's message"), findsOneWidget);
      expect(find.text('Read by the AI model, and checked against the message.'), findsOneWidget);
      expect(find.text('Payee'), findsOneWidget, reason: 'the key to the marks');
    });

    testWidgets("Something wrong? lists the fixes; Not a payment hides it, with Undo", (t) async {
      final d = Decisions();
      activeFixes = Fixes();
      await open(t, decisions: d);
      await tapKey(t, 'txn-whats-off');
      expect(find.text("What's off?"), findsOneWidget);
      for (final c in [OffChoice.wrongDetails, OffChoice.notPayment, OffChoice.duplicate]) {
        expect(find.byKey(ValueKey('off-${c.name}')), findsOneWidget, reason: c.name);
      }
      // No notes here (Fixes without notes): no "Something else".
      expect(find.byKey(const ValueKey('off-tellAi')), findsNothing);
      await t.tap(find.byKey(const ValueKey('off-notPayment')));
      await t.pumpAndSettle();
      expect(d.log, ['settle sms:7 Settlement(notPayment)']);
      expect(find.byType(TxnSheet), findsNothing, reason: 'the sheet closes');
      expect(find.text('Hidden: not a payment.'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(d.log.last, 'undo sms:7');
    });

    testWidgets('a failed hide says so and keeps the sheet', (t) async {
      final d = Decisions()..fail = true;
      activeFixes = Fixes();
      await open(t, decisions: d);
      await tapKey(t, 'txn-whats-off');
      await t.tap(find.byKey(const ValueKey('off-notPayment')));
      await t.pumpAndSettle();
      expect(find.byType(TxnSheet), findsOneWidget);
      expect(find.text("Couldn't change it. Try again."), findsOneWidget);
    });

    testWidgets('Delete asks why; Duplicate counts it once with the payment picked', (t) async {
      final d = Decisions();
      final twin = txn(id: 'txn:2', at: DateTime(2026, 12, 1, 10, 5));
      await open(t, decisions: d, payments: [txn(), twin]);
      await tapKey(t, 'txn-delete');
      expect(find.text('Why delete it?'), findsOneWidget);
      // Without fixes: no "Wrong details".
      expect(find.byKey(const ValueKey('off-wrongDetails')), findsNothing);
      await t.tap(find.byKey(const ValueKey('off-duplicate')));
      await t.pumpAndSettle();
      expect(find.text('Same payment as…'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('dup-txn:2')));
      await t.pumpAndSettle();
      expect(d.log, ['settle sms:7 Settlement(sameAs, txn:2)']);
      expect(find.text('Counted once, with Testmart.'), findsOneWidget);
    });

    testWidgets('Delete, wrong details: the format fixer on its message, and what it learned', (t) async {
      final fixes = Fixes();
      activeFixes = fixes;
      await open(t, decisions: Decisions());
      await tapKey(t, 'txn-delete');
      expect(find.text('Wrong details'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('off-wrongDetails')));
      await t.pumpAndSettle();
      expect(fixes.asked, ['sms:7']);
      expect(
        find.text('Saved. 14 similar messages are being read again this way.'),
        findsOneWidget,
      );
    });

    testWidgets('Something else: a note for the AI, started for this payee, saved and re-read', (t) async {
      final kv = MemoryKeyValueStore();
      final jobs = Jobs();
      final notes = ModelNotes(prefs: Prefs(kv), store: kv, jobs: jobs);
      activeFixes = Fixes(notes: notes);
      await open(t, decisions: Decisions());
      await tapKey(t, 'txn-whats-off');
      await t.tap(find.byKey(const ValueKey('off-tellAi')));
      await t.pumpAndSettle();
      final field = find.byKey(const ValueKey('model-note-text'));
      expect(t.widget<TextField>(field).controller!.text, 'Payments to Testmart are ');
      await t.enterText(field, 'Payments to Testmart are groceries');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('model-note-done')));
      await t.pumpAndSettle();
      expect(await notes.saved(), ['Payments to Testmart are groceries']);
      expect(jobs.rereads, 1);
      expect(find.byKey(const ValueKey('txn-fix-said')), findsOneWidget);
    });

    testWidgets('decisions show under the message with Undo', (t) async {
      await open(
        t,
        decisions: Decisions(),
        details: Details(decisions: const [TxnDecision(messageId: 'sms:7', kind: SettleKind.payment)]),
      );
      expect(find.text('Decided by you'), findsOneWidget);
    });
  });

  testWidgets('Review offers the same fixes, in the same words', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    activeFixes = Fixes();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ReviewPage(
            items: const [ReviewItem(id: 'sms:21', kind: ReviewKind.check, title: 'Unsure', detail: 'd')],
            actions: Decisions(),
            messages: _Messages(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('review-whats-off-sms:21')));
    await t.pumpAndSettle();
    expect(find.text("What's off?"), findsOneWidget);
    expect(find.text(OffChoice.wrongDetails.label), findsOneWidget);
    expect(find.text(OffChoice.notPayment.label), findsWidgets);
    await t.tap(find.byKey(const ValueKey('off-wrongDetails')));
    await t.pumpAndSettle();
    expect(find.text('Saved. 14 similar messages are being read again this way.'), findsOneWidget);
  });

  group("Activity's tip", () {
    Future<Prefs> show(WidgetTester t, {bool seen = false}) async {
      final kv = MemoryKeyValueStore({if (seen) Prefs.activityTipSeen.key: Prefs.activityTipSeen.encode(true)!});
      final prefs = Prefs(kv);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: TransactionsPage(txns: [txn()], prefs: prefs, now: DateTime(2026, 12, 2))),
        ),
      );
      await t.pumpAndSettle();
      return prefs;
    }

    testWidgets('shows once; closing it is remembered', (t) async {
      final prefs = await show(t);
      expect(find.text(ActivityTip.text), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('activity-tip-close')));
      await t.pumpAndSettle();
      expect(find.text(ActivityTip.text), findsNothing);
      expect(await prefs.read(Prefs.activityTipSeen), isTrue);
    });

    testWidgets('not shown once dismissed', (t) async {
      await show(t, seen: true);
      expect(find.text(ActivityTip.text), findsNothing);
    });
  });

  testWidgets('preview: a payment marked not a payment leaves Activity; Undo brings it back', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const PreviewApp(state: SampleState.data));
    await t.pumpAndSettle();
    await t.tap(find.text('Activity'));
    await t.pumpAndSettle();
    final rapido = find.descendant(of: find.byType(TransactionsPage), matching: find.text('Rapido'));
    expect(rapido, findsOneWidget);
    await t.tap(rapido);
    await t.pumpAndSettle();
    final del = find.byKey(const ValueKey('txn-delete'));
    await t.scrollUntilVisible(
      del,
      200,
      scrollable: find.descendant(of: find.byType(TxnSheet), matching: find.byType(Scrollable)).first,
    );
    await t.pumpAndSettle();
    await t.tap(del);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('off-notPayment')));
    await t.pumpAndSettle();
    // Its payee has others: which ones. This one only.
    await t.tap(find.byKey(const ValueKey('scope-thisOne')));
    await t.pumpAndSettle();
    expect(rapido, findsNothing);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(rapido, findsOneWidget);
  });
}

class _Messages implements MessageReader {
  @override
  Future<LinkedMessage?> message(String messageId) async =>
      const LinkedMessage(sender: 'XX-TESTBK', kind: MessageKind.sms, reader: TxnSource.parser, body: 'Synthetic text');
}
