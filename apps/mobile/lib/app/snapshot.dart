import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart' show SplitMethod, SplitParts;

import 'package:money_insights/money_insights.dart' as insights show balancesWithGroups, balanceTotals;

import 'card_bills.dart';
import 'groups.dart';
import 'insights.dart';
import 'jobs/saved_insights.dart';
import 'own_moves.dart' show TxnMove;
import 'payee_memory.dart';
import 'prefs.dart' show QuickLabel;
import 'theme.dart';
import 'unusual_charges.dart' show UnusualMark;

export 'package:money_domain/money_domain.dart' show SplitMethod, SplitParts;

export 'groups.dart' show GroupView, PersonGroupLine;

/// What the screens show: built from the ledger on the phone
/// (`lib/capture/ledger_snapshot.dart`, through a `MoneySource` in
/// `money_source.dart`), from sample data in the web preview (`lib/preview/`).

/// A category: a built-in one (code's, the model's list, colours chosen to
/// stay apart) or one the owner made ([own], named `own:<id>`). Equal by
/// [name], the key every stored choice, budget and total uses, so one the
/// owner made is the same category in every isolate and after a reload.
/// [values] are the built-ins and the owner's ([use]: the app, the snapshot
/// worker and the headless jobs each set them from Prefs before building
/// anything); [offered] leaves out the hidden ones (pickers, filters,
/// budgets).
@immutable
final class Category {
  const Category._(this.name, this.label, this.icon, this.color, this.darkColor) : own = false;

  /// One the owner made: [name] is `own:<id>` ([ownPrefix]).
  const Category.own(this.name, this.label, this.icon, this.color, this.darkColor) : own = true;

  static const food = Category._('food', 'Food', Icons.restaurant, CategoryColors.food, CategoryColors.foodDark);
  static const groceries = Category._(
    'groceries',
    'Groceries',
    Icons.local_grocery_store,
    CategoryColors.groceries,
    CategoryColors.groceriesDark,
  );
  static const transport = Category._(
    'transport',
    'Transport',
    Icons.directions_car,
    CategoryColors.transport,
    CategoryColors.transportDark,
  );
  static const shopping = Category._(
    'shopping',
    'Shopping',
    Icons.shopping_bag,
    CategoryColors.shopping,
    CategoryColors.shoppingDark,
  );
  static const bills = Category._('bills', 'Bills', Icons.receipt, CategoryColors.bills, CategoryColors.billsDark);
  static const subscriptions = Category._(
    'subscriptions',
    'Subscriptions',
    Icons.autorenew,
    CategoryColors.subscriptions,
    CategoryColors.subscriptionsDark,
  );
  static const investments = Category._(
    'investments',
    'Investments',
    Icons.trending_up,
    CategoryColors.investments,
    CategoryColors.investmentsDark,
  );
  static const transfers = Category._(
    'transfers',
    'Transfers',
    Icons.swap_horiz,
    CategoryColors.transfers,
    CategoryColors.transfersDark,
  );

  /// Cash taken out at an ATM or a branch (F4h, owner 2026-12-07): spent
  /// the day it is taken out.
  static const cash = Category._('cash', 'Cash', Icons.local_atm, CategoryColors.cash, CategoryColors.cashDark);

  /// Loan EMIs and insurance premiums (owner 2026-12-07): not
  /// subscriptions, which are plans that can be cancelled.
  static const loans = Category._(
    'loans',
    'Loans & EMIs',
    Icons.account_balance_outlined,
    CategoryColors.loans,
    CategoryColors.loansDark,
  );

  /// Gifts given (owner 2026-12-18): picked by the owner for one payment; a
  /// payment to a person reads the same whether it is a gift or not.
  static const gifts = Category._('gifts', 'Gifts', Icons.card_giftcard, CategoryColors.gifts, CategoryColors.giftsDark);
  static const income = Category._('income', 'Income', Icons.south_west, CategoryColors.income, CategoryColors.incomeDark);
  static const other = Category._('other', 'Other', Icons.more_horiz, CategoryColors.other, CategoryColors.otherDark);

  /// The built-ins, in the order pickers show them.
  static const builtIns = [
    food,
    groceries,
    transport,
    shopping,
    bills,
    subscriptions,
    investments,
    transfers,
    cash,
    loans,
    gifts,
    income,
    other,
  ];

  /// Built-ins that can never be hidden: money in, moves, and where
  /// everything else falls back to.
  static const kept = {'other', 'income', 'transfers'};

  /// The prefix of the owner's categories' names.
  static const ownPrefix = 'own:';

  static var _own = const <Category>[];
  static var _hidden = const <String>{};
  static var _byName = {for (final c in builtIns) c.name: c};

