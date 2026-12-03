// Card bills (T11): synthetic payments only.
import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

Payment bill(String id, DateTime at, int amount, {String? card = '2391', String? account, MoneyFlow flow = MoneyFlow.transfer}) =>
    Payment(id: id, at: at, amountMinor: amount, flow: flow, category: 'bills', account: account, paysCard: card);

void main() {
  final due = CardBillDue(
    card: '2391',
    totalMinor: 1234000,
    minimumMinor: 62000,
    dueOn: DateTime(2026, 12, 15),
    from: DateTime(2026, 11, 21, 10),
    until: DateTime(2026, 12, 21, 10),
  );

  test('the bank debit and the card credit for one payment count once', () {
    final s = billStatus(due, [
      bill('debit', DateTime(2026, 12, 10, 12), 1234000, account: 'Bank ••1111'),
      bill('credit', DateTime(2026, 12, 11, 9), 1234000, account: 'Card ••2391'),
    ]);
    expect(s.paidMinor, 1234000);
    expect(s.paymentIds, ['debit']);
    expect(s.state, BillState.paid);
    expect(s.settled, isTrue);
  });

  test('partly paid at the minimum; due below it; other cards and other cycles do not count', () {
    expect(billStatus(due, [bill('a', DateTime(2026, 12, 1), 62000)]).state, BillState.partlyPaid);
    expect(billStatus(due, [bill('a', DateTime(2026, 12, 1), 61999)]).state, BillState.due);
    expect(billStatus(due, [bill('a', DateTime(2026, 12, 1), 61999)]).settled, isFalse);
    final s = billStatus(due, [
      bill('other card', DateTime(2026, 12, 1), 1234000, card: '9999'),
      bill('no card', DateTime(2026, 12, 1), 1234000, card: null),
      bill('before', DateTime(2026, 11, 21, 9), 1234000),
      bill('next cycle', DateTime(2026, 12, 21, 10), 1234000),
    ]);
    expect(s.paidMinor, 0);
    expect(s.state, BillState.due);
  });

  test('two payments from the same account add up; a pair far apart is two payments', () {
    final s = billStatus(due, [
      bill('a', DateTime(2026, 12, 1), 600000, account: 'Bank ••1111'),
      bill('b', DateTime(2026, 12, 2), 600000, account: 'Bank ••1111'),
      bill('c', DateTime(2026, 12, 3), 34000, account: 'Bank ••1111'),
    ]);
    expect(s.paidMinor, 1234000);
    expect(s.state, BillState.paid);
    final apart = billStatus(due, [
      bill('a', DateTime(2026, 11, 25), 600000, account: 'Bank ••1111'),
      bill('b', DateTime(2026, 12, 5), 600000, account: 'Card ••2391'),
    ]);
    expect(apart.paidMinor, 1200000);
    expect(apart.state, BillState.partlyPaid);
  });

  test('no minimum: partly paid is still due; input order does not matter', () {
    final noMin = CardBillDue(card: '2391', totalMinor: 1000, dueOn: DateTime(2026, 12, 15), from: DateTime(2026, 11, 21));
    expect(billStatus(noMin, [bill('a', DateTime(2026, 12, 1), 500)]).state, BillState.due);
    final ps = [
      bill('a', DateTime(2026, 12, 1), 500, account: 'x'),
      bill('b', DateTime(2026, 12, 2), 500, account: 'y'),
      bill('c', DateTime(2026, 12, 9), 500, account: 'x'),
    ];
    final rnd = Random(4);
    final first = billStatus(noMin, ps);
    for (var i = 0; i < 10; i++) {
      final s = billStatus(noMin, [...ps]..shuffle(rnd));
      expect(s.paidMinor, first.paidMinor);
      expect(s.paymentIds, first.paymentIds);
    }
    expect(first.paidMinor, 1000);
  });

  test('a bad bill is refused', () {
    expect(() => CardBillDue(card: 'x', totalMinor: 0, dueOn: DateTime(2026), from: DateTime(2026)), throwsArgumentError);
    expect(() => CardBillDue(card: 'x', totalMinor: 5, minimumMinor: 6, dueOn: DateTime(2026), from: DateTime(2026)),
        throwsArgumentError);
  });

  test('a bill payment marked as a transfer is neither spend nor income', () {
    final at = DateTime(2026, 12, 10, 12);
    final spend = Payment(id: 's', at: at, amountMinor: 50000, flow: MoneyFlow.spend, category: 'food');
    final debit = bill('debit', at, 1234000, account: 'Bank ••1111');
    final credit = bill('credit', at.add(const Duration(hours: 20)), 1234000, account: 'Card ••2391');
    final m = monthToDate([spend, debit, credit], now: DateTime(2026, 12, 20));
    expect(m.spentMinor, 50000);
    expect(m.incomeMinor, 0);
    // As before T11 (a debit was spend, the card's credit income):
    final before = monthToDate([
      spend,
      bill('debit', at, 1234000, flow: MoneyFlow.spend),
      bill('credit', at.add(const Duration(hours: 20)), 1234000, flow: MoneyFlow.income),
    ], now: DateTime(2026, 12, 20));
    expect(before.spentMinor - m.spentMinor, 1234000);
    expect(before.incomeMinor - m.incomeMinor, 1234000);
  });
}
