import 'dart:async';

import 'package:money_domain/money_domain.dart';

import '../app/item_split.dart';
import '../app/kv.dart';
import '../app/snapshot.dart' show TxnSplit;

/// The sample food bill's reading (the made-up "Sample Kitchen" drawn by
/// `SampleReceipts`): it adds up to the sample payment, ₹648.
ReceiptReading sampleFoodReading() => const ReceiptReading(
  items: [
    ReceiptItem(name: 'Paneer tikka', amountMinor: 28000, qtyMilli: 1000, unitMinor: 28000),
    ReceiptItem(name: 'Dal makhani', amountMinor: 22000),
    ReceiptItem(name: 'Butter naan', amountMinor: 13500, qtyMilli: 3000, unitMinor: 4500),
  ],
  extras: [ReceiptExtra(kind: ReceiptExtraKind.other, name: 'Packing', amountMinor: 1300)],
  totalMinor: 64800,
  currency: 'INR',
);

/// The same bill read badly: one item missed and a quantity misread (the
/// mismatch screenshots).
ReceiptReading sampleMissedReading() => const ReceiptReading(
  items: [
    ReceiptItem(name: 'Paneer tikka', amountMinor: 28000, qtyMilli: 1000, unitMinor: 28000),
    ReceiptItem(name: 'Butter naan', amountMinor: 13500, qtyMilli: 2000, unitMinor: 4500),
  ],
  extras: [ReceiptExtra(kind: ReceiptExtraKind.other, name: 'Packing', amountMinor: 1300)],
  currency: 'INR',
);

/// The reading job for the preview: after [delay] every waiting receipt is
/// "read" as [reading] (by the model, it says); [never] leaves them waiting
/// (the reading screenshots).
class SampleReceiptReadJob implements ReceiptReadJob {
  SampleReceiptReadJob(
    this.store, {
    this.delay = const Duration(seconds: 2),
    this.never = false,
    ReceiptReading Function()? reading,
    this.done,
  }) : reading = reading ?? sampleFoodReading;

  final KeyValueStore store;
  final Duration delay;
  final bool never;
  final ReceiptReading Function() reading;
  final void Function()? done;
  Timer? _timer;

  @override
  Future<bool> start() async {
    if (never) return true;
    _timer ??= Timer(delay, () async {
      _timer = null;
      final log = ReceiptReadLog(store);
      for (final w in await log.waiting()) {
        await log.replace(w, w.done(reading(), ReceiptReadVia.vision, DateTime.now()));
      }
      done?.call();
    });
    return true;
  }

  @override
  Future<bool> running() async => never || _timer != null;

  @override
  Future<void> cancel() async {
    _timer?.cancel();
    _timer = null;
  }
}

/// The preview's item splits for `?open=` [open]: `itemsplit` (the bill
/// read, two items given out, the split since changed by hand), `itemsplit-summary` (all given out),
/// `itemsplit-mismatch` (read badly), `itemsplit-reading` (still reading);
/// otherwise nothing saved and a sample job that reads in two seconds.
Future<void> seedSampleItemSplits(
  ItemSplits items,
  String? open, {
  required String txnId,
  required String hash,
  TxnSplit? split,
}) async {
  final at = DateTime(2026, 12, 7, 20);
  switch (open) {
    case 'itemsplit' || 'itemsplit-summary':
      await items.readings.save(
        ReceiptRead(hash: hash, txnId: txnId, status: ReceiptReadStatus.done, at: at)
            .done(sampleFoodReading(), ReceiptReadVia.vision, at),
      );
      final all = open == 'itemsplit-summary';
      await items.saved.save(
        txnId,
        ItemSplitRecord(
          receiptHash: hash,
          paymentMinor: 64800,
          reading: sampleFoodReading(),
          people: const [ItemPerson('Asha'), ItemPerson('Ravi')],
          assigned: [
            {'you'},
            {'n:asha'},
            if (all) {'you', 'n:asha', 'n:ravi'} else <String>{},
          ],
          at: at,
          // Saved by these items (the summary screenshot shows no notice);
          // `itemsplit` shows the one for a split changed by hand.
          split: all ? splitFingerprint(split) : 'changed',
        ),
      );
    case 'itemsplit-mismatch':
      await items.readings.save(
        ReceiptRead(hash: hash, txnId: txnId, status: ReceiptReadStatus.done, at: at)
            .done(sampleMissedReading(), ReceiptReadVia.vision, at),
      );
    case 'itemsplit-reading':
      await items.readings.save(ReceiptRead(hash: hash, txnId: txnId, status: ReceiptReadStatus.waiting, at: at));
  }
}