  /// The owner's categories and the hidden built-ins, from Prefs (unknown
  /// or kept names in [hidden] are ignored). Every isolate that builds
  /// payments or reads stored choices calls it first.
  static void use({List<Category> own = const [], Set<String> hidden = const {}}) {
    _own = List.unmodifiable([
      for (final c in own)
        if (c.own) c,
    ]);
    _hidden = Set.unmodifiable({
      for (final h in hidden)
        if (!kept.contains(h) && builtIns.any((c) => c.name == h)) h,
    });
    _byName = {for (final c in [...builtIns, ..._own]) c.name: c};
  }

  /// Every category: the built-ins (hidden ones too), then the owner's.
  static List<Category> get values => [...builtIns, ..._own];

  /// The owner's own, in the order they made them.
  static List<Category> get ownCategories => _own;

  /// The categories to choose from: [values] without hidden ones.
  static List<Category> get offered => [
    for (final c in values)
      if (!_hidden.contains(c.name)) c,
  ];

  /// Whether the owner hid this built-in.
  bool get hidden => _hidden.contains(name);

  /// The category named [name] (a built-in, hidden or not, or one of the
  /// owner's), or null (also for a stored value that is not a name).
  static Category? byName(Object? name) => name is String ? _byName[name] : null;

  /// The stored key (built-ins: their old enum names).
  final String name;
  final String label;
  final IconData icon;
  final Color color;

  /// [color] in dark mode (a softer tone: contrast on its tint). Required,
  /// so a new category cannot skip its dark tone.
  final Color darkColor;

  /// One the owner made.
  final bool own;

