import 'package:material_ui/material_ui.dart';

import '../../app/controls.dart';
import '../../app/own_moves.dart';
import '../../app/snapshot.dart';
import '../../app/theme.dart';

/// The payment sheet's word on a move between the owner's accounts (F4h):
/// what it is, and "Not a move" (with Undo) when [moves] is given. A cash
/// withdrawal says it moved to cash.
List<Widget> moveTxnActions(BuildContext context, Txn txn, MoveActions? moves) {
  final t = Theme.of(context).textTheme;
  final muted = t.bodySmall?.copyWith(color: AppColors.of(context).muted);
  final move = txn.move;
  final id = txn.id;
  if (txn.cash) {
    return [
      Text(
        'A cash withdrawal: counted as moved to your cash, not as spend. Cash you spend counts when you add it.',
        key: const ValueKey('txn-cash-note'),
        style: muted,
      ),
    ];
  }
  if (move == null || id == null) return const [];
  final other = move.otherAccount;
  return [
    Text(
      '${move.out ? 'Moved to' : 'Moved from'} ${other ?? 'another of your accounts'}, '
      '${move.confirmed ? 'as you said' : 'found by the matching money in and out'}. Neither spend nor income.',
      key: const ValueKey('txn-move-note'),
      style: muted,
    ),
    if (moves != null)
      TonalButton(
        key: const ValueKey('txn-move-not'),
        label: 'Not a move',
        icon: Icons.call_split,
        onPressed: () async {
          final messenger = ScaffoldMessenger.maybeOf(context);
          final navigator = Navigator.of(context);
          final (debit, credit) = move.pairWith(id);
          try {
            await moves.notMove(debit, [credit]);
            if (navigator.mounted) navigator.pop();
            messenger?.showSnackBar(
              SnackBar(
                content: const Text('Counted as spend and income again.'),
                action: SnackBarAction(label: 'Undo', onPressed: () => moves.forgetMove(debit, credit)),
              ),
            );
          } on Object catch (e) {
            debugPrint('Move not saved: ${e.runtimeType}');
            messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save. Try again.")));
          }
        },
      ),
  ];
}
