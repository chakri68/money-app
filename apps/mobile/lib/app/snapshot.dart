import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// What the screens show. Built from the ledger once it exists; for now the
/// web preview fills it with sample data (`lib/preview/`).

enum Category {
  food('Food', Icons.restaurant, Palette.amber),
  groceries('Groceries', Icons.local_grocery_store, Palette.sage),
  transport('Transport', Icons.directions_car, Palette.lavender),
  shopping('Shopping', Icons.shopping_bag, Color(0xFFE5A3B4)),
  bills('Bills', Icons.receipt, Color(0xFF9EC5E0)),
  subscriptions('Subscriptions', Icons.autorenew, Color(0xFFC9B6E8)),
  investments('Investments', Icons.trending_up, Color(0xFF8FD1B8)),
  transfers('Transfers', Icons.swap_horiz, Color(0xFFB8BDB5)),
  income('Income', Icons.south_west, Palette.sage),
  other('Other', Icons.more_horiz, Color(0xFFB8BDB5));

  const Category(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;
}

/// Where a transaction was read from.
enum TxnSource { ai, rule, manual, statement }

class Txn {
  const Txn({
    required this.at,
    required this.title,
    required this.amountMinor,
    required this.category,
    this.credit = false,
    this.account,
    this.source = TxnSource.ai,
    this.splitWith = const [],
  });
  final DateTime at;
  final String title;
  final int amountMinor;
  final bool credit;
  final Category category;
  final String? account; // e.g. "Card ••1287"
  final TxnSource source;
  final List<String> splitWith;
}

class UpcomingCharge {
  const UpcomingCharge({required this.title, required this.amountMinor, required this.due, required this.via});
  final String title;
  final int amountMinor;
  final DateTime due;
  final String via; // "AutoPay", "E-Mandate", "Card bill"
}

class PersonBalance {
  const PersonBalance(this.name, this.amountMinor);
  final String name;

  /// Positive: they owe you. Negative: you owe them.
  final int amountMinor;
}

enum ReviewKind { held, check, format }

class ReviewItem {
  const ReviewItem({required this.kind, required this.title, required this.detail, this.amountMinor});
  final ReviewKind kind;
  final String title;
  final String detail;
  final int? amountMinor;
}

class MoneySnapshot {
  const MoneySnapshot({
    required this.month,
    required this.spentMinor,
    required this.spentLastMonthMinor,
    required this.incomeMinor,
    required this.dailySpendMinor,
    required this.upcoming,
    required this.coverage,
    required this.people,
    required this.txns,
    required this.review,
  });
  final DateTime month;
  final int spentMinor;
  final int spentLastMonthMinor;
  final int incomeMinor;

  /// Spend per day of [month] so far, index 0 = the 1st.
  final List<int> dailySpendMinor;
  final List<UpcomingCharge> upcoming;

  /// Share of statement rows matched to a captured transaction (0..1), or
  /// null before the first statement import.
  final double? coverage;
  final List<PersonBalance> people;
  final List<Txn> txns; // newest first
  final List<ReviewItem> review;

  Map<Category, int> get spendByCategory {
    final out = <Category, int>{};
    for (final t in txns) {
      if (t.credit || t.at.month != month.month || t.at.year != month.year) continue;
      out[t.category] = (out[t.category] ?? 0) + t.amountMinor;
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }
}