  /// The colour for the current theme.
  Color colorIn(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? darkColor : color;

  @override
  bool operator ==(Object other) => other is Category && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  // Never the label: an owner's own category's name stays out of logs.
  String toString() => own ? 'Category(own)' : 'Category($name)';
}

/// Categories the model never picks (its prompt is at its cap): code sets
/// Cash and Loans & EMIs (F4h, owner 2026-12-07: a cash withdrawal is Cash;
/// a mandate payment worded as a loan, EMI or insurance premium is Loans &
/// EMIs), and only the owner sets Gifts. The owner can pick any of them,
/// and payee memory keeps them.
final codeOnlyCategories = {Category.cash, Category.loans, Category.gifts};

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
    this.accountId,
    this.statementOnly = false,
    this.cash = false,
    this.move,
    this.source = TxnSource.ai,
    this.split,
    this.verified = true,
    this.payee,
    this.merchant,
    this.entry,
    this.named = true,
    this._payeeRef,
    this.categoryChosen = false,
    this.mandate = false,
    this.paysCard,
    this.transfer = false,
    this.payback,
    this.unusual,
    this.label,
    this.labelOptions = const [],
    bool? modelRead,
    this.upi = false,
    this.note,
  }) : modelRead = modelRead ?? source == TxnSource.ai;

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

  /// The ledger's account id (`acct:<institution>:<last 4>`), for the
  /// account-type correction on the payment sheet (F4f).
  final String? accountId;

  /// Only statement rows back it (no message, no hand entry): kept out of
  /// nudges and notifications (plan D12, owner answer 4).
  final bool statementOnly;

  /// A cash withdrawal (F4h): spend, in Cash, on the day it is taken out
  /// (owner 2026-12-07); never a quick-label or ask-once question.
  final bool cash;

  /// Its part in a move between the owner's accounts (F4h): a transfer.
  final TxnMove? move;

  /// What kind of transfer it is, in a word for a row: a card bill (T11) or
  /// a move between the owner's accounts (F4h).
  String get transferKind => paysCard != null
      ? 'Card bill'
      : move != null
      ? 'Own transfer'
      : 'Transfer';
  final TxnSource source;

  /// How the user split it with people, if they did.
  final TxnSplit? split;

  /// The payment the user entered by hand behind it, if any.
  final TxnEntry? entry;

  /// Only an entry by hand backs it: it can be edited and deleted (a
  /// payment a message backs cannot be deleted, only settled on Review).
  bool get byHand => entry != null && source == TxnSource.manual;

  /// An entry by hand and a message were merged into it: "Not the same
  /// payment" splits them apart.
  bool get merged => entry != null && source != TxnSource.manual;

  /// [title] names its payee (false: a fallback such as "Payment").
  final bool named;

  final PayeeRef? _payeeRef;

  /// Its payee in its direction, where payee memory keeps what the user
  /// chose for them (`payee_memory.dart`); null when it has none (a category
  /// is then chosen for this payment alone, by its id). Set by the loader
  /// from the derived name, so a title shown otherwise (a name the user gave)
  /// never re-keys it; sample data without one derives it from [title].
  PayeeRef? get payeeRef => _payeeRef ?? (named ? PayeeRef.named(title, credit: credit, raw: payee) : null);

  /// [category] is the user's choice (not the model's or the keyword table's).
  final bool categoryChosen;

  /// It came through a mandate, AutoPay or standing instruction (a hint
  /// from its counterparty: a UMN, mandate wording), for insights'
  /// subscriptions.
  final bool mandate;

  /// The credit card (last four digits) whose bill it pays, when its message
  /// says so (T11): the bank's debit for the bill or the card's "payment
  /// received" (`billStatus`).
  final String? paysCard;

  /// Money moved between the user's own accounts: a bill paid to their own
  /// card (T11). Neither spend nor income (`MoneyFlow.transfer`): the card's
  /// purchases were already counted.
  final bool transfer;

  /// Money a friend sent that settled their part of a split (T13): still
  /// income, labelled "Paid back · Dinner" in Activity.
  final TxnPayback? payback;

  /// Why it looked unusual when the insights job scored it (T17), the
  /// reasons the owner has not said are fine since; null: nothing to show.
  final UnusualMark? unusual;

  /// The name the owner gave it with a quick label (T20, `quick_labels.dart`):
  /// [title] is that name and [payeeRef] its payee; null: none.
  final TxnLabel? label;

  /// The model has read it (an `ai:` reading is among its readers, whatever
  /// reading ranks first): only then has it had its say on the merchant's
  /// name (T20's settle rule). Sample data: read by the model.
  final bool modelRead;

  /// Its message says it was paid by UPI beyond its counterparty (T20,
  /// `upiByReading`): "Sent Rs… From … A/C … To NAME … Ref 123456789012"
  /// names no UPI id. See `isUpiPayment`.
  final bool upi;

  /// The owner's note on it (F5): plain text, at most [maxNoteLength]
  /// characters; null: none. One note per payment, a hand entry's too.
  /// Owner content: shown as is (like a payee's name), never logged.
  final String? note;

  /// The quick labels its sheet offers, most used first (T20): a person-like
  /// UPI payment, or a spend left as Other (T21), not labelled yet
  /// (`labelOffered`); empty: none offered.
  final List<QuickLabel> labelOptions;

  /// This transaction as the owner labelled it [l]: titled and keyed (for
  /// insights, Ask and payee memory's later choices) by the label's name, so
  /// "Rapido" rides paid to different drivers are one payee.
  Txn labelledAs(TxnLabel l) => Txn(
    id: id,
    at: at,
    title: l.name,
    amountMinor: amountMinor,
    category: category,
    credit: credit,
    account: account,
    source: source,
    split: split,
    verified: verified,
    payee: payee,
    merchant: merchant,
    entry: entry,
    // A name given to it alone keeps its payee (its category, insights);
    // a quick label is its own payee.
    payeeRef: l.nameOnly ? payeeRef : PayeeRef.named(l.name, credit: credit),
    categoryChosen: categoryChosen,
    mandate: mandate,
    paysCard: paysCard,
    transfer: transfer,
    payback: payback,
    unusual: unusual,
    label: l,
    modelRead: modelRead,
    upi: upi,
    note: note,
  );

  /// This transaction split as [split] (null: not split).
  Txn withSplit(TxnSplit? split) => copyWith(split: () => split);

  /// A copy with the given fields replaced ([split] is a thunk so null can
  /// be given).
  Txn copyWith({
    String? title,
    TxnSplit? Function()? split,
    Category? category,
    bool? categoryChosen,
    TxnPayback? payback,
    UnusualMark? Function()? unusual,
    List<QuickLabel>? labelOptions,
    bool? transfer,
    TxnMove? Function()? move,
    String? Function()? note,
  }) => Txn(
    id: id,
    at: at,
    title: title ?? this.title,
    amountMinor: amountMinor,
    category: category ?? this.category,
    credit: credit,
    account: account,
    accountId: accountId,
    statementOnly: statementOnly,
    cash: cash,
    move: move == null ? this.move : move(),
    source: source,
    split: split == null ? this.split : split(),
    verified: verified,
    payee: payee,
    merchant: merchant,
    entry: entry,
    named: title != null || named,
    // A new title (a name the owner gave) never changes whom it pays.
    payeeRef: title != null ? payeeRef : _payeeRef,
    categoryChosen: categoryChosen ?? this.categoryChosen,
    mandate: mandate,
    paysCard: paysCard,
    transfer: transfer ?? this.transfer,
    payback: payback ?? this.payback,
    unusual: unusual == null ? this.unusual : unusual(),
    label: label,
    labelOptions: labelOptions ?? this.labelOptions,
    modelRead: modelRead,
    upi: upi,
    note: note == null ? this.note : note(),
  );

  /// The split as the Splits tab lists it (null when not split or without
  /// an id).
  SplitPayment? get splitPayment => switch ((id, split)) {
    (final id?, final split?) => SplitPayment(
      txnId: id,
      title: title,
      at: at,
      credit: credit,
      split: split,
      amountMinor: amountMinor,
    ),
    _ => null,
  };

  /// The people it is split with.
  List<String> get splitWith => [for (final x in split?.shares ?? const <SplitShare>[]) x.name];

  /// Backed by a confirmed format or a validated model reading.
  final bool verified;
}

