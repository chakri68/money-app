import 'dart:math';

import 'package:money_insights/money_insights.dart';

/// Made-up payments (no real values): [n] payments between [from] and [to]
/// with a few categories, payees, accounts and people.
List<Payment> synthetic(Random rnd, int n, {required DateTime from, required DateTime to}) {
  final span = to.difference(from).inMinutes;
  const categories = ['food', 'transport', 'bills', 'shopping'];
  const payees = ['shop a', 'shop b', 'cafe c', 'ride d', null];
  const accounts = ['card 1', 'bank 2', null];
  return [
    for (var i = 0; i < n; i++)
      () {
        final payee = payees[rnd.nextInt(payees.length)];
        return Payment(
          id: 'p$i',
          at: from.add(Duration(minutes: rnd.nextInt(span))),
          amountMinor: rnd.nextInt(5) == 0 ? rnd.nextInt(10000000) : rnd.nextInt(50000),
          flow: switch (rnd.nextInt(10)) {
            0 || 1 => MoneyFlow.income,
            2 => MoneyFlow.transfer,
            _ => MoneyFlow.spend,
          },
          category: categories[rnd.nextInt(categories.length)],
          payeeKey: payee,
          payee: payee?.toUpperCase(),
          account: accounts[rnd.nextInt(accounts.length)],
          shares: [
            if (rnd.nextInt(4) == 0) Share(personId: 'asha', amountMinor: rnd.nextInt(1000)),
            if (rnd.nextInt(6) == 0) Share(personId: 'ravi', amountMinor: rnd.nextInt(1000)),
          ],
        );
      }(),
  ];
}

Payment pay(
  String id,
  DateTime at,
  int amount, {
  MoneyFlow flow = MoneyFlow.spend,
  String category = 'food',
  String? payee,
  String? account,
  List<Share> shares = const [],
  String? paidBy,
  bool mandate = false,
}) => Payment(
  id: id,
  at: at,
  amountMinor: amount,
  flow: flow,
  category: category,
  payeeKey: payee,
  payee: payee,
  account: account,
  shares: shares,
  paidBy: paidBy,
  mandate: mandate,
);
