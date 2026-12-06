// Every receipt, payment and person in this file is synthetic.
import 'dart:typed_data';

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
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/splits/item_split_sheet.dart';
import 'package:money_app/features/splits/split_editor.dart' show SplitEdit;
import 'package:money_app/preview/sample_item_split.dart';
import 'package:money_domain/money_domain.dart';

class _Splits implements SplitActions {
  final saved = <(String, TxnSplit)>[];
  var fail = false;
  Object? error;

  /// Like the ledger: a new name is remembered and its share gets an id.
  var assignIds = false;
  var _nextId = 40;

  /// The split as it reads back after the save.
  TxnSplit? readBack;
  @override
  People? get people => null;
  @override
  Paybacks? get paybacks => null;
  @override
  Groups? get groups => null;
  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async {
    if (error case final e?) throw e;
    if (fail) throw StateError('ledger busy');
    saved.add((txnId, split));
    readBack = !assignIds
        ? split
        : TxnSplit(
            totalMinor: split.totalMinor,
            method: split.method,
            yourMinor: split.yourMinor,
            shares: [for (final x in split.shares) SplitShare(x.name, x.amountMinor, personId: x.personId ?? _nextId++)],
            groupId: split.groupId,
          );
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

/// A payment's receipts for its sheet (thumbnails covered: privacy on).
class _Receipts extends ChangeNotifier implements ReceiptActions {
  _Receipts(this.items);
  @override
  final ItemSplits? items;
  @override
  Future<PaymentReceipts> receipts(String txnId) async => const PaymentReceipts(attached: [_photo]);
  @override
  Future<List<ReceiptImport>> importing(String txnId) async => const [];
  @override
  Future<bool> add(String txnId, ReceiptSource source) async => false;
  @override
  Future<Uint8List> bytes(ReceiptRef receipt) async => throw const ReceiptUnreadable();
  @override
  Future<ReceiptPdf> openPdf(ReceiptRef receipt) async => throw const ReceiptUnreadable();
  @override
  Future<RemovedReceipt?> remove(String txnId, ReceiptRef receipt) async => null;
  @override
  Future<bool> undoRemove(RemovedReceipt removed) async => false;
  @override
  Future<void> dismiss(ReceiptImport import) async {}
  @override
  Future<void> share(ReceiptRef receipt) async {}
}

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

  Future<void> open(
    WidgetTester t, {
    double text = 1,
    Brightness theme = Brightness.dark,
    bool settle = true,
    Txn? txn,
  }) async {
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
                    txn ?? _txn,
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
    await scrollTo(t, find.text('Dal makhani'));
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

  testWidgets('fix wave I3: a split changed by hand after the items: said plainly, Save becomes Replace split', (t) async {
    final record = ItemSplitRecord(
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
      // What these items saved: not the equal split now on the payment.
      split: 'you=29400|n:ravi=13500|p3=22000',
    );
    await items.keep('t1', record);
    await open(t);
    expect(find.text('You changed this split by hand after splitting it by items. Saving here replaces that split.'), findsOneWidget);
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-summary-n:ravi')));
    expect(find.text('Replace split'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('itemsplit-save')));
    await t.pumpAndSettle();
    // The new record stores what it saved, so reopening matches.
    final kept = (await items.assignment('t1'))!;
    expect(kept.split, splitFingerprint(splits.saved.single.$2));
  });

  testWidgets('fix wave I3: the split saved by these items: no notice, Save split', (t) async {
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
        split: splitFingerprint(_txn.split),
      ),
    );
    await open(t);
    expect(find.byKey(const ValueKey('itemsplit-changed')), findsNothing);
    expect(find.text('Save split'), findsOneWidget);
  });

