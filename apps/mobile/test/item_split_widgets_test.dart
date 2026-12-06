// Every receipt, payment and person in this file is synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/groups.dart';
import 'package:money_app/app/item_split.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/paybacks.dart';
import 'package:money_app/app/people.dart';
import 'package:money_app/app/receipts.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/split_actions.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/splits/item_split_sheet.dart';
import 'package:money_app/features/splits/split_editor.dart' show SplitEdit;
import 'package:money_app/preview/sample_item_split.dart';
import 'package:money_domain/money_domain.dart';

class _Splits implements SplitActions {
  final saved = <(String, TxnSplit)>[];
  var fail = false;
  @override
  People? get people => null;
  @override
  Paybacks? get paybacks => null;
  @override
  Groups? get groups => null;
  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async {
    if (fail) throw StateError('ledger busy');
    saved.add((txnId, split));
  }

  @override
  Future<void> deleteSplit(String txnId) async {}
  @override
  Future<void> settleShare(String txnId, String person, {required bool settled, int? personId}) async {}
  @override
  Future<ShareChange> payShare(String txnId, String person, int deltaMinor, {int? personId, int? expectedPaid, DateTime? at}) async =>
      throw StateError('no such share');
}

class _Job implements ReceiptReadJob {
  var starts = 0;
  var isRunning = false;
  @override
  Future<bool> start() async {
    starts++;
    isRunning = true;
    return true;
  }

  @override
  Future<bool> running() async => isRunning;
  @override
  Future<void> cancel() async => isRunning = false;
}

const _photo = ReceiptRef(hash: 'r1', mime: 'image/jpeg', size: 1000);

final _txn = Txn(
  id: 't1',
  at: DateTime(2026, 12, 7, 19, 42),
  title: 'Sample Kitchen',
  amountMinor: 64800,
  category: Category.food,
  split: const TxnSplit(
    totalMinor: 64800,
    method: SplitMethod.equal,
    yourMinor: 21600,
    shares: [SplitShare('Asha', 21600, personId: 3), SplitShare('Ravi', 21600)],
  ),
);