/// A quick label on a payment (T20): its [name], and where it comes from:
/// the payment's own label, or ([remembered]) the name payee memory keeps
/// for the UPI id it was paid to ("Remember this UPI ID"). [payee] is that
/// UPI id's own payee memory entry (`upiPayeeOf`), which Remember writes
/// and Forget clears; null when the payment names no UPI id.
final class TxnLabel {
  const TxnLabel(this.name, {this.payee, this.remembered = false, this.nameOnly = false});
  final String name;
  final PayeeRef? payee;
  final bool remembered;

  /// A name given on its sheet for this payment alone (no category with it).
  final bool nameOnly;

  @override
  String toString() => 'TxnLabel(${remembered ? 'remembered' : 'payment'})';
}

/// The longest note a payment keeps (F5), in characters (code points, so
/// an emoji counts once); the ledger refuses a longer one.
const maxNoteLength = 500;

/// A payment the user entered by hand, as its sheet shows and edits it.
/// Its note is the payment's ([Txn.note], F5): one note per payment.
class TxnEntry {
  const TxnEntry({required this.id, this.payee, this.accountId});

  /// The ledger's message id of the entry (`manual:<id>`).
  final String id;

  /// As typed.
  final String? payee;

  /// An [AccountChoice.id], or null when not said.
  final String? accountId;
}

/// An account a payment entered by hand can name: cash, or one the ledger
/// knows from messages.
class AccountChoice {
  const AccountChoice(this.id, this.label);
  final String id;
  final String label; // "Cash", "HDFC Bank ••1234"
}

class UpcomingCharge {
  const UpcomingCharge({
    required this.title,
    required this.amountMinor,
    this.due,
    this.noticed,
    required this.via,
    this.payeeKey,
    this.bill,
  }) : assert(due != null || noticed != null);

  /// A card bill's charge (T11): [due] is its due date; the tile opens its
  /// sheet.
  UpcomingCharge.bill(CardBillView this.bill)
    : title = bill.title,
      amountMinor = bill.leftMinor,
      due = bill.dueOn,
      noticed = null,
      via = bill.markedPaid
          ? 'Marked paid'
          : bill.checked
          ? 'Card bill'
          : 'Not checked',
      payeeKey = null;

  /// The card bill it is, if it is one.
  final CardBillView? bill;
  final String title;

  /// Payee memory's key for whom it pays (`PayeeRef.key`, from the derived
  /// name, never a display-name override), when known: a renewal and the
  /// ledger's reminder for it are one.
  final String? payeeKey;
  final int amountMinor;

  /// When it is due, if known. The ledger knows only when the message came
  /// ([noticed]): dates in message text are not parsed.
  final DateTime? due;
  final DateTime? noticed;
  final String via; // "AutoPay", "E-Mandate", "Card bill"
}

/// A payment split between you and other people (spec §5, manual splits).
/// Also what the split editor saves (`SplitActions.saveSplit`).
class TxnSplit {
  const TxnSplit({
    required this.totalMinor,
    required this.method,
    required this.yourMinor,
    this.yourWeight,
    required this.shares,
    this.groupId,
  });

  /// The group (T14) the payment is in, if any.
  final int? groupId;

  /// This split in group [id] (null: in none).
  TxnSplit inGroup(int? id) => TxnSplit(
    totalMinor: totalMinor,
    method: method,
    yourMinor: yourMinor,
    yourWeight: yourWeight,
    shares: shares,
    groupId: id,
  );

  /// The payment's amount when it was split. When the payment's amount
  /// changes later (a re-read), the split keeps this and says so.
  final int totalMinor;
  final SplitMethod method;
  final int yourMinor;

  /// [SplitMethod.shares] only.
  final int? yourWeight;

  /// The other people's parts, in the order they were added.
  final List<SplitShare> shares;

