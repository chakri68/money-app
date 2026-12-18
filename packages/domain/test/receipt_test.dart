// Every receipt here is synthetic: made-up shops, items and amounts.
import 'dart:convert';
import 'dart:math';

import 'package:money_domain/money_domain.dart';
import 'package:test/test.dart';

ReceiptItem item(String name, int amount, {int? qty, int? unit}) =>
    ReceiptItem(name: name, amountMinor: amount, qtyMilli: qty, unitMinor: unit);

void main() {
  group('receiptAmount', () {
    test('numbers and text as written', () {
      expect(receiptAmount(1180), 118000);
      expect(receiptAmount(1180.5), 118050);
      expect(receiptAmount(0.1), 10);
      expect(receiptAmount('1,180.00'), 118000);
      expect(receiptAmount('₹ 1,18,000'), 11800000);
      expect(receiptAmount('Rs.1180'), 118000);
      expect(receiptAmount('INR 75.5'), 7550);
      expect(receiptAmount('-50'), -5000);
      expect(receiptAmount('(50.00)'), -5000);
      expect(receiptAmount('.5'), 50);
    });

    test('fix wave M1: Indian forms, brackets, no wrapping', () {
      expect(receiptAmount('1180/-'), 118000);
      expect(receiptAmount('₹1,180/-'), 118000);
      expect(receiptAmount('INR1180'), 118000);
      expect(receiptAmount('Rs.1,180.50'), 118050);
      expect(receiptAmount('rs 75'), 7500);
      expect(receiptAmount('(-50)'), -5000, reason: 'brackets and a minus: taken off once');
      expect(receiptAmount('(50)'), -5000);
      // 184467440737095517 × 100 wraps to 84 in 64 bits: refused, never ₹0.84.
      expect(receiptAmount(184467440737095517), isNull);
      expect(receiptAmount(maxAbsMinor ~/ 100), maxAbsMinor);
      expect(receiptAmount(maxAbsMinor ~/ 100 + 1), isNull);
      expect(readReceiptAnswer('{"items":[{"name":"A","amount":184467440737095517}]}'), isNull);
    });

    test('not amounts', () {
      expect(receiptAmount(null), isNull);
      expect(receiptAmount(''), isNull);
      expect(receiptAmount('free'), isNull);
      expect(receiptAmount('12.345'), isNull);
      expect(receiptAmount(12.345), isNull);
      expect(receiptAmount(double.nan), isNull);
      expect(receiptAmount('1.2.3'), isNull);
      expect(receiptAmount(true), isNull);
    });

    test('a struck-through price before the one charged gives the last', () {
      expect(receiptCharged('₹15 ₹10'), 1000);
      expect(receiptCharged('₹15.00 ₹10.00'), 1000);
      expect(receiptCharged('350.00 300.00'), 30000);
      expect(receiptCharged('Rs.1,200 Rs.999'), 99900);
      // One amount, however written, is read as before.
      expect(receiptCharged('₹ 1,18,000'), 11800000);
      expect(receiptCharged('1 180'), 118000);
      expect(receiptCharged(10), 1000);
      // Words between the prices: not a pair, not an amount.
      expect(receiptCharged('₹15 then ₹10'), isNull);
      expect(receiptCharged('free'), isNull);
    });

    test('quantities in thousandths', () {
      expect(receiptQuantity(2), 2000);
      expect(receiptQuantity('0.5'), 500);
      expect(receiptQuantity(1.25), 1250);
      expect(receiptQuantity('0'), isNull);
      expect(receiptQuantity('two'), isNull);
    });
  });

  group('readReceiptAnswer (the model, read strictly)', () {
    const answer = '''
Here it is:
```json
{"items": [
  {"name": "Paneer tikka", "qty": 1, "unit_price": "320.00", "amount": "320.00"},
  {"name": "Butter naan", "qty": 4, "unit_price": 60, "amount": 240},
  {"name": "Lime soda", "qty": "2", "unit_price": "90", "amount": "180"}
 ],
 "subtotal": "740.00",
 "tax_lines": [{"name": "CGST 2.5%", "amount": "18.50"}, {"name": "SGST 2.5%", "amount": "18.50"}],
 "service_charge": "37.00", "tip": null, "discount": "50", "total": "764.00", "currency": "INR"}
```''';

    test('a fenced answer gives items, extras, subtotal and total', () {
      final r = readReceiptAnswer(answer)!;
      expect(r.items, [
        item('Paneer tikka', 32000, qty: 1000, unit: 32000),
        item('Butter naan', 24000, qty: 4000, unit: 6000),
        item('Lime soda', 18000, qty: 2000, unit: 9000),
      ]);
      expect(r.extras, [
        const ReceiptExtra(kind: ReceiptExtraKind.tax, name: 'CGST 2.5%', amountMinor: 1850),
        const ReceiptExtra(kind: ReceiptExtraKind.tax, name: 'SGST 2.5%', amountMinor: 1850),
        const ReceiptExtra(kind: ReceiptExtraKind.service, amountMinor: 3700),
        const ReceiptExtra(kind: ReceiptExtraKind.discount, amountMinor: -5000),
      ]);
      expect(r.subtotalMinor, 74000);
      expect(r.totalMinor, 76400);
      expect(r.inRupees, isTrue);
      expect(checkReceipt(r, 76400).balanced, isTrue);
    });

    test('a discount written negative is still taken off once', () {
      final r = readReceiptAnswer('{"items":[{"name":"A","amount":100}],"discount":"-10","total":90}')!;
      expect(r.extras.single.amountMinor, -1000);
      expect(checkReceipt(r, 9000).balanced, isTrue);
    });

    test('a round off among the tax lines is a signed charge', () {
      final r = readReceiptAnswer('{"items":[{"name":"A","amount":"99.60"}],"tax_lines":[{"name":"Round off","amount":"0.40"}],"total":100}')!;
      expect(r.extras.single.kind, ReceiptExtraKind.other);
      expect(r.linesMinor, 10000);
    });

    test('an item without a name keeps an empty name; nothing is invented', () {
      final r = readReceiptAnswer('{"items":[{"amount":"50"},{"name":"  Tea   cup ","amount":"20"}]}')!;
      expect(r.items.map((i) => i.name), ['', 'Tea cup']);
      expect(r.extras, isEmpty);
      expect(r.subtotalMinor, isNull);
      expect(r.totalMinor, isNull);
    });

    test('unusable answers', () {
      for (final bad in [
        '',
        'no receipt here',
        '[]',
        '{"items": []}',
        '{"items": "lots"}',
        '{"items": [{"name": "A"}]}',
        '{"items": [{"name": "A", "amount": "abc"}]}',
        '{"items": [{"name": "A", "amount": 10}], "total": "lots"}',
        '{"items": [{"name": "A", "amount": 10}], "tax_lines": "5%"}',
        '{"items": [{"name": "A", "amount": 10}], "tip": "some"}',
        '{"items": [1, 2]}',
        '{"items": [{"name": "A", "amount": 10}',
      ]) {
        expect(readReceiptAnswer(bad), isNull, reason: bad);
      }
    });

    test('too many items is unusable', () {
      final many = jsonEncode({
        'items': [for (var i = 0; i <= receiptMaxItems; i++) {'name': 'x$i', 'amount': 1}],
      });
      expect(readReceiptAnswer(many), isNull);
    });

    test('never throws on random input', () {
      final rnd = Random(7);
      const alphabet = '{}[]":,0123456789.-abcitemsamountnametotal₹ ';
      for (var n = 0; n < 2000; n++) {
        final s = String.fromCharCodes([
          for (var i = 0; i < rnd.nextInt(80); i++) alphabet.codeUnitAt(rnd.nextInt(alphabet.length)),
        ]);
        expect(() => readReceiptAnswer(s), returnsNormally);
      }
    });

    test('a long name is cut', () {
      final r = readReceiptAnswer(jsonEncode({
        'items': [{'name': 'x' * 200, 'amount': 1}],
      }))!;
      expect(r.items.single.name.length, receiptMaxName);
    });
  });

  group('checkReceipt', () {
    final base = ReceiptReading(
      items: [item('Pizza', 50000, qty: 1000, unit: 50000), item('Pasta', 40000, qty: 2000, unit: 20000)],
      extras: const [
        ReceiptExtra(kind: ReceiptExtraKind.tax, amountMinor: 4500),
        ReceiptExtra(kind: ReceiptExtraKind.service, amountMinor: 4500),
        ReceiptExtra(kind: ReceiptExtraKind.tip, amountMinor: 2000),
        ReceiptExtra(kind: ReceiptExtraKind.discount, amountMinor: -5000),
      ],
      subtotalMinor: 90000,
      totalMinor: 96000,
    );

    test('balanced: items, subtotal, taxes, service, tip, discount, total and payment agree', () {
      final c = checkReceipt(base, 96000);
      expect(c.balanced, isTrue);
      expect(c.roundingMinor, 0);
    });

    test('a rupee of rounding either way is balanced and shown', () {
      expect(checkReceipt(base, 96100).balanced, isTrue);
      expect(checkReceipt(base, 96100).roundingMinor, 100);
      expect(checkReceipt(base, 95900).roundingMinor, -100);
      expect(checkReceipt(base, 96101).balanced, isFalse);
    });

    test('the payment differs: "Items add up to … but the payment was …"', () {
      final c = checkReceipt(base, 124000);
      expect(c.balanced, isFalse);
      expect(c.issues, [const ReceiptIssue(ReceiptIssueKind.payment, expectedMinor: 124000, foundMinor: 96000)]);
    });

    test('an item whose quantity × price is not its amount is named', () {
      final r = base.copyWith(items: [base.items[0], item('Pasta', 40000, qty: 3000, unit: 20000)]);
      final c = checkReceipt(r, 96000);
      expect(c.issues, [const ReceiptIssue(ReceiptIssueKind.itemMath, item: 1, expectedMinor: 60000, foundMinor: 40000)]);
      expect(c.about(1), hasLength(1));
      expect(c.about(0), isEmpty);
    });

    test('quantity × price within a rupee passes (0.5 kg at 99.99)', () {
      final r = ReceiptReading(items: [item('Grapes', 5000, qty: 500, unit: 9999)]);
      expect(checkReceipt(r, 5000).balanced, isTrue);
    });

    test('a missed item shows as items against the subtotal', () {
      final r = base.copyWith(items: [base.items[0]]);
      final c = checkReceipt(r, 96000);
      expect(c.has(ReceiptIssueKind.subtotal), isTrue);
      expect(c.issues.first, const ReceiptIssue(ReceiptIssueKind.subtotal, expectedMinor: 90000, foundMinor: 50000));
      expect(c.has(ReceiptIssueKind.total), isTrue);
    });

    test('lines against a printed total', () {
      final r = base.copyWith(totalMinor: () => 99000);
      final c = checkReceipt(r, 99000);
      expect(c.issues, [const ReceiptIssue(ReceiptIssueKind.total, expectedMinor: 99000, foundMinor: 96000)]);
    });

    test('missing subtotal and total: the lines must be the payment', () {
      final r = base.copyWith(subtotalMinor: () => null, totalMinor: () => null);
      expect(checkReceipt(r, 96000).balanced, isTrue);
      expect(checkReceipt(r, 97000).issues.single.kind, ReceiptIssueKind.payment);
    });

    test('a printed total within a rupee of both, lines two rupees off: not balanced', () {
      final r = ReceiptReading(items: [item('A', 10000)], totalMinor: 10100);
      expect(checkReceipt(r, 10200).balanced, isFalse);
      expect(checkReceipt(r, 10200).issues.single.kind, ReceiptIssueKind.payment);
    });

    test('no items, negative items, another currency', () {
      expect(checkReceipt(const ReceiptReading(), 100).has(ReceiptIssueKind.noItems), isTrue);
      final neg = ReceiptReading(items: [item('A', 1000), item('Return', -500)]);
      expect(checkReceipt(neg, 500).about(1).single.kind, ReceiptIssueKind.badItem);
      final usd = ReceiptReading(items: [item('A', 1000)], currency: 'USD');
      expect(checkReceipt(usd, 1000).has(ReceiptIssueKind.currency), isTrue);
      expect(ReceiptReading(items: [item('A', 1)], currency: 'Rs.').inRupees, isTrue);
      expect(ReceiptReading(items: [item('A', 1)], currency: '₹').inRupees, isTrue);
    });

    test('an edited amount drops the printed quantity and price', () {
      final i = item('Pasta', 40000, qty: 3000, unit: 20000);
      expect(i.edited(amountMinor: 60000).qtyMilli, isNull);
      expect(i.edited(name: 'Penne').qtyMilli, 3000);
      expect(i.edited(name: 'Penne', amountMinor: 40000).qtyMilli, 3000, reason: 'same amount: kept');
      expect(i.edited(amountMinor: 40000, confirmed: true).qtyMilli, isNull, reason: 'a flagged line confirmed');
    });

    test('a reading survives JSON', () {
      expect(ReceiptReading.fromJson(jsonDecode(jsonEncode(base.toJson()))), base);
      expect(ReceiptReading.fromJson({'items': 'x'}), isNull);
    });

    test('logs never carry names', () {
      expect('${item('Secret dish', 1)}', isNot(contains('Secret')));
    });
  });

  group('splitByItems', () {
    test('items to their people, extras pro rata, sums exactly to the payment', () {
      // You: pizza 500; A: pasta 400; shared garlic bread 100 three ways.
      final r = ReceiptReading(
        items: [item('Pizza', 50000), item('Pasta', 40000), item('Garlic bread', 10000)],
        extras: const [
          ReceiptExtra(kind: ReceiptExtraKind.tax, amountMinor: 5000),
          ReceiptExtra(kind: ReceiptExtraKind.discount, amountMinor: -10000),
        ],
      );
      final s = splitByItems(
        r,
        95000,
        participants: ['you', 'a', 'b'],
        assigned: [
          {'you'},
          {'a'},
          {'you', 'a', 'b'},
        ],
      );
      // Items: you 50000 + 3334, a 40000 + 3333, b 3333.
      expect(s.itemsByPerson, {'you': 53334, 'a': 43333, 'b': 3333});
      expect(s.byPerson.values.fold(0, (a, b) => a + b), 95000);
      // Net extras -5000 spread by items: b's share is about 3.3% of it.
      expect(s.byPerson['b'], closeTo(3333 - 167, 1));
    });

    test('the rounding goes pro rata too', () {
      final r = ReceiptReading(items: [item('A', 30000), item('B', 10000)], totalMinor: 40000);
      final s = splitByItems(r, 40080, participants: ['you', 'x'], assigned: [{'you'}, {'x'}]);
      expect(s.byPerson, {'you': 30060, 'x': 10020});
    });

    test('property: random balanced receipts always sum to the payment, nobody negative', () {
      final rnd = Random(42);
      for (var n = 0; n < 500; n++) {
        final people = ['you', for (var p = 0; p < 1 + rnd.nextInt(5); p++) 'p$p'];
        final items = [for (var i = 0; i < 1 + rnd.nextInt(12); i++) item('i$i', rnd.nextInt(200000))];
        if (items.every((i) => i.amountMinor == 0)) continue;
        final itemsSum = items.fold(0, (a, i) => a + i.amountMinor);
        final extras = [
          ReceiptExtra(kind: ReceiptExtraKind.tax, amountMinor: rnd.nextInt(20000)),
          ReceiptExtra(kind: ReceiptExtraKind.service, amountMinor: rnd.nextInt(10000)),
          ReceiptExtra(kind: ReceiptExtraKind.discount, amountMinor: -rnd.nextInt(itemsSum ~/ 2 + 1)),
        ];
        final r = ReceiptReading(items: items, extras: extras);
        final payment = r.linesMinor + rnd.nextInt(201) - 100;
        if (payment <= 0) continue;
        final assigned = [
          for (final _ in items) {for (final p in people) if (rnd.nextBool()) p}.toSet(),
        ];
        for (final a in assigned) {
          if (a.isEmpty) a.add(people[rnd.nextInt(people.length)]);
        }
        final s = splitByItems(r, payment, participants: people, assigned: assigned);
        expect(s.byPerson.values.fold(0, (a, b) => a + b), payment);
        expect(s.byPerson.values.every((v) => v >= 0), isTrue);
        expect(s.itemsByPerson.values.fold(0, (a, b) => a + b), itemsSum);
      }
    });

    test('refused: unbalanced, an item with nobody, an unknown person', () {
      final r = ReceiptReading(items: [item('A', 10000), item('B', 10000)]);
      expect(
        () => splitByItems(r, 30000, participants: ['you', 'x'], assigned: [{'you'}, {'x'}]),
        throwsA(isA<ItemSplitRefused>()),
      );
      expect(
        () => splitByItems(r, 20000, participants: ['you', 'x'], assigned: [{'you'}, <String>{}]),
        throwsA(isA<ItemSplitRefused>()),
      );
      expect(
        () => splitByItems(r, 20000, participants: ['you'], assigned: [{'you'}, {'z'}]),
        throwsA(isA<ItemSplitRefused>()),
      );
      expect(
        () => splitByItems(r, 20000, participants: ['you'], assigned: [{'you'}]),
        throwsA(isA<ItemSplitRefused>()),
      );
    });

    test('fix wave M2: rounding paise are the owner\'s, never another person\'s', () {
      // Three equal ₹100.01 items, ₹10.01 tax: exact parts are ₹103.34⅔ each.
      final r = ReceiptReading(
        items: [item('A', 10001), item('B', 10001), item('C', 10001)],
        extras: const [ReceiptExtra(kind: ReceiptExtraKind.tax, amountMinor: 1001)],
      );
      final s = splitByItems(r, 31004, participants: ['you', 'x', 'y'], assigned: [{'you'}, {'x'}, {'y'}]);
      expect(s.byPerson, {'you': 10336, 'x': 10334, 'y': 10334});
      // An item shared without the owner: the others still get the floor.
      final shared = ReceiptReading(items: [item('Cake', 10000)]);
      final t = splitByItems(shared, 10000, participants: ['you', 'x', 'y', 'z'], assigned: [{'x', 'y', 'z'}]);
      expect(t.byPerson, {'you': 1, 'x': 3333, 'y': 3333, 'z': 3333});
      expect(t.itemsByPerson.values.fold(0, (a, b) => a + b), 10000);
    });

    test('a zero-amount item, and the owner alone', () {
      final r = ReceiptReading(items: [item('Water', 0), item('Meal', 20000)]);
      final s = splitByItems(r, 20000, participants: ['you', 'x'], assigned: [{'x'}, {'you'}]);
      expect(s.byPerson, {'you': 20000, 'x': 0});
      final alone = splitByItems(r, 20000, participants: ['you'], assigned: [{'you'}, {'you'}]);
      expect(alone.byPerson, {'you': 20000});
    });

    test('an owner confirming rupees clears the currency mismatch', () {
      final r = ReceiptReading(items: [item('A', 1000)], currency: 'Rupaye');
      expect(checkReceipt(r, 1000).has(ReceiptIssueKind.currency), isTrue);
      expect(checkReceipt(r.copyWith(currency: () => 'INR'), 1000).balanced, isTrue);
      expect(ReceiptReading(items: [item('A', 1)], currency: 'Indian Rupee').inRupees, isTrue);
    });

    test('an item shared by several: equal parts, remainder to the first', () {
      expect(itemParts(10000, 3), [3334, 3333, 3333]);
      expect(itemParts(10000, 0), isEmpty);
    });
  });

  group('parseReceiptText (no model: lines)', () {
    test('items, quantities, taxes, discount, total; payment lines skipped', () {
      const text = '''
SYNTHETIC CAFE
GSTIN 00AAAAA0000A0Z0
Date 01/12/2026
Masala dosa            120.00
Filter coffee 2 x 40.00  80.00
Idli 3 30 90.00
Sub Total              290.00
CGST 2.5%                7.25
SGST 2.5%                7.25
Discount               -14.50
Round Off                0.00
Grand Total            290.00
Cash                   300.00
Change                  10.00
''';
      final r = parseReceiptText(text)!;
      expect(r.items, [
        item('Masala dosa', 12000),
        item('Filter coffee', 8000, qty: 2000, unit: 4000),
        item('Idli', 9000, qty: 3000, unit: 3000),
      ]);
      expect(r.subtotalMinor, 29000);
      expect(r.totalMinor, 29000);
      expect(r.extras.map((e) => (e.kind, e.amountMinor)), [
        (ReceiptExtraKind.tax, 725),
        (ReceiptExtraKind.tax, 725),
        (ReceiptExtraKind.discount, -1450),
        (ReceiptExtraKind.other, 0),
      ]);
      expect(checkReceipt(r, 29000).balanced, isTrue);
    });

    test('nothing that looks like an item: null', () {
      expect(parseReceiptText('Thank you\nVisit again'), isNull);
      expect(parseReceiptText('Total 100.00'), isNull);
    });
  });

  group('an app receipt (synthetic)', () {
    test('struck-through prices and a FREE charge read as charged', () {
      final r = readReceiptAnswer(
        '{"items":[{"name":"Dal bowl","amount":"₹250.00 ₹220.00"},{"name":"Roti","amount":"₹60"}],'
        '"tax_lines":[{"name":"Platform fee","amount":"₹15 ₹10"},{"name":"Delivery fee","amount":"FREE"},'
        '{"name":"Taxes","amount":"₹14"}],"subtotal":"₹280","total":"₹304","currency":"INR"}',
      )!;
      expect([for (final i in r.items) i.amountMinor], [22000, 6000]);
      expect([for (final x in r.extras) x.amountMinor], [1000, 1400]);
      expect(checkReceipt(r, 30400).balanced, isTrue);
    });
  });
}
