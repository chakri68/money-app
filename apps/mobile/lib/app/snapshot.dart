import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// What the screens show: built from the ledger on the phone
/// (`lib/capture/ledger_snapshot.dart`, through a `MoneySource` in
/// `money_source.dart`), from sample data in the web preview (`lib/preview/`).

enum Category {
  food('Food', Icons.restaurant, CategoryColors.food),
  groceries('Groceries', Icons.local_grocery_store, CategoryColors.groceries),
  transport('Transport', Icons.directions_car, CategoryColors.transport),
  shopping('Shopping', Icons.shopping_bag, CategoryColors.shopping),
  bills('Bills', Icons.receipt, CategoryColors.bills),
  subscriptions('Subscriptions', Icons.autorenew, CategoryColors.subscriptions),
  investments('Investments', Icons.trending_up, CategoryColors.investments, CategoryColors.investmentsDark),
  transfers('Transfers', Icons.swap_horiz, CategoryColors.transfers),
  income('Income', Icons.south_west, CategoryColors.income),
  other('Other', Icons.more_horiz, CategoryColors.other);

  const Category(this.label, this.icon, this.color, [this.darkColor]);
  final String label;
  final IconData icon;
  final Color color;

  /// [color] in dark mode, when it differs (contrast on its tint).
  final Color? darkColor;

  /// The colour for the current theme.
  Color colorIn(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkColor ?? color : color;
}

/// Where a transaction was read from. [parser]: only the basic parser read
/// it (a provisional reading, spec §8).
enum TxnSource { ai, rule, parser, manual, statement }

class Txn {
  const Txn({
    this.id,
    required this.at,
    required this.title,
    required this.amountMinor,
    required this.category,
    this.credit = false,
    this.account,
    this.source = TxnSource.ai,
    this.splitWith = const [],
    this.verified = true,
    this.payee,
    this.merchant,
  });

  /// The ledger's transaction id (null in sample data).
  final String? id;
  final DateTime at;

  /// The payee's name for display (`displayPayee`).
  final String title;

  /// The counterparty as the message wrote it (detail sheet, search), if any.
  final String? payee;

  /// The name the model (or a confirmed format) suggested, if any (search).
  final String? merchant;
  final int amountMinor;
  final bool credit;
  final Category category;
  final String? account; // e.g. "Card ••1287"
  final TxnSource source;
  final List<String> splitWith;

  /// Backed by a confirmed format or a validated model reading.
  final bool verified;
}

class UpcomingCharge {
  const UpcomingCharge({required this.title, required this.amountMinor, this.due, this.noticed, required this.via})
    : assert(due != null || noticed != null);
  final String title;
  final int amountMinor;

  /// When it is due, if known. The ledger knows only when the message came
  /// ([noticed]): dates in message text are not parsed.
  final DateTime? due;
  final DateTime? noticed;
  final String via; // "AutoPay", "E-Mandate", "Card bill"
}

class PersonBalance {
  const PersonBalance(this.name, this.amountMinor);
  final String name;

  /// Positive: they owe you. Negative: you owe them.
  final int amountMinor;
}

/// [held]: held back, nothing to do. [check]: settle it. [format]: confirm a
/// format. [waiting]: a parser hold the model has not read yet (it may settle
/// itself); it can be settled now, but is not counted as "to check".
enum ReviewKind { held, check, format, waiting }

/// Counted as "to check" (Overview nudge, Review header). Format items are
/// not counted until they come from real data (Settings → Formats today).
bool toCheck(ReviewItem i) => i.kind == ReviewKind.check;

class ReviewItem {
  const ReviewItem({
    this.id,
    required this.kind,
    required this.title,
    required this.detail,
    this.amountMinor,
    this.candidates = const [],
    this.decided = false,
    bool? canPost,
  }) : canPost = canPost ?? amountMinor != null;

  /// The ledger's message id (null in sample data without actions).
  final String? id;
  final ReviewKind kind;
  final String title;
  final String detail;

  /// The reading's amount, shown only when it was checked against the
  /// message text; null otherwise.
  final int? amountMinor;

  /// "It's a payment" is offered: a checked amount and a direction (the app
  /// never posts an amount it did not check).
  final bool canPost;

  /// Recorded payments this message may be about ("Same as …").
  final List<ReviewCandidate> candidates;

  /// Back in review although the user settled it (its reading lost a checked
  /// amount, or the chosen payment changed): the decision can be undone.
  final bool decided;
}

/// A recorded payment a review item may be the same as.
class ReviewCandidate {
  const ReviewCandidate({
    required this.txnId,
    required this.title,
    required this.amountMinor,
    required this.at,
    this.credit = false,
    this.account,
  });
  final String txnId;
  final String title;
  final int amountMinor;
  final DateTime at;
  final bool credit;
  final String? account;
}

/// How the user settles a review item.
enum SettleKind {
  /// "It's a payment": posted as its own transaction.
  payment,

  /// "Same as …": the message is about [Settlement.txnId].
  sameAs,

  /// "Not a payment": never posted.
  notPayment,
}

class Settlement {
  const Settlement.payment() : kind = SettleKind.payment, txnId = null;
  const Settlement.sameAs(String this.txnId) : kind = SettleKind.sameAs;
  const Settlement.notPayment() : kind = SettleKind.notPayment, txnId = null;
  final SettleKind kind;
  final String? txnId;

  @override
  bool operator ==(Object other) => other is Settlement && other.kind == kind && other.txnId == txnId;
  @override
  int get hashCode => Object.hash(kind, txnId);
  @override
  String toString() => 'Settlement(${kind.name}${txnId == null ? '' : ', $txnId'})';
}

/// A message the user settled as not a payment (undo on the Review tab).
class SettledItem {
  const SettledItem({required this.id, required this.title, required this.detail, this.amountMinor});

  /// The ledger's message id.
  final String id;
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
    this.settled = const [],
    this.trackedFrom,
  });

  /// Nothing recorded: no transactions, upcoming charges or review items.
  const MoneySnapshot.empty({required this.month, this.trackedFrom})
    : spentMinor = 0,
      spentLastMonthMinor = null,
      incomeMinor = 0,
      dailySpendMinor = const [],
      upcoming = const [],
      coverage = null,
      people = const [],
      txns = const [],
      review = const [],
      settled = const [];

  final DateTime month;
  final int spentMinor;

  /// Spent last month up to the same day and time (like for like). Null when
  /// last month was not tracked from its 1st (no fair comparison).
  final int? spentLastMonthMinor;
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

  /// Messages the user settled as not a payment, newest first.
  final List<SettledItem> settled;

  /// The Track-from date: nothing before it is counted (null in sample data).
  final DateTime? trackedFrom;

  bool get isEmpty => txns.isEmpty && upcoming.isEmpty && review.isEmpty && people.isEmpty;

  Map<Category, int> get spendByCategory {
    final out = <Category, int>{};
    for (final t in txns) {
      if (t.credit || t.at.month != month.month || t.at.year != month.year) continue;
      out[t.category] = (out[t.category] ?? 0) + t.amountMinor;
    }
    return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }
}