  testWidgets('fix wave M3: editing a negative charge keeps its sign', (t) async {
    await seed(
      sampleFoodReading().copyWith(
        extras: const [
          ReceiptExtra(kind: ReceiptExtraKind.other, name: 'Packing', amountMinor: 1340),
          ReceiptExtra(kind: ReceiptExtraKind.other, name: 'Round off', amountMinor: -40),
        ],
      ),
    );
    await open(t);
    await scrollTo(t, find.byKey(const ValueKey('itemsplit-extra-1')));
    await t.tap(find.byKey(const ValueKey('itemsplit-extra-1')));
    await t.pumpAndSettle();
    expect(t.widget<Switch>(find.byKey(const ValueKey('line-takes-off'))).value, isTrue);
    await t.enterText(find.byKey(const ValueKey('line-name')), 'Rounding');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('line-done')));
    await t.pumpAndSettle();
    final r = t.state<ItemSplitSheetState>(find.byType(ItemSplitSheet)).reading!;
    expect((r.extras[1].name, r.extras[1].amountMinor), ('Rounding', -40));
    expect(checkReceipt(r, 64800).roundingMinor, 0);
  });

  testWidgets('fix wave M4: Read again and Start over from the items; an unknown currency confirmed as rupees', (t) async {
    await seed(sampleFoodReading().copyWith(currency: () => 'Rupaye'));
    await open(t);
    expect(find.text("This receipt isn't in rupees, so it can't be split against the payment."), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('itemsplit-rupees')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('itemsplit-balanced')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('itemsplit-start-over')));
    await t.pumpAndSettle();
    expect(t.state<ItemSplitSheetState>(find.byType(ItemSplitSheet)).reading!.items, isEmpty);
    await t.tap(find.byKey(const ValueKey('itemsplit-read-again')));
    await step(t);
    expect(job.starts, 1, reason: 'read again: the job');
    expect(find.text('Reading the receipt…'), findsOneWidget);
  });

  testWidgets('fix wave M5: the model mark only on what the model read', (t) async {
    await items.readings.save(
      ReceiptRead.waiting('t1', _photo, DateTime(2026, 12, 7))
          .done(sampleFoodReading(), ReceiptReadVia.textLines, DateTime(2026, 12, 7)),
    );
    await open(t);
    expect(find.byKey(const ValueKey('itemsplit-via-lines')), findsOneWidget);
    expect(find.byKey(const ValueKey('itemsplit-via-model')), findsNothing);
  });

  testWidgets('fix wave M6: a group refusal says why, as the split editor does', (t) async {
    await seed(sampleFoodReading());
    splits.error = const GroupProblem(GroupProblemKind.inAnotherGroup);
    await open(t);
    for (final i in [0, 1, 2]) {
      await scrollTo(t, find.byKey(ValueKey('itemsplit-$i-everyone')));
      await t.tap(find.byKey(ValueKey('itemsplit-$i-everyone')));
    }
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('itemsplit-save')));
    await t.pumpAndSettle();
    expect(find.text('That payment is in another group.'), findsOneWidget);
  });

  group('fix wave M7: "Split by items" on a payment\'s sheet', () {
    Future<void> sheet(WidgetTester t, Txn txn, {bool withSplits = true}) async {
      hidden.value = true;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: PrivacyMode(
            notifier: hidden,
            child: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showTxnSheet(context, txn, splits: withSplits ? splits : null, receipts: _Receipts(items)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    Finder button() => find.byKey(const ValueKey('receipt-split-items'), skipOffstage: false);

    Future<void> toReceipts(WidgetTester t) async {
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('receipts-t1'), skipOffstage: false),
        300,
        scrollable: find.descendant(of: find.byKey(const ValueKey('txn-sheet-list')), matching: find.byType(Scrollable)).first,
      );
      await t.pumpAndSettle();
    }

    testWidgets('a payment made: offered', (t) async {
      await sheet(t, _txn);
      await toReceipts(t);
      expect(button(), findsOneWidget);
    });

    testWidgets('money received, a transfer, or no splits here: not offered', (t) async {
      for (final (txn, withSplits) in [
        (Txn(id: 't1', at: DateTime(2026, 12, 7), title: 'Refund', amountMinor: 64800, category: Category.income, credit: true), true),
        (Txn(id: 't1', at: DateTime(2026, 12, 7), title: 'Card bill', amountMinor: 64800, category: Category.bills, transfer: true), true),
        (_txn, false),
      ]) {
        await t.pumpWidget(const SizedBox());
        await sheet(t, txn, withSplits: withSplits);
        await toReceipts(t);
        expect(find.byKey(const ValueKey('receipts-t1'), skipOffstage: false), findsOneWidget);
        expect(button(), findsNothing);
      }
    });
  });

  testWidgets('fix wave 2 R1: reopened after a save that gave a new name an id: no "changed by hand"', (t) async {
    await seed(sampleFoodReading());
    splits.assignIds = true;
    await open(t);
    for (final i in [0, 1, 2]) {
      await scrollTo(t, find.byKey(ValueKey('itemsplit-$i-everyone')));
      await t.tap(find.byKey(ValueKey('itemsplit-$i-everyone')));
    }
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('itemsplit-save')));
    await t.pumpAndSettle();
    // Ravi was a typed name: the ledger gave him an id.
    expect(splits.readBack!.shares.map((s) => s.personId), [3, 40]);
    final reloaded = Txn(
      id: _txn.id,
      at: _txn.at,
      title: _txn.title,
      amountMinor: _txn.amountMinor,
      category: _txn.category,
      split: splits.readBack,
    );
    await t.pumpWidget(const SizedBox());
    await open(t, txn: reloaded);
    expect(find.byKey(const ValueKey('itemsplit-changed')), findsNothing);
    expect(find.text('Save split'), findsOneWidget);
  });

  testWidgets('fix wave 2: Start over clears "Read by AI"; the busy card says when the receipt is read', (t) async {
    await seed(sampleFoodReading());
    await open(t);
    expect(find.textContaining('Read by AI from the photo'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('itemsplit-start-over')));
    await t.pumpAndSettle();
    expect(find.textContaining('Read by AI'), findsNothing);
    expect(find.byKey(const ValueKey('itemsplit-via-model')), findsNothing);
  });

  testWidgets('fix wave 2: waiting behind the model, the card tells the truth', (t) async {
    final busy = ItemSplits(store: kv, job: _BusyJob(), clock: () => DateTime(2026, 12, 7, 20));
    items = busy;
    await open(t, settle: false);
    expect(find.text('Waiting to read the receipt'), findsOneWidget);
    expect(
      find.text(
        'The model is reading your messages. While Money is open, the receipt is read when the model is free; '
        'otherwise the next time you open this.',
      ),
      findsOneWidget,
    );
  });
}

class _BusyJob implements ReceiptReadJob {
  @override
  Future<bool> start() async => false;
  @override
  Future<bool> running() async => false;
  @override
  Future<void> cancel() async {}
}
