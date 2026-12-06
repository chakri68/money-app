import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/paybacks.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../overview/overview_page.dart' show shortDate;

/// On a person's sheet (T13): what their payments paid, each with Undo,
/// and their payments not applied by themselves ("₹500 from Ravi on 23
/// Nov"), which the owner applies or puts aside. A payment only ever pays
/// what is open, never more than it was; the rest is noted. Every answer
/// goes through [paybacks]; the screens reload after it, and this card
/// shows the outcome meanwhile.
class PaybacksCard extends StatefulWidget {
  const PaybacksCard({super.key, required this.balance, required this.paybacks});
  final PersonBalance balance;
  final Paybacks paybacks;

  /// Whether [balance] has anything for this card.
  static bool shows(PersonBalance balance) =>
      balance.suggestions.isNotEmpty ||
      balance.paidInGroups.isNotEmpty ||
      balance.payments.any((s) => s.settledBy != null);

  @override
  State<PaybacksCard> createState() => _PaybacksCardState();
}

class _PaybacksCardState extends State<PaybacksCard> {
  /// Answered here, by credit id: what the row says now.
  final _done = <String, String>{};
  String? _busy;

  /// Saves an answer: [write] gives what the row says after it (and the
  /// snack bar).
  Future<void> _answer(String creditId, Future<String> Function() write) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = creditId);
    try {
      final done = await write();
      if (mounted) setState(() => _done[creditId] = done);
      messenger?.showSnackBar(SnackBar(content: Text(done)));
    } on Object catch (e) {
      // The type only: never the amount or the person.
      debugPrint('Payback answer not saved: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save that. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// The parts a payment can pay: theirs in no group, with something open,
  /// oldest first (a group's parts are paid through its line).
  List<PersonShare> get _open => [
    for (final s in widget.balance.loosePayments.reversed)
      if (!s.payment.orphaned && !s.payment.credit && s.openMinor > 0) s,
  ];

  /// What they pay the owner in each group (T14).
  List<PersonGroupLine> get _lines => [
    for (final l in widget.balance.groups)
      if (l.amountMinor > 0) l,
  ];

  Map<String, String> get _titles => {for (final s in widget.balance.payments) s.payment.txnId: s.payment.title};

  Future<void> _apply(PaybackSuggestion x, List<String> txnIds) => _answer(
    x.creditId,
    () async => paybackApplied(await widget.paybacks.settleWith(x.creditId, txnIds: txnIds, titles: _titles)),
  );

  Future<void> _inGroup(PaybackSuggestion x, PersonGroupLine line) =>
      _answer(x.creditId, () async => paybackApplied(await widget.paybacks.settleInGroup(x.creditId, line: line)));

  Future<void> _choose(PaybackSuggestion x) async {
    // The dialog's route sits above the shell's privacy mode: carry it over.
    final privacy = PrivacyMode.of(context);
    final chosen = await showDialog<Object>(
      context: context,
      builder: (context) {
        final dialog = _PartDialog(suggestion: x, open: _open, lines: _lines);
        return privacy == null ? dialog : PrivacyMode(notifier: privacy, child: dialog);
      },
    );
    if (!mounted) return;
    switch (chosen) {
      case final PersonGroupLine line:
        await _inGroup(x, line);
      case final List<PersonShare> shares when shares.isNotEmpty:
        await _apply(x, [for (final s in shares) s.payment.txnId]);
    }
  }

  @override
  Widget build(BuildContext context) {
    // One row per payment that paid something (a whole balance pays several
    // parts at once), newest first.
    final settled = <String, (SettledBy, List<PersonShare>)>{};
    for (final s in widget.balance.payments) {
      if (s.settledBy case final by?) (settled[by.creditId] ??= (by, [])).$2.add(s);
    }
    final rows = [
      for (final x in widget.balance.suggestions) _suggestion(context, x),
      for (final (by, shares) in settled.values)
        if (!widget.balance.paidInGroups.any((g) => g.creditId == by.creditId)) _settled(context, by, shares),
      for (final g in widget.balance.paidInGroups) _inGroupRow(context, g),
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
    final part = shares.any((s) => !s.settledByPayment);
    return _PaybackRow(
      key: ValueKey('payback-${by.creditId}'),
      icon: Icons.handshake_outlined,
      color: c.positive,
      title: titlesAbout([for (final s in shares) s.payment.title]),
      amountMinor: by.amountMinor,
      detail: done ?? '${part ? 'Part paid' : 'Settled'} by their payment on ${shortDate(by.at)}',
      actions: [
        if (done == null)
          TextButton(
            key: ValueKey('payback-undo-${by.creditId}'),
            onPressed: _busy != null
                ? null
                : () => _answer(by.creditId, () async => paybackUndone(await widget.paybacks.undo(by.creditId))),
            child: const Text('Undo'),
          ),
      ],
    );
  }

  /// A payment that settled their line in a group (T14), with Undo.
  Widget _inGroupRow(BuildContext context, GroupPaidBack g) {
    final c = AppColors.of(context);
    final done = _done[g.creditId];
    return _PaybackRow(
      key: ValueKey('payback-${g.creditId}'),
      icon: Icons.groups_2_outlined,
      color: c.positive,
      title: g.about,
      amountMinor: g.amountMinor,
      detail: done ?? 'Paid in the group by their payment on ${shortDate(g.at)}',
      actions: [
        if (done == null)
          TextButton(
            key: ValueKey('payback-undo-${g.creditId}'),
            onPressed: _busy != null
                ? null
                : () => _answer(g.creditId, () async => paybackUndone(await widget.paybacks.undo(g.creditId))),
            child: const Text('Undo'),
          ),
      ],
    );
  }

  Widget _suggestion(BuildContext context, PaybackSuggestion x) {
    final c = AppColors.of(context);
    final done = _done[x.creditId];
    final first = widget.balance.name.trim().split(RegExp(r'\s+')).first;
    final exact = x.exact;
    final line = _lines.where((l) => l.groupId == x.groupId).firstOrNull;
    return _PaybackRow(
      key: ValueKey('payback-${x.creditId}'),
      icon: Icons.payments_outlined,
      color: c.attention,
      title: '${inlineAmount(context, x.amountMinor)} from $first on ${shortDate(x.at)}',
      detail: done ?? (exact ? 'Matches ${x.about} exactly.' : 'Not an exact match for any split.'),
      actions: [
        if (done == null) ...[
          TextButton(
            key: ValueKey('payback-dismiss-${x.creditId}'),
            onPressed: _busy != null
                ? null
                : () => _answer(x.creditId, () async {
                    await widget.paybacks.dismiss(x.creditId);
                    return 'Not for splits.';
                  }),
            child: const Text('Not for splits'),
          ),
          if (exact && (x.groupId == null || line != null))
            TonalButton(
              key: ValueKey('payback-settle-${x.creditId}'),
              onPressed: _busy != null ? null : () => line != null ? _inGroup(x, line) : _apply(x, x.matches),
              label: 'Settle ${x.about}',
            )
          else
            TonalButton(
              key: ValueKey('payback-settle-${x.creditId}'),
              onPressed: _busy != null || (_open.isEmpty && _lines.isEmpty) ? null : () => _choose(x),
              label: 'Apply…',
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
              IconDisc(icon, color: color, size: Sizes.discSmall),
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
                // Money they sent: coming in.
                Amount(a, paiseIfAny: true, credit: true, style: rowAmountStyle(context)),
              ],
            ],
          ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm, left: Sizes.discSmall + Space.md),
              child: Wrap(alignment: WrapAlignment.end, spacing: Space.sm, runSpacing: Space.sm, children: actions),
            ),
        ],
      ),
    );
  }
}