  SplitParts get parts => SplitParts(yourMinor, [for (final x in shares) x.amountMinor]);
}

/// One other person's part of a split.
class SplitShare {
  /// [settled]: paid back in full ([paidMinor] is then [amountMinor]).
  const SplitShare(this.name, this.amountMinor, {this.weight, bool settled = false, int paidMinor = 0, this.personId})
    : paidMinor = settled ? amountMinor : paidMinor;
  final String name;

  /// The remembered person's id, when known (saved by it: a renamed person
  /// stays them).
  final int? personId;
  final int amountMinor;

  /// [SplitMethod.shares] only.
  final int? weight;

  /// How much of it was paid back (part payments; 0 to [amountMinor]).
  final int paidMinor;

  /// What is still owed on it.
  int get openMinor => amountMinor - paidMinor;

  /// Paid back in full.
  bool get settled => paidMinor >= amountMinor;
}

/// A split payment as the Splits tab lists it.
class SplitPayment {
  const SplitPayment({
    required this.txnId,
    required this.title,
    required this.split,
    this.at,
    this.credit = false,
    this.orphaned = false,
    this.amountMinor,
  });
  final String txnId;
  final String title;
  final DateTime? at;

  /// Money received, split: the others' parts are what you owe them.
  final bool credit;
  final TxnSplit split;

  /// The payment is no longer recorded (its messages were found not to be a
  /// payment, or were merged into another): the split is kept and shown,
  /// never dropped; the user deletes it.
  final bool orphaned;

  /// The payment's amount now, when it is still recorded.
  final int? amountMinor;

  /// The payment's amount changed since it was split.
  bool get changed => amountMinor != null && amountMinor != split.totalMinor;
}

/// One payment under a person on the Splits tab.
class PersonShare {
  const PersonShare({required this.payment, required this.amountMinor, this.paidMinor = 0, this.settledBy});
  final SplitPayment payment;
  final int amountMinor;

  /// How much of it was paid back (part payments).
  final int paidMinor;

  /// What is still owed on it.
  int get openMinor => amountMinor - paidMinor;

  /// Paid back in full.
  bool get settled => paidMinor >= amountMinor;

  /// Paid back in part: some paid, some still owed.
  bool get partPaid => paidMinor > 0 && paidMinor < amountMinor;

  /// Settled by [settledBy]'s payment itself (not by the owner's hand
  /// after it paid part).
  bool get settledByPayment =>
      settled && settledBy != null && (settledBy!.paidAfterMinor ?? amountMinor) >= amountMinor;

  /// The friend's payment that paid it (T13), the newest when several did:
  /// Undo takes back what that payment paid of it.
  final SettledBy? settledBy;
}

/// Money a friend sent, as Activity labels it (T13): "Paid back · [about]".
class TxnPayback {
  const TxnPayback({required this.person, required this.about, this.leftMinor = 0});

  /// Who sent it.
  final String person;

  /// What it paid: a payment's title, or a few ("Dinner and Cab").
  final String about;

  /// More than they owed on it (kept as money received, never applied).
  final int leftMinor;
}

/// A share settled by a friend's payment (T13): the credit [creditId] of
/// [amountMinor] that came on [at].
class SettledBy {
  const SettledBy({required this.creditId, required this.at, required this.amountMinor, this.paidAfterMinor});
  final String creditId;
  final DateTime at;
  final int amountMinor;

  /// What was paid of the share once this payment applied (null: it paid
  /// the share whole, a first-build record).
  final int? paidAfterMinor;
}

/// Money from someone who owes the owner that was not applied by itself
/// (T13): it matched none of their parts exactly, or auto-settle is off;
/// the person's sheet asks.
class PaybackSuggestion {
  const PaybackSuggestion({
    required this.creditId,
    required this.amountMinor,
    required this.at,
    this.matches = const [],
    this.about = '',
    this.groupId,
  });
  final String creditId;
  final int amountMinor;
  final DateTime at;

  /// The payments it matches exactly (auto-settle off), oldest first, named
  /// [about]; empty when it matches nothing exactly.
  final List<String> matches;
  final String about;

  /// The group whose line it matches exactly (auto-settle off; T14), named
  /// [about].
  final int? groupId;

  /// It matches something exactly (a part, their balance or a group line).
  bool get exact => matches.isNotEmpty || groupId != null;
}

/// A friend's payment that settled their line in a group (T14): Undo on
/// their sheet.
class GroupPaidBack {
  const GroupPaidBack({
    required this.creditId,
    required this.groupId,
    required this.about,
    required this.amountMinor,
    required this.at,
  });
  final String creditId;
  final int groupId;

