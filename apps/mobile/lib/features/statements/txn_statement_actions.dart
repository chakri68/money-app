import 'package:material_ui/material_ui.dart';

import '../../app/controls.dart';
import '../../app/snapshot.dart';
import '../../app/statements.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../../app/txn_detail.dart';

/// The payment sheet's actions for statement rows (F4f): "Not the same
/// payment" for a row the matcher put on a payment that other evidence
/// backs (it becomes its own payment: `separate`), and the account's type
/// when a statement backs it (the owner's correction).
List<Widget> statementTxnActions(BuildContext context, Txn txn, TxnDetail detail, StatementActions statements) {
  final rows = [
    for (final m in detail.messages)
      if (m.statementRow && m.messageId != null) m,
  ];
  if (rows.isEmpty) return const [];
  return [
    if (detail.messages.length > 1)
      for (final m in rows)
        TonalButton(
          key: ValueKey('txn-statement-separate-${m.messageId}'),
          label: rows.length == 1 ? 'Statement row: not the same payment' : 'Row of ${statementDayOf(m)}: not the same',
          icon: Icons.call_split,
          onPressed: () => _separate(context, statements, m.messageId!),
        ),
    if (txn.accountId case final id?)
      TonalButton(
        key: const ValueKey('txn-account-kind'),
        label: 'Account type',
        icon: Icons.account_balance_wallet_outlined,
        onPressed: () => _kind(context, statements, id),
      ),
  ];
}

String statementDayOf(LinkedMessage m) => m.at == null ? 'the statement' : statementDay(m.at!);

Future<void> _separate(BuildContext context, StatementActions statements, String messageId) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Not the same payment?'),
      content: const Text(
        'The statement row becomes a payment of its own. Do this only if it is a different payment.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          key: const ValueKey('txn-statement-separate-confirm'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Separate'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await statements.separate(messageId);
    if (navigator.mounted) navigator.pop();
    messenger?.showSnackBar(const SnackBar(content: Text('Separated. The row is its own payment now.')));
  } on Object catch (e) {
    debugPrint('Separate failed: ${e.runtimeType}');
    messenger?.showSnackBar(const SnackBar(content: Text("Couldn't separate it. Try again.")));
  }
}

Future<void> _kind(BuildContext context, StatementActions statements, String accountId) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final kind = await showAppSheet<StatementAccountKind>(
    context,
    routeSettings: const RouteSettings(name: 'sheet'),
    builder: (context) => SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(title: 'Account type', subtitle: Text('What this account is')),
            const SizedBox(height: Space.md),
            GroupedRows(
              children: [
                for (final k in StatementAccountKind.values)
                  ListRow(
                    key: ValueKey('txn-account-kind-${k.name}'),
                    title: k.label,
                    subtitle: switch (k) {
                      StatementAccountKind.bank => 'A savings or current account, or its debit card',
                      StatementAccountKind.card => 'A credit card (its balance is what you owe)',
                      StatementAccountKind.wallet => 'A prepaid wallet',
                    },
                    onTap: () => Navigator.pop(context, k),
                  ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(
              'Statements and payments on it are matched again with this.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.of(context).muted),
            ),
          ],
        ),
      ),
    ),
  );
  if (kind == null) return;
  try {
    await statements.setAccountKind(accountId, kind);
    messenger?.showSnackBar(SnackBar(content: Text('Saved: ${kind.label.toLowerCase()}.')));
  } on Object catch (e) {
    debugPrint('Account type not saved: ${e.runtimeType}');
    messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save. Try again.")));
  }
}
