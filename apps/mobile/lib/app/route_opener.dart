import 'package:material_ui/material_ui.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show cashAccountId;

import '../features/activity/txn_sheet.dart';
import '../features/ask/ask_sheet.dart';
import '../features/budgets/budgets_page.dart';
import '../features/entry/entry_sheet.dart';
import '../features/overview/bill_sheet.dart';
import '../features/splits/group_page.dart';
import '../features/splits/remind.dart';
import '../features/splits/split_editor.dart';
import '../features/subscriptions/subscriptions_page.dart';
import 'ask.dart';
import 'budgets.dart';
import 'card_bills.dart';
import 'entry_actions.dart';
import 'receipts.dart';
import 'money_source.dart';
import 'nudges/nudge.dart';
import 'nudges/nudge_center.dart';
import 'insights.dart' show personKey;
import 'payee_memory.dart';
import 'quick_labels.dart' show quickLabelTagOf;
import 'people.dart';
import 'reminders.dart';
import 'review_actions.dart';
import 'route_focus.dart';
import 'routes.dart';
import 'snapshot.dart';
import 'split_actions.dart';
import 'txn_detail.dart';
import 'unusual_charges.dart' show unusualTagOf;

/// Opens what a route names over the tab the shell switched to: a sheet
/// (add, a payment, its split), the Budgets or Subscriptions page or Settings. Shared by the device app and
/// the preview, which pass their own sources (the ledger, sample data).
/// Activity's day, week and filter go to its page through [activity].
/// `money://splits/<person id>` opens that person's sheet (balance, Remind);
/// `money://splits/group/<id>` that group's page (T14).
/// `money://ask` opens Ask's sheet (T18). Routes that are a tab only
/// (review, splits without a person) need nothing here. A payment or person no longer there is ignored.
class RouteOpener {
  RouteOpener({
    required this.money,
    required this.details,
    required this.decisions,
    required this.splits,
    required this.entries,
    this.receipts,
    required this.payees,
    required this.openSettings,
    this.budgets,
    this.bills,
    this.activity,
    this.reminders,
    this.nudges,
    this.ask,
    this.now,
  });

  final MoneyModel money;
  final TxnDetailSource details;
  final ReviewActions decisions;
  final SplitActions splits;
  final EntryActions entries;

  /// Receipts on a payment's sheet (T19).
  final ReceiptActions? receipts;
  final PayeeActions payees;

  /// Setting budgets (the Budgets page); null: `money://budget` only shows
  /// the Overview.
  final BudgetActions? budgets;

  /// Marking a card bill paid by hand (its sheet); null: the sheet is read
  /// only.
  final CardBillActions? bills;

  /// Reminding a person who owes (T12) from their sheet; null: no Remind.
  final Reminders? reminders;

  /// Where Activity's page takes its route from (its day or week, filter).
  final RouteFocus<ActivityRoute>? activity;

  /// Notifications: a payment opened from outside (an unusual charge's
  /// "Open" button keeps its notification; T17) takes its alert back.
  final NudgeCenter? nudges;

  /// Asking questions (T18, `money://ask`); null: the link only shows the
  /// Overview.
  final AskService? ask;

  /// Pushes Settings, scrolled to [section] when given.
  final void Function(BuildContext context, {String? section}) openSettings;
  final DateTime Function()? now;

  Future<MoneySnapshot?> _data() async {
    if (money.snapshot == null) await money.refresh();
    return money.snapshot;
  }

  Txn? _txn(MoneySnapshot data, String id) => data.txns.where((t) => t.id == id).firstOrNull;

  /// [txn]'s sheet, with this opener's sources.
  Future<void> _sheet(BuildContext context, MoneySnapshot data, Txn txn, {bool openCategory = false}) => showTxnSheet(
    context,
    txn,
    details: details,
    decisions: decisions,
    splits: splits,
    knownPeople: data.knownPeople,
    entries: entries,
    receipts: receipts,
    payees: payees,
    payeeMemory: data.payees,
    accounts: data.accounts,
    trackedFrom: data.trackedFrom,
    openCategory: openCategory,
    groups: data.groups,
    reminders: reminders,
    payments: data.txns,
  );

