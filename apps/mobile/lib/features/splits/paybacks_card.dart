import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/paybacks.dart';
import '../../app/reminders.dart' show SplitReminder;
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../overview/overview_page.dart' show shortDate;

/// On a person's sheet (T13): what their payments settled, each with Undo,
/// and their payments that matched none of their parts exactly ("₹500 from
/// Ravi on 23 Nov: settle part?"), which the owner settles or puts aside.
/// Every answer goes through [paybacks]; the screens reload after it, and
/// this card shows the outcome meanwhile.
class PaybacksCard extends StatefulWidget {
  const PaybacksCard({super.key, required this.balance, required this.paybacks});
  final PersonBalance balance;
  final Paybacks paybacks;

  /// Whether [balance] has anything for this card.
  static bool shows(PersonBalance balance) =>
      balance.suggestions.isNotEmpty || balance.payments.any((s) => s.settledBy != null);

  @override
  State<PaybacksCard> createState() => _PaybacksCardState();
}

class _PaybacksCardState extends State<PaybacksCard> {
  /// Answered here, by credit id: what the row says now.
  final _done = <String, String>{};
  String? _busy;

  String get _first => widget.balance.name.trim().split(RegExp(r'\s+')).first;

  Future<void> _answer(String creditId, Future<void> Function() write, String done, {String? snack}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = creditId);
    try {
      await write();
      if (mounted) setState(() => _done[creditId] = done);
      if (snack != null) messenger?.showSnackBar(SnackBar(content: Text(snack)));
    } on Object catch (e) {
      // The type only: never the amount or the person.
      debugPrint('Payback answer not saved: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save that. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// The open parts a suggestion can settle: theirs to pay, oldest first.
  List<PersonShare> get _open => [
    for (final s in widget.balance.payments.reversed)
      if (!s.settled && !s.payment.orphaned && !s.payment.credit && s.amountMinor > 0) s,
  ];

  Future<void> _settlePart(PaybackSuggestion x) async {
    final open = _open;
    final chosen = await showDialog<List<PersonShare>>(
      context: context,
      builder: (context) => _PartDialog(suggestion: x, open: open),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    await _answer(
      x.creditId,
      () => widget.paybacks.settleWith(
        x.creditId,
        txnIds: [for (final s in chosen) s.payment.txnId],
        about: titlesAbout([for (final s in chosen) s.payment.title]),
      ),
      'Settled',
      snack: 'Settled with $_first.',
    );
  }

  @override
  Widget build(BuildContext context) {
    // One row per payment that settled something (a whole balance settles
    // several parts at once), newest first.
    final settled = <String, (SettledBy, List<PersonShare>)>{};
    for (final s in widget.balance.payments) {
      if (s.settledBy case final by?) (settled[by.creditId] ??= (by, [])).$2.add(s);
    }
    final rows = [
      for (final x in widget.balance.suggestions) _suggestion(context, x),
      for (final (by, shares) in settled.values) _settled(context, by, shares),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Surface(
      key: const ValueKey('paybacks'),
      level: SurfaceLevel.raised,
      radius: Radii.tile,
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
      child: RowGroup(children: rows),
    );
  }

  Widget _settled(BuildContext context, SettledBy by, List<PersonShare> shares) {
    final c = AppColors.of(context);
    final done = _done[by.creditId];
    return _PaybackRow(
      key: ValueKey('payback-${by.creditId}'),
      icon: Icons.handshake_outlined,
      color: c.accent,
      title: titlesAbout([for (final s in shares) s.payment.title]),
      amountMinor: by.amountMinor,
      detail: done ?? 'Settled by their payment on ${shortDate(by.at)}',
      actions: [
        if (done == null)
          TextButton(
            key: ValueKey('payback-undo-${by.creditId}'),
            onPressed: _busy != null
                ? null
                : () => _answer(
                    by.creditId,
                    () => widget.paybacks.undo(by.creditId),
                    'Open again. This payment will not settle it again.',
                    snack: 'Open again.',
                  ),
            child: const Text('Undo'),
          ),
      ],
    );
  }

  Widget _suggestion(BuildContext context, PaybackSuggestion x) {
    final c = AppColors.of(context);
    final done = _done[x.creditId];
    return _PaybackRow(
      key: ValueKey('payback-${x.creditId}'),
      icon: Icons.payments_outlined,
      color: c.attention,
      title: '${SplitReminder.rupees(x.amountMinor)} from $_first on ${shortDate(x.at)}',
      detail: done ?? 'It matches none of their splits exactly. Settle part?',
      actions: [
        if (done == null) ...[
          TextButton(
            key: ValueKey('payback-dismiss-${x.creditId}'),
            onPressed: _busy != null
                ? null
                : () => _answer(x.creditId, () => widget.paybacks.dismiss(x.creditId), 'Not for splits.'),
            child: const Text('Not for splits'),
          ),
          FilledButton.tonal(
            key: ValueKey('payback-settle-${x.creditId}'),
            onPressed: _busy != null || _open.isEmpty ? null : () => _settlePart(x),
            child: const Text('Settle…'),
          ),
        ],
      ],
    );
  }
}

/// One row of [PaybacksCard]: an icon, what, how much, a line, buttons.
class _PaybackRow extends StatelessWidget {
  const _PaybackRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
    this.amountMinor,
    this.actions = const [],
  });
  final IconData icon;
  final Color color;
  final String title;
  final String detail;
  final int? amountMinor;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconDisc(icon, color: color, size: 36),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: Space.xxs),
                    Text(detail, style: t.bodySmall?.copyWith(color: c.muted)),
                  ],
                ),
              ),
              if (amountMinor case final a?) ...[
                const SizedBox(width: Space.sm),
                Amount(a, paiseIfAny: true, style: t.bodyMedium),
              ],
            ],
          ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Wrap(alignment: WrapAlignment.end, spacing: Space.xs, children: actions),
            ),
        ],
      ),
    );
  }
}

/// "What did ₹500 pay for?": one open part, or all of them. The parts
/// picked are settled in full (a share is open or settled; the user
/// decides, never the app).
class _PartDialog extends StatelessWidget {
  const _PartDialog({required this.suggestion, required this.open});
  final PaybackSuggestion suggestion;
  final List<PersonShare> open;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final all = open.fold(0, (a, s) => a + s.amountMinor);
    Widget option(String key, String title, String? detail, int amount, List<PersonShare> pick) => SimpleDialogOption(
      key: ValueKey('payback-part-$key'),
      onPressed: () => Navigator.of(context).pop(pick),
      padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (detail != null) Text(detail, style: t.bodySmall?.copyWith(color: c.muted)),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          Amount(amount, paiseIfAny: true, style: t.bodyMedium),
        ],
      ),
    );
    return SimpleDialog(
      title: Text('What did ${SplitReminder.rupees(suggestion.amountMinor)} pay for?'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.sm),
          child: Text(
            'The split you pick is marked settled in full. Undo reopens it.',
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
        ),
        for (final s in open)
          option(
            s.payment.txnId,
            s.payment.title,
            s.payment.at == null ? null : shortDate(s.payment.at!),
            s.amountMinor,
            [s],
          ),
        if (open.length > 1) option('all', 'Everything they owe', null, all, open),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: Space.md),
            child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          ),
        ),
      ],
    );
  }
}
