import 'dart:math';

import 'package:money_domain/money_domain.dart';
import 'package:test/test.dart';

void main() {
  // A synthetic food-delivery order shaped like a Zomato/Swiggy receipt.
  Bill foodOrder() => const Bill(
        participants: ['me', 'a', 'b'],
        lines: [
          BillLine(
              id: 'paneer',
              amountMinor: 32000,
              taxRateBp: 500,
              weights: {'me': 1, 'a': 1}),
          BillLine(
              id: 'biryani',
              amountMinor: 28000,
              taxRateBp: 500,
              weights: {'b': 1}),
          BillLine(
              id: 'coke-x3',
              amountMinor: 18000,
              taxRateBp: 500,
              weights: {'me': 1, 'a': 1, 'b': 1}),
        ],
        adjustments: [
          BillAdjustment(
              kind: AdjustmentKind.tax,
              label: 'GST 5% (CGST+SGST)',
              amountMinor: 3900,
              onlyTaxRateBp: 500),
          BillAdjustment(
              kind: AdjustmentKind.deliveryFee,
              label: 'Delivery',
              amountMinor: 4000),
          BillAdjustment(
              kind: AdjustmentKind.platformFee,
              label: 'Platform fee',
              amountMinor: 1000,
              basis: AdjustmentBasis.equal),
          BillAdjustment(
              kind: AdjustmentKind.packaging,
              label: 'Packaging',
              amountMinor: 2000),
          BillAdjustment(
              kind: AdjustmentKind.discount,
              label: 'Coupon',
              amountMinor: -10000),
          BillAdjustment(
              kind: AdjustmentKind.tip,
              label: 'Tip',
              amountMinor: 2000,
              basis: AdjustmentBasis.assigned,
              assignedTo: 'me'),
        ],
      );

  test('food order: shares sum to the paid total, no mismatch', () {
    final r = splitBill(foodOrder(), paidTotalMinor: 80900);
    expect(r.billTotalMinor, 80900);
    expect(r.mismatchMinor, 0);
    expect(r.shares.values.fold<int>(0, (a, s) => a + s.totalMinor), 80900);

    // Item bases: me 22000, a 22000, b 34000.
    expect(r.shares['me']!.itemsMinor, 22000);
    expect(r.shares['a']!.itemsMinor, 22000);
    expect(r.shares['b']!.itemsMinor, 34000);

    // Coupon -100.00 over 22:22:34 -> b has the largest remainder.
    expect(r.shares['me']!.adjustmentsMinor[AdjustmentKind.discount], -2821);
    expect(r.shares['a']!.adjustmentsMinor[AdjustmentKind.discount], -2820);
    expect(r.shares['b']!.adjustmentsMinor[AdjustmentKind.discount], -4359);

    // Platform fee equal; tip only to me.
    expect(r.shares['me']!.adjustmentsMinor[AdjustmentKind.platformFee], 334);
    expect(r.shares['me']!.adjustmentsMinor[AdjustmentKind.tip], 2000);
    expect(r.shares['a']!.adjustmentsMinor[AdjustmentKind.tip], isNull);
  });

  test('mismatch against the paid amount is reported, not absorbed', () {
    final r = splitBill(foodOrder(), paidTotalMinor: 81000);
    expect(r.mismatchMinor, 100);
    expect(r.billTotalMinor, 80900);
  });

  test('mixed GST rates: tax totals land only on lines of that rate', () {
    const bill = Bill(
      participants: ['a', 'b'],
      lines: [
        BillLine(id: 'food', amountMinor: 10000, taxRateBp: 500, weights: {'a': 1}),
        BillLine(id: 'merch', amountMinor: 10000, taxRateBp: 1800, weights: {'b': 1}),
      ],
      adjustments: [
        BillAdjustment(kind: AdjustmentKind.tax, amountMinor: 500, onlyTaxRateBp: 500),
        BillAdjustment(kind: AdjustmentKind.tax, amountMinor: 1800, onlyTaxRateBp: 1800),
      ],
    );
    final r = splitBill(bill);
    expect(r.shareOf('a'), 10500);
    expect(r.shareOf('b'), 11800);
  });

  test('per-line tax follows line weights', () {
    const bill = Bill(participants: ['a', 'b'], lines: [
      BillLine(id: 'x', amountMinor: 1000, taxMinor: 51, weights: {'a': 2, 'b': 1}),
    ]);
    final r = splitBill(bill);
    expect(r.shares['a']!.lineTaxMinor + r.shares['b']!.lineTaxMinor, 51);
    expect(r.shareOf('a') + r.shareOf('b'), 1051);
  });

  test('no lines: equal split of a plain total (e.g. auto-split rent)', () {
    const bill = Bill(participants: ['me', 'roommate'], adjustments: [
      BillAdjustment(
          kind: AdjustmentKind.other,
          amountMinor: 2500001,
          basis: AdjustmentBasis.equal),
    ]);
    final r = splitBill(bill);
    expect(r.shareOf('me'), 1250001);
    expect(r.shareOf('roommate'), 1250000);
  });

  test('rejects invalid bills', () {
    expect(() => splitBill(const Bill(participants: [])),
        throwsA(isA<InvalidBill>()));
    expect(
        () => splitBill(const Bill(participants: ['a'], lines: [
              BillLine(id: 'x', amountMinor: 10, weights: {'z': 1}),
            ])),
        throwsA(isA<InvalidBill>()));
    expect(
        () => splitBill(const Bill(participants: ['a'], lines: [
              BillLine(id: 'x', amountMinor: -10, weights: {'a': 1}),
            ])),
        throwsA(isA<InvalidBill>()));
  });

  test('property: random bills always split exactly and deterministically', () {
    final rnd = Random(7);
    final kinds = AdjustmentKind.values;
    for (var i = 0; i < 2000; i++) {
      final ps = List.generate(1 + rnd.nextInt(6), (j) => 'p$j');
      final lines = List.generate(1 + rnd.nextInt(8), (j) {
        final who = ps.where((_) => rnd.nextBool()).toList();
        if (who.isEmpty) who.add(ps[rnd.nextInt(ps.length)]);
        return BillLine(
          id: 'l$j',
          amountMinor: 1 + rnd.nextInt(500000),
          taxMinor: rnd.nextInt(5000),
          taxRateBp: [500, 1200, 1800][rnd.nextInt(3)],
          weights: {for (final p in who) p: 1 + rnd.nextInt(4)},
        );
      });
      final adjustments = List.generate(rnd.nextInt(5), (j) {
        final basis =
            AdjustmentBasis.values[rnd.nextInt(AdjustmentBasis.values.length)];
        return BillAdjustment(
          kind: kinds[rnd.nextInt(kinds.length)],
          amountMinor: rnd.nextInt(20000) - 10000,
          basis: basis,
          assignedTo: basis == AdjustmentBasis.assigned
              ? ps[rnd.nextInt(ps.length)]
              : null,
        );
      });
      final bill =
          Bill(participants: ps, lines: lines, adjustments: adjustments);
      final r = splitBill(bill);
      final sum = r.shares.values.fold<int>(0, (a, s) => a + s.totalMinor);
      expect(sum, bill.totalMinor);
      final again = splitBill(bill);
      for (final p in ps) {
        expect(again.shareOf(p), r.shareOf(p));
      }
    }
  });
}