void main() {
  late MemoryKeyValueStore kv;
  late _Job job;
  late ItemSplits items;
  late _Splits splits;
  late ValueNotifier<bool> hidden;
  SplitEdit? result;

  setUp(() {
    kv = MemoryKeyValueStore();
    job = _Job();
    items = ItemSplits(store: kv, job: job, clock: () => DateTime(2026, 12, 7, 20));
    splits = _Splits();
    hidden = ValueNotifier(false);
    result = null;
  });

  Future<void> seed(ReceiptReading r) => items.readings.save(
    ReceiptRead.waiting('t1', _photo, DateTime(2026, 12, 7)).done(r, ReceiptReadVia.vision, DateTime(2026, 12, 7)),
  );

  Future<void> open(WidgetTester t, {double text = 1, Brightness theme = Brightness.dark, bool settle = true}) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(theme),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: PrivacyMode(
          notifier: hidden,
          child: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () async => result = await showItemSplit(
                    context,
                    _txn,
                    receipts: const [_photo],
                    items: items,
                    splits: splits,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    if (settle) {
      await t.pumpAndSettle();
    } else {
      // The reading's progress line never settles.
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }
  }

  /// While the progress line runs.
  Future<void> step(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> scrollTo(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(
      f,
      200,
      scrollable: find.descendant(of: find.byKey(const ValueKey('itemsplit-list')), matching: find.byType(Scrollable)).first,
    );
    await t.pumpAndSettle();
  }

  FilledButton save(WidgetTester t) => t.widget<FilledButton>(find.byKey(const ValueKey('itemsplit-save')));

  testWidgets('reading: asks the job once, shows progress; the saved reading appears when it ends', (t) async {
    await open(t, settle: false);
    expect(job.starts, 1);
    expect(find.text('Reading the receipt…'), findsOneWidget);
    expect(find.byKey(const ValueKey('itemsplit-save')), findsNothing, reason: 'nothing to save while reading');
    // The job saves its reading and ends.
    final w = (await items.reading('r1'))!;
    await items.readings.replace(w, w.done(sampleFoodReading(), ReceiptReadVia.vision, DateTime(2026, 12, 7, 20)));
    items.changed();
    await t.pumpAndSettle();
    expect(find.text('Paneer tikka'), findsOneWidget);
    expect(find.byKey(const ValueKey('itemsplit-balanced')), findsOneWidget);
    expect(find.textContaining('Read by AI from the photo'), findsOneWidget);
  });

  testWidgets('reading stopped: says so, offers Read again and entering the items', (t) async {
    await open(t, settle: false);
    await t.tap(find.byKey(const ValueKey('itemsplit-stop')));
    await t.pumpAndSettle();
    expect(find.text('Reading stopped.'), findsOneWidget);
    expect((await items.reading('r1'))!.status, ReceiptReadStatus.stopped);
    await t.tap(find.byKey(const ValueKey('itemsplit-again')));
    await step(t);
    expect(job.starts, 2);
    expect(find.text('Reading the receipt…'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('itemsplit-byhand')));
    await t.pumpAndSettle();
    expect(find.text('No items yet. Add them as the receipt lists them.'), findsWidgets);
  });

  testWidgets('a cached reading opens at once; the model does not run again', (t) async {
    await seed(sampleFoodReading());
    await open(t);
    expect(job.starts, 0);
    expect(find.text('Dal makhani'), findsOneWidget);
  });

  testWidgets('mismatch: plain words, the item flagged, Save off; fixing the lines balances it', (t) async {
    await seed(sampleMissedReading());
    await open(t);
    expect(find.text('Items and charges add up to ₹428 but the payment was ₹648.'), findsOneWidget);
    expect(save(t).onPressed, isNull);
    expect(find.text('Fix the lines above so the receipt adds up to the payment.'), findsOneWidget);

    // The naan's amount is right (3 of them): typing it again drops the misread quantity.
    await scrollTo(t, find.text('2 × ₹45 is ₹90, not ₹135.'));
    expect(find.text('2 × ₹45 is ₹90, not ₹135.'), findsOneWidget);
    await t.tap(find.text('Butter naan'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('line-amount')), '135');
    await t.tap(find.byKey(const ValueKey('line-done')));
    await t.pumpAndSettle();
    expect(find.text('2 × ₹45 is ₹90, not ₹135.'), findsNothing);
    // The missed item, added by hand.
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-add-item')));
    await t.tap(find.byKey(const ValueKey('itemsplit-add-item')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('line-name')), 'Dal makhani');
    await t.enterText(find.byKey(const ValueKey('line-amount')), '₹220');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('line-done')));
    await t.pumpAndSettle();
    // Back to the top (a drag down there would close the sheet).
    t.state<ScrollableState>(
      find.descendant(of: find.byKey(const ValueKey('itemsplit-list')), matching: find.byType(Scrollable)).first,
    ).position.jumpTo(0);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('itemsplit-balanced')), findsOneWidget);
    expect(find.text('3 items have nobody yet.'), findsOneWidget, reason: 'balanced, but nobody assigned yet');
  });

  testWidgets('assign and save: the same split records as a manual split by amounts, the items kept', (t) async {
    await seed(sampleFoodReading());
    await open(t);
    expect(save(t).onPressed, isNull);
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-0-you')));
    await t.tap(find.byKey(const ValueKey('itemsplit-0-you')));
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-1-p3')));
    await t.tap(find.byKey(const ValueKey('itemsplit-1-p3')));
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-2-everyone')));
    await t.tap(find.byKey(const ValueKey('itemsplit-2-everyone')));
    await t.pumpAndSettle();
    expect(find.text('Shared by 3: about ₹45 each'), findsOneWidget);
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-summary-you')));
    expect(find.byKey(const ValueKey('itemsplit-summary-p3')), findsOneWidget);
    expect(save(t).onPressed, isNotNull);
    await t.tap(find.byKey(const ValueKey('itemsplit-save')));
    await t.pumpAndSettle();

    expect(result, SplitEdit.saved);
    final (id, split) = splits.saved.single;
    expect(id, 't1');
    final expected = splitByItems(
      sampleFoodReading(),
      64800,
      participants: ['you', 'p3', 'n:ravi'],
      assigned: [
        {'you'},
        {'p3'},
        {'you', 'p3', 'n:ravi'},
      ],
    );
    // What the split editor saves for amounts typed by hand.
    final manual = splitByAmounts(64800, [expected.byPerson['p3']!, expected.byPerson['n:ravi']!]);
    expect(split.method, SplitMethod.amounts);
    expect(split.totalMinor, 64800);
    expect(split.parts, manual);
    expect([for (final s in split.shares) (s.name, s.personId)], [('Asha', 3), ('Ravi', null)]);
    expect(() => checkSplit(64800, split.parts), returnsNormally);
    final kept = (await items.assignment('t1'))!;
    expect(kept.receiptHash, 'r1');
    expect(kept.assigned, [
      {'you'},
      {'p3'},
      {'you', 'p3', 'n:ravi'},
    ]);
  });

  testWidgets('reopened: the items as assigned, no reading again', (t) async {
    await items.keep(
      't1',
      ItemSplitRecord(
        receiptHash: 'r1',
        paymentMinor: 64800,
        reading: sampleFoodReading(),
        people: const [ItemPerson('Asha', personId: 3), ItemPerson('Ravi')],
        assigned: [
          {'you'},
          {'p3'},
          {'n:ravi'},
        ],
        at: DateTime(2026, 12, 7),
      ),
    );
    await open(t);
    expect(job.starts, 0);
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-summary-n:ravi')));
    expect(save(t).onPressed, isNotNull);
  });

  testWidgets('someone with nothing is left out; only the owner: not saved', (t) async {
    await seed(sampleFoodReading());
    await open(t);
    for (final i in [0, 1, 2]) {
      await scrollTo(t, find.byKey(ValueKey('itemsplit-$i-you')));
      await t.tap(find.byKey(ValueKey('itemsplit-$i-you')));
    }
    await t.pumpAndSettle();
    expect(find.text('Give at least one item to someone else.'), findsOneWidget);
    expect(save(t).onPressed, isNull);
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-1-n:ravi')));
    await t.tap(find.byKey(const ValueKey('itemsplit-1-n:ravi')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('itemsplit-save')));
    await t.pumpAndSettle();
    expect([for (final s in splits.saved.single.$2.shares) s.name], ['Ravi'], reason: 'Asha had nothing');
  });

  testWidgets('a failed save keeps the sheet and says so', (t) async {
    await seed(sampleFoodReading());
    splits.fail = true;
    await open(t);
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-2-everyone')));
    for (final i in [0, 1, 2]) {
      await scrollTo(t, find.byKey(ValueKey('itemsplit-$i-everyone')));
      await t.tap(find.byKey(ValueKey('itemsplit-$i-everyone')));
    }
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('itemsplit-save')));
    await t.pumpAndSettle();
    expect(find.text("Couldn't save the split. Try again."), findsOneWidget);
    expect(result, isNull);
    expect(await items.assignment('t1'), isNull);
  });

  testWidgets('privacy mode masks amounts in sentences', (t) async {
    await seed(sampleMissedReading());
    hidden.value = true;
    await open(t);
    expect(find.text('Items and charges add up to ₹••• but the payment was ₹•••.'), findsOneWidget);
  });

  testWidgets('large text: fits, targets stay 48 px', (t) async {
    await seed(sampleFoodReading());
    await open(t, text: 2, theme: Brightness.light);
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byKey(const ValueKey('itemsplit-save'))).height, greaterThanOrEqualTo(48));
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-2-everyone')));
    expect(t.getSize(find.byKey(const ValueKey('itemsplit-2-everyone'))).height, greaterThanOrEqualTo(48));
    expect(t.takeException(), isNull);
  });
}
