import 'package:material_ui/material_ui.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show cashAccountId;

import '../features/activity/txn_sheet.dart';
import '../features/entry/entry_sheet.dart';
import '../features/splits/split_editor.dart';
import 'entry_actions.dart';
import 'money_source.dart';
import 'payee_memory.dart';
import 'review_actions.dart';
import 'routes.dart';
import 'snapshot.dart';
import 'split_actions.dart';
import 'txn_detail.dart';

/// Opens what a route names over the tab the shell switched to: a sheet
/// (add, a payment, its split) or Settings. Shared by the device app and
/// the preview, which pass their own sources (the ledger, sample data).
/// Routes that are a tab only (review, splits, budget, ask, activity) need
/// nothing here. A payment no longer in the snapshot is ignored.
class RouteOpener {
  RouteOpener({
    required this.money,
    required this.details,
    required this.decisions,
    required this.splits,
    required this.entries,
    required this.payees,
    required this.openSettings,
    this.now,
  });

  final MoneyModel money;
  final TxnDetailSource details;
  final ReviewActions decisions;
  final SplitActions splits;
  final EntryActions entries;
  final PayeeActions payees;

  /// Pushes Settings, scrolled to [section] when given.
  final void Function(BuildContext context, {String? section}) openSettings;
  final DateTime Function()? now;

  Future<MoneySnapshot?> _data() async {
    if (money.snapshot == null) await money.refresh();
    return money.snapshot;
  }

  Txn? _txn(MoneySnapshot data, String id) => data.txns.where((t) => t.id == id).firstOrNull;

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
        await showTxnSheet(
          context,
          txn,
          details: details,
          decisions: decisions,
          splits: splits,
          knownPeople: data.knownPeople,
          entries: entries,
          payees: payees,
          payeeMemory: data.payees,
          accounts: data.accounts,
          trackedFrom: data.trackedFrom,
          // A question about its category (ask once) opens the picker.
          openCategory: section == TxnSection.category,
        );
      case SplitRoute(:final txnId):
        final data = await _data();
        final txn = data == null ? null : _txn(data, txnId);
        if (data == null || txn == null || !context.mounted) return;
        await showSplitEditor(context, txn, actions: splits, knownPeople: data.knownPeople);
      case ReviewRoute() || SplitsRoute() || BudgetRoute() || AskRoute() || ActivityRoute():
        break;
    }
  }
}