  /// The group's name.
  final String about;
  final int amountMinor;
  final DateTime at;
}

/// What auto-settle (T13, `paybacks.dart`) recorded, as the screens show it.
class PaybackMarks {
  const PaybackMarks({
    this.settledBy = const {},
    this.suggestions = const {},
    this.paidBack = const {},
    this.inGroups = const {},
  });

  static const none = PaybackMarks();

  /// By [settledKey] of the payment and the person.
  final Map<String, SettledBy> settledBy;

  /// By person id.
  final Map<int, List<PaybackSuggestion>> suggestions;

  /// By the credit's transaction id.
  final Map<String, TxnPayback> paidBack;

  /// Payments that settled a group line (T14), by person id.
  final Map<int, List<GroupPaidBack>> inGroups;

  static String settledKey(String txnId, int personId) => '$txnId|$personId';
}

class PersonBalance {
  const PersonBalance(
    this.name,
    this.amountMinor, {
    this.payments = const [],
    this.personId,
    this.remindedAt,
    this.suggestions = const [],
    this.groups = const [],
    this.paidInGroups = const [],
  });
  final String name;

  /// Their payments that settled their line in a group (T14; Undo on their
  /// sheet).
  final List<GroupPaidBack> paidInGroups;

  /// What they pay the owner (positive) or the owner pays them (negative)
  /// in each group, from its settle-up plan (T14); their parts of the
  /// group's payments are in [payments] too, but the group's lines are what
  /// counts.
  final List<PersonGroupLine> groups;

  /// Their parts of payments in no group (the group's show as [groups]).
  List<PersonShare> get loosePayments => [
    for (final s in payments)
      if (s.payment.split.groupId == null) s,
  ];

  /// The remembered person's id (F7), when known.
  final int? personId;

  /// When a reminder of what they owe was last shared (T12), if ever.
  final DateTime? remindedAt;

  /// Positive: they owe you. Negative: you owe them. Open shares of
  /// recorded payments in no group (orphaned splits are not counted), plus
  /// their lines in each group's settle-up plan ([groups]).
  final int amountMinor;

  /// Their parts of split payments, newest first, settled ones included.
  final List<PersonShare> payments;

  /// Money they sent that matched none of their parts exactly (T13), newest
  /// first; only while they owe the owner.
  final List<PaybackSuggestion> suggestions;
}