  Future<void> call(BuildContext context, AppRoute route) async {
    switch (route) {
      case SettingsRoute(:final section):
        openSettings(context, section: section);
      case AddRoute(:final direction, :final cash):
        final data = await _data();
        if (data == null || !context.mounted) return;
        await showEntrySheet(
          context,
          actions: entries,
          accounts: data.accounts,
          trackedFrom: data.trackedFrom,
          payees: data.payees,
          lastAccount: data.lastEntryAccount,
          credit: direction == AddDirection.received,
          account: cash ? cashAccountId : null,
          now: now,
        );
      case TxnRoute(:final id, :final section):
        final data = await _data();
        final txn = data == null ? null : _txn(data, id);
        if (data == null || txn == null || !context.mounted) return;
        if (nudges case final center? when txn.unusual != null) {
          try {
            await center.cancel(NudgeKind.unusual, unusualTagOf(id));
          } on Object catch (e) {
            debugPrint('Unusual alert not taken back: ${e.runtimeType}');
          }
          if (!context.mounted) return;
        }
        // A quick label's "Other…" (T21) opens the picker from a button,
        // which leaves its notification up: it goes now, as after a tap.
        if (nudges case final center? when section == TxnSection.category) {
          try {
            await center.cancel(NudgeKind.quickLabel, quickLabelTagOf(id));
          } on Object catch (e) {
            debugPrint('Quick label not taken back: ${e.runtimeType}');
          }
          if (!context.mounted) return;
        }
        // A question about its category (ask once, a quick label's
        // "Other…") opens the picker.
        await _sheet(context, data, txn, openCategory: section == TxnSection.category);
      case SplitRoute(:final txnId):
        final data = await _data();
        final txn = data == null ? null : _txn(data, txnId);
        if (data == null || txn == null || !context.mounted) return;
        await showSplitEditor(context, txn, actions: splits, knownPeople: data.knownPeople);
      case SubscriptionsRoute():
        if (!context.mounted) return;
        await showSubscriptions(
          context,
          money: money,
          payees: payees,
          openPayment: (context, txn) async {
            final data = await _data();
            if (data != null && context.mounted) await _sheet(context, data, txn);
          },
        );
      case BillRoute(:final card, :final dueOn):
        final data = await _data();
        final bill = data?.cardBills.where((b) => b.card == card && b.dueOn == dueOn).firstOrNull;
        if (data == null || bill == null || !context.mounted) return;
        await showBillSheet(context, bill, actions: bills, now: now?.call() ?? data.asOf);
      case BudgetRoute():
        final actions = budgets;
        if (actions == null || !context.mounted) return;
        await showBudgets(context, money: money, actions: actions);
      case ActivityRoute():
        activity?.open(route);
      case SplitsRoute(:final personId?):
        await _person(context, personId);
      case GroupRoute(:final groupId):
        await openGroup(context, groupId);
      case AskRoute():
        final service = ask;
        if (service == null || !context.mounted) return;
        await showAsk(
          context,
          money: money,
          ask: service,
          openPayment: (context, txn) async {
            final data = await _data();
            if (data != null && context.mounted) await _sheet(context, data, txn);
          },
        );
      case ReviewRoute() || SplitsRoute():
        break;
    }
  }

  /// Group [groupId]'s page (its payments open their sheets); nothing when
  /// it is gone or groups are not offered.
  Future<void> openGroup(BuildContext context, int groupId) async {
    final groups = splits.groups;
    var data = await _data();
    // Just made: the reload may not be in yet.
    if (data != null && data.group(groupId) == null) {
      await money.refresh();
      data = money.snapshot;
    }
    if (groups == null || data?.group(groupId) == null || !context.mounted) return;
    await showGroup(
      context,
      money: money,
      groups: groups,
      groupId: groupId,
      openPayment: (context, txn) async {
        final data = await _data();
        if (data != null && context.mounted) await _sheet(context, data, txn);
      },
    );
  }

  /// The sheet of the person with id [personId] (F7), with their balance
  /// from the snapshot when they have one.
  Future<void> _person(BuildContext context, String personId) async {
    final people = splits.people;
    final id = int.tryParse(personId);
    if (people == null || id == null) return;
    final data = await _data();
    final KnownPerson? person;
    try {
      person = (await people.actions.allPeople()).where((p) => p.id == id).firstOrNull;
    } on Object catch (e) {
      debugPrint('People not read: ${e.runtimeType}');
      return;
    }
    if (person == null || !context.mounted) return;
    final balance = data?.people
        .where((b) => b.personId == id || (b.personId == null && personKey(b.name) == personKey(person!.name)))
        .firstOrNull;
    await showSplitsPerson(
      context,
      people: people,
      name: person.name,
      balance: balance,
      reminders: reminders,
      paybacks: splits.paybacks,
    );
  }
}
