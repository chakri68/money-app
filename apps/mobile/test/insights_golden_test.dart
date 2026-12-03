import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/insights.dart';
import 'package:money_app/app/snapshot.dart';

/// The Overview's figures before insights (ADR-005), frozen here as the
/// reference: the loop `snapshotFromLedger` ran over posted transactions
/// (already cut at the Track-from date by the ledger read) and the old
/// `MoneySnapshot.spendByCategory`.
({int spent, int income, int? last, List<int> daily, Map<Category, int> byCategory}) _old(
  List<Txn> txns, {
  required DateTime now,
  required DateTime trackFrom,
}) {
  DateTime sameTimeLastMonth(DateTime now) {
    final start = DateTime(now.year, now.month - 1);
    final days = DateTime(now.year, now.month, 0).day;
    if (now.day > days) return DateTime(now.year, now.month);
    return DateTime(
      start.year,
      start.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
      now.microsecond,
    );
  }

  final month = DateTime(now.year, now.month);
  final lastMonth = DateTime(now.year, now.month - 1);
  final lastEnd = sameTimeLastMonth(now);
  var spent = 0;
  var income = 0;
  var spentLast = 0;
  final daily = List<int>.filled(now.day, 0);
  for (final t in txns) {
    final at = t.at;
    if (!at.isBefore(month)) {
      if (t.credit) {
        income += t.amountMinor;
      } else {
        spent += t.amountMinor;
        if (at.day <= now.day && at.month == now.month && at.year == now.year) daily[at.day - 1] += t.amountMinor;
      }
    } else if (!at.isBefore(lastMonth) && at.isBefore(lastEnd) && !t.credit) {
      spentLast += t.amountMinor;
    }
  }
  final out = <Category, int>{};
  for (final t in txns) {
    if (t.credit || t.at.month != month.month || t.at.year != month.year) continue;
    out[t.category] = (out[t.category] ?? 0) + t.amountMinor;
  }
  return (
    spent: spent,
    income: income,
    last: trackFrom.isAfter(lastMonth) ? null : spentLast,
    daily: daily,
    byCategory: Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value))),
  );
}

/// The Splits tab's balances before insights, frozen as the reference.
Map<String, int> _oldBalances(List<SplitPayment> payments) {
  final byName = <String, int>{};
  for (final p in payments) {
    for (final x in p.split.shares) {
      final key = x.name.trim().toLowerCase();
      final counted = !x.settled && !p.orphaned;
      byName[key] = (byName[key] ?? 0) + (counted ? (p.credit ? -x.amountMinor : x.amountMinor) : 0);
    }
  }
  return byName;
}

void main() {
  test('insights gives the old split balances', () {
    final rnd = Random(77);
    const names = ['Asha', 'asha ', 'Ravi', 'Kabir'];
    for (var i = 0; i < 500; i++) {
      final payments = [
        for (var j = 0; j < rnd.nextInt(8); j++)
          () {
            final shares = [
              for (final n in names)
                if (rnd.nextBool()) SplitShare(n, 1 + rnd.nextInt(50000), settled: rnd.nextInt(4) == 0),
            ];
            final others = shares.fold(0, (a, x) => a + x.amountMinor);
            final yours = rnd.nextInt(50000);
            return SplitPayment(
              txnId: 't$j',
              title: 'Dinner',
              at: rnd.nextBool() ? null : DateTime(2026, 11, 1 + rnd.nextInt(30)),
              credit: rnd.nextInt(4) == 0,
              orphaned: rnd.nextInt(6) == 0,
              split: TxnSplit(totalMinor: others + yours, method: SplitMethod.amounts, yourMinor: yours, shares: shares),
            );
          }(),
      ];
      final old = _oldBalances(payments);
      final now_ = {for (final p in balancesOf(payments)) p.name.trim().toLowerCase(): p.amountMinor};
      expect(now_, old);
      expect(owedToYou(balancesOf(payments)), old.values.where((v) => v > 0).fold(0, (a, b) => a + b));
      expect(youOwe(balancesOf(payments)), old.values.where((v) => v < 0).fold(0, (a, b) => a - b));
    }
  });

  test('insights gives the old Overview figures on synthetic ledgers', () {
    final rnd = Random(2026);
    final nows = [
      DateTime(2026, 12, 3, 12),
      DateTime(2026, 12, 31, 23, 59),
      DateTime(2026, 12), // 00:00 on the 1st
      DateTime(2027, 3, 31, 8), // against February
      DateTime(2027, 3, 29, 8),
      DateTime(2028, 3, 29, 8), // against a leap February
      DateTime(2028, 2, 29, 21),
      DateTime(2027, 1, 15, 6, 30), // across a year end
    ];
    for (var i = 0; i < 400; i++) {
      final now = i < nows.length
          ? nows[i]
          : DateTime(2026, 1 + rnd.nextInt(30), 1 + rnd.nextInt(31), rnd.nextInt(24), rnd.nextInt(60));
      final monthEnd = DateTime(now.year, now.month + 1);
      final from = DateTime(now.year, now.month - 2, 1 + rnd.nextInt(28));
      final trackFrom = switch (rnd.nextInt(3)) {
        0 => DateTime(now.year, now.month - 1),
        1 => DateTime(now.year, now.month - 1, 2 + rnd.nextInt(20)),
        _ => from,
      };
      final span = monthEnd.difference(from).inMinutes;
      final txns = [
        for (var j = 0; j < rnd.nextInt(60); j++)
          Txn(
            id: 't$j',
            at: from.add(Duration(minutes: rnd.nextInt(span))),
            title: 'Shop ${rnd.nextInt(5)}',
            amountMinor: 1 + rnd.nextInt(rnd.nextBool() ? 100000 : 10000000),
            // Distinct-ish categories so ties in the category order are rare
            // (the old order of ties was input order; insights sorts by name).
            category: Category.values[rnd.nextInt(Category.values.length)],
            credit: rnd.nextInt(4) == 0,
          ),
      ]..sort((a, b) => b.at.compareTo(a.at));
      // The ledger read only what was at or after the Track-from date.
      final tracked = [
        for (final t in txns)
          if (!t.at.isBefore(trackFrom)) t,
      ];
      final old = _old(tracked, now: now, trackFrom: trackFrom);
      final now_ = monthToDate(paymentsOf(tracked), now: now, trackedFrom: trackFrom);
      final reason = 'now $now, from $trackFrom';
      expect(now_.spentMinor, old.spent, reason: reason);
      expect(now_.incomeMinor, old.income, reason: reason);
      expect(now_.spentBeforeMinor, old.last, reason: reason);
      expect(now_.daily, old.daily, reason: reason);
      expect(now_.leftMinor, old.income - old.spent, reason: reason);
      final last = old.last;
      expect(now_.changePercent, last == null || last == 0 ? null : ((old.spent - last) * 100 / last).round());
      final snapshot = MoneySnapshot.empty(month: DateTime(now.year, now.month));
      final byCategory = MoneySnapshot(
        month: snapshot.month,
        spentMinor: 0,
        spentLastMonthMinor: null,
        incomeMinor: 0,
        dailySpendMinor: const [],
        upcoming: const [],
        coverage: null,
        people: const [],
        txns: tracked,
        review: const [],
      ).spendByCategory;
      // Map equality ignores order on purpose: equal totals are now ordered
      // by category name (decisions.md), so only "largest first" is checked.
      expect(byCategory, old.byCategory, reason: reason);
      final values = byCategory.values.toList();
      expect(values, [...values]..sort((a, b) => b.compareTo(a)), reason: 'largest first');
    }
  });
}