/// "What did ₹500 pay for?": one open part, or everything they owe
/// (oldest first). It pays what is open of each, never more than the
/// payment; what is more than they owe stays money received.
class _PartDialog extends StatelessWidget {
  const _PartDialog({required this.suggestion, required this.open, this.lines = const []});
  final PaybackSuggestion suggestion;
  final List<PersonShare> open;

  /// What they pay the owner in groups (T14): a line is paid as a whole.
  final List<PersonGroupLine> lines;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final money = suggestion.amountMinor;
    final all = open.fold(0, (a, s) => a + s.openMinor);
    String pays(int openMinor) => money < openMinor
        ? 'Pays ${inlineAmount(context, money)} of ${inlineAmount(context, openMinor)}'
        : money > openMinor
        ? '${inlineAmount(context, money - openMinor)} more than owed'
        : 'Pays it exactly';
    Widget option(String key, String title, String detail, int amount, Object pick) => SimpleDialogOption(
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
                Text(detail, style: t.bodySmall?.copyWith(color: c.muted)),
              ],
            ),
          ),
          const SizedBox(width: Space.sm),
          Amount(amount, paiseIfAny: true, style: t.bodyMedium),
        ],
      ),
    );
    return SimpleDialog(
      title: Text('What did ${inlineAmount(context, money)} pay for?'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.sm),
          child: Text(
            'It pays what is still owed, never more than ${inlineAmount(context, money)}. Undo takes it back.',
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
        ),
        for (final s in open)
          option(
            s.payment.txnId,
            s.payment.title,
            [if (s.payment.at != null) shortDate(s.payment.at!), pays(s.openMinor)].join(' · '),
            s.openMinor,
            [s],
          ),
        if (open.length > 1) option('all', 'Everything they owe', 'Oldest first · ${pays(all)}', all, open),
        for (final l in lines)
          option('group-${l.groupId}', l.name, 'What they owe in the group · ${pays(l.amountMinor)}', l.amountMinor, l),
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