/// Each person's balance over [payments] (their open shares: owed to you for
/// a payment you made, owed by you for money you received) and [groups]
/// (each counts through its settle-up plan: insights' `balancesWithGroups`,
/// so a debt the plan routes through someone else is what the person pays,
/// T14), people with a balance first (largest first), then by name. A
/// payment in one of [groups] counts there, not on its own. Shares of
/// orphaned splits are listed under the person but not counted. A person
/// whose shares are all settled (or orphaned) is listed with 0. [ids] gives
/// each remembered person's id by [personKey] of their name; [remindedAt],
/// by id, when they were last reminded (T12); [paybacks], the shares
/// friends' payments settled and the suggestions (T13).
List<PersonBalance> balancesOf(
  List<SplitPayment> payments, {
  Map<String, int> ids = const {},
  Map<int, DateTime> remindedAt = const {},
  PaybackMarks paybacks = PaybackMarks.none,
  List<GroupView> groups = const [],
}) {
  final byKey = <String, (String, List<PersonShare>)>{};
  final ordered = [...payments]..sort((a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0)));
  for (final p in ordered) {
    for (final x in p.split.shares) {
      final (name, list) = byKey[personKey(x.name)] ??= (x.name, <PersonShare>[]);
      final id = x.personId ?? ids[personKey(x.name)];
      list.add(
        PersonShare(
          payment: p,
          amountMinor: x.amountMinor,
          paidMinor: x.paidMinor,
          settledBy: x.paidMinor > 0 && id != null ? paybacks.settledBy[PaybackMarks.settledKey(p.txnId, id)] : null,
        ),
      );
      byKey[personKey(x.name)] = (name, list);
    }
  }
  // The owner's lines in each group's plan (one who only paid for the
  // group is listed by theirs).
  final lines = <String, List<PersonGroupLine>>{};
  final names = <String, String>{};
  for (final g in groups) {
    for (final m in g.members) {
      names[m.key] = m.name;
    }
    for (final MapEntry(:key, :value) in yourLinesIn(g).entries) {
      final member = g.members.where((m) => m.key == key).firstOrNull;
      (lines[key] ??= []).add(
        PersonGroupLine(
          groupId: g.id,
          name: g.name,
          amountMinor: value,
          member: member,
          parts: member == null || value <= 0 ? const [] : openPartsIn(g, member),
          latestAt: member == null
              ? null
              : [
                  for (final e in g.entries)
                    if (e.paidBy?.personId == member.personId ||
                        e.split.shares.any((x) => x.personId == member.personId || personKey(x.name) == key))
                      e.at,
                ].fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a),
        ),
      );
      byKey.putIfAbsent(key, () => (names[key] ?? key, <PersonShare>[]));
    }
  }
  final grouped = {for (final g in groups) g.id};
  // An orphaned split is listed, never counted: its payment is no longer
  // recorded (not a payment after all, or re-read as another one).
  final amounts = insights.balancesWithGroups(
    [
      for (final p in payments)
        if (!p.orphaned && !grouped.contains(p.split.groupId)) splitPaymentOf(p),
    ],
    [for (final g in groups) groupPaymentsOf(g)],
    me: youKey,
  );
  final out =
      [
          for (final MapEntry(:key, value: (name, list)) in byKey.entries)
            PersonBalance(
              name,
              amounts[key] ?? 0,
              payments: list,
              personId: ids[key],
              remindedAt: ids[key] == null ? null : remindedAt[ids[key]],
              suggestions: (amounts[key] ?? 0) > 0 && ids[key] != null
                  ? paybacks.suggestions[ids[key]] ?? const []
                  : const [],
              groups: lines[key] ?? const [],
              paidInGroups: ids[key] == null ? const [] : paybacks.inGroups[ids[key]] ?? const [],
            ),
        ]
        // Someone only in groups, with nothing between them and the owner there:
        // their groups' pages show them.
        // (one a payment settled a line for stays, for its Undo on their sheet).
        ..removeWhere(
          (p) => p.amountMinor == 0 && p.groups.isEmpty && p.loosePayments.isEmpty && p.paidInGroups.isEmpty,
        );
  out.sort((a, b) {
    final c = b.amountMinor.abs().compareTo(a.amountMinor.abs());
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

/// What people owe you in total (positive balances).
int owedToYou(List<PersonBalance> people) => insights.balanceTotals(people.map((p) => p.amountMinor)).owedToYou;

/// What you owe people in total (negative balances, as a positive amount).
int youOwe(List<PersonBalance> people) => insights.balanceTotals(people.map((p) => p.amountMinor)).youOwe;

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
    this.byHand = false,
    this.maybeByHand = false,
    bool? canPost,
    this.statementImportId,
    this.statementUnchecked = false,
    this.otherAccount = false,
    this.moveDebitId,
  }) : canPost = canPost ?? amountMinor != null;

  /// "Moved between your accounts?" (F4h): the debit that may be a move;
  /// [candidates] are the credits it may have gone to. Answered with the
  /// move actions, not settled as a message.
  final String? moveDebitId;

  /// A statement row (F4f): the import it came in, grouped under it on
  /// Review ("From your statement", with "Add all as payments").
  final int? statementImportId;

  /// Its import is unchecked: whether it is money in or out was not
  /// checked ("Add all" says so).
  final bool statementUnchecked;

  /// "Recorded on another account?" (D6e): Same as can remember the two
  /// accounts as one.
  final bool otherAccount;

  /// A message that may be a payment the user entered by hand (which names
  /// no account, or another): "Same as" it, or "Not the same" (its own).
  final bool maybeByHand;

  /// A payment the user entered by hand (no message to show).
  final bool byHand;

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
  MoneySnapshot({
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
    this.knownPeople = const [],
    this.accounts = const [],
    this.payeeChoices = const {},
    this.lastEntryAccount,
    this.budgets = const [],
    this.recurrences = const [],
    this.recurrencesSaved = true,
    this.cardBills = const [],
    this.groups = const [],
    this.hiddenPayees = const [],
    DateTime? asOf,
  }) : _asOf = asOf; // ignore: prefer_initializing_formals

  /// Nothing recorded: no transactions, upcoming charges or review items.
  MoneySnapshot.empty({required this.month, this.trackedFrom})
    : spentMinor = 0,
      spentLastMonthMinor = null,
      incomeMinor = 0,
      dailySpendMinor = const [],
      upcoming = const [],
      coverage = null,
      people = const [],
      txns = const [],
      review = const [],
      settled = const [],
      knownPeople = const [],
      accounts = const [],
      payeeChoices = const {},
      lastEntryAccount = null,
      budgets = const [],
      recurrences = const [],
      recurrencesSaved = true,
      cardBills = const [],
      groups = const [],
      hiddenPayees = const [],
      _asOf = null;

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

  /// Balances of the people payments are split with, each with their split
  /// payments (orphaned ones included).
  final List<PersonBalance> people;

  /// Everyone the user has split with, remembered by name (the split
  /// editor's suggestions).
  final List<String> knownPeople;

  /// What a payment entered by hand can name (cash first); empty when
  /// entering payments is not possible.
  final List<AccountChoice> accounts;

  /// The [AccountChoice.id] the last payment entered by hand named
  /// (`Prefs.lastEntryAccount`), if any: the add sheet's default account
  /// when the payee gives none.
  final String? lastEntryAccount;
  final List<Txn> txns; // newest first
  final List<ReviewItem> review;

  /// The monthly budgets set (`Prefs.budgets`); empty: none, and the
  /// screens look as they did before budgets.
  final List<MonthlyBudget> budgets;

  /// The recurring payments the insights job saved last
  /// (`SavedInsights.recurrences`, read with the snapshot, never computed by
  /// a screen): subscriptions (T10, `subscriptions.dart`) and Upcoming's
  /// due dates. Empty before its first run.
  final List<SavedRecurrence> recurrences;

  /// The insights job has saved [recurrences] in their current shape. False
  /// before its first run (or after an upgrade, until it reruns): Subscriptions
  /// then says it is still looking rather than that it found none.
  final bool recurrencesSaved;

  /// The card bills the messages gave (T11, `card_bills.dart`), each with
  /// what was paid; newest due date first. Upcoming shows the unpaid ones.
  final List<CardBillView> cardBills;

  /// Groups and trips (T14), newest first, archived ones included.
  final List<GroupView> groups;

  /// The group with [id], if there is one.
  GroupView? group(int id) => groups.where((g) => g.id == id).firstOrNull;

  /// When this snapshot was loaded ("now" for its figures: days left in a
  /// budget). Without one, the evening of the last day in
  /// [dailySpendMinor].
  DateTime get asOf =>
      _asOf ?? DateTime(month.year, month.month, dailySpendMinor.isEmpty ? 1 : dailySpendMinor.length, 21);
  final DateTime? _asOf;

  /// Messages the user settled as not a payment, newest first.
  final List<SettledItem> settled;

  /// Payees whose payments are hidden ("Not a payment" for them), with how
  /// many of the loaded payments that hides: Settings lists them.
  final List<HiddenPayee> hiddenPayees;

  /// The Track-from date: nothing before it is counted (null in sample data).
  final DateTime? trackedFrom;

  /// What the user chose per payee, for the payees of [txns] (and any other
  /// the source knows); read through [payees].
  final Map<PayeeRef, PayeeChoices> payeeChoices;

  /// Payee memory over this snapshot (computed once per snapshot).
  PayeeMemory get payees => memo(#payees, () => PayeeMemory(payeeChoices, paymentsOf(txns)));

  bool get isEmpty => txns.isEmpty && upcoming.isEmpty && review.isEmpty && people.isEmpty && groups.isEmpty;

  /// Spend by category in [month] (insights over [txns]; computed once per
  /// snapshot).
  SpendResult get monthByCategory => memo(
    #monthByCategory,
    () => evaluate(SpendQuery(period: Period.month(month), groupBy: GroupBy.category), paymentsOf(txns)),
  );

  /// Values derived from this snapshot, computed once and kept on it (not in
  /// an `Expando`), so what the worker isolate computes before sending the
  /// snapshot comes back with it (PERF-1, `warmSnapshot`).
  final _memo = <Symbol, Object?>{};

  /// [compute]'s value for [key], computed at the first call.
  T memo<T>(Symbol key, T Function() compute) =>
      _memo.containsKey(key) ? _memo[key] as T : _memo[key] = compute();

  /// [monthByCategory] by [Category], largest first (ties by name).
  Map<Category, int> get spendByCategory {
    final out = <Category, int>{};
    for (final g in monthByCategory.groups) {
      final c = categoryOfKey(g.key);
      out[c] = (out[c] ?? 0) + g.totalMinor;
    }
    return out;
  }

  /// The month's figures as insights types them (left, change in percent).
  MonthToDate get figures => MonthToDate(
    month: Period.month(month),
    spentMinor: spentMinor,
    incomeMinor: incomeMinor,
    spentBeforeMinor: spentLastMonthMinor,
    daily: dailySpendMinor,
    byCategory: monthByCategory.groups,
  );
}

/// A payee whose payments "Not a payment" hides (all, or from [from] on),
/// and how many of the loaded payments it hides.
class HiddenPayee {
  const HiddenPayee(this.payee, this.name, {this.all = true, this.from, this.count = 0});
  final PayeeRef payee;
  final String name;
  final bool all;
  final DateTime? from;
  final int count;
}
