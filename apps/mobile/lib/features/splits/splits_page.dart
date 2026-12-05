import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/entry_actions.dart';
import '../../app/groups.dart';
import '../../app/payee_memory.dart';
import '../../app/paybacks.dart' show paybackUndone;
import '../../app/money_view.dart';
import '../../app/reminders.dart';
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/split_actions.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../../app/txn_detail.dart';
import '../activity/txn_sheet.dart';
import '../overview/overview_page.dart' show shortDate, splitsEmptyText;
import 'group_sheets.dart' show showGroupEditor;
import 'remind.dart';

/// Splits (spec §7): who owes whom. Each person's balance over their open
/// shares, and the split payments under them, each with Settle (and Undo).
/// A payment no longer recorded keeps its split, marked, until the user
/// deletes it. Reads the snapshot only; settling is one small write.
class SplitsPage extends StatelessWidget {
  const SplitsPage({
    super.key,
    this.people = const [],
    this.txns = const [],
    this.actions,
    this.details,
    this.decisions,
    this.knownPeople = const [],
    this.entries,
    this.payees,
    this.payeeMemory,
    this.accounts = const [],
    this.trackedFrom,
    this.reminders,
    this.groups = const [],
    this.openGroup,
  });
  final List<PersonBalance> people;

  /// Groups and trips (T14), newest first; archived ones are listed last.
  final List<GroupView> groups;

  /// Opens a group's page (the route opener's); null: groups only show.
  final Future<void> Function(BuildContext context, int groupId)? openGroup;

  /// Remind a person who owes you (T12) from their sheet; null: no Remind.
  final Reminders? reminders;

  /// The listed payments (a tapped share opens its payment's sheet).
  final List<Txn> txns;

  /// Settle, undo, edit and delete (without it the page only shows).
  final SplitActions? actions;
  final TxnDetailSource? details;
  final ReviewActions? decisions;
  final List<String> knownPeople;

  /// Change a category, edit or delete a payment entered by hand (its sheet).
  final EntryActions? entries;

  /// Change a payee's category (payee memory), from a payment's sheet.
  final PayeeActions? payees;
  final PayeeMemory? payeeMemory;
  final List<AccountChoice> accounts;

  /// The first day counted: payments entered by hand start there.
  final DateTime? trackedFrom;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final owed = owedToYou(people);
    final owe = youOwe(people);
    return ListView(
      padding: pagePadding(context),
      children: [
        const PageHeader('Spaces'),
        const SizedBox(height: Space.md),
        if (people.isEmpty && groups.isEmpty)
          const StateCard(
            icon: Icons.call_split,
            tone: StateTone.muted,
            title: 'No splits yet',
            detail: splitsEmptyText,
          )
        else ...[
          if (people.isNotEmpty)
            Surface(
              padding: const EdgeInsets.all(Space.xl),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Owed to you', style: labelStyle(context)),
                        const SizedBox(height: Space.xs),
                        Amount(owed, credit: owed > 0, style: t.titleLarge),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('You owe', style: labelStyle(context)),
                        const SizedBox(height: Space.xs),
                        Amount(owe, style: t.titleLarge),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          _Groups(
            groups: groups,
            onOpen: openGroup == null ? null : (id) => openGroup!(context, id),
            onNew: actions?.groups == null || openGroup == null
                ? null
                : () async {
                    final id = await showGroupEditor(context, groups: actions!.groups!, knownPeople: knownPeople);
                    if (id != null && context.mounted) await openGroup!(context, id);
                  },
          ),
          if (people.isNotEmpty && groups.isNotEmpty) const SectionTitle('People'),
          for (final p in people) ...[
            const SizedBox(height: Space.md),
            Surface(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    // Their sheet (F7): balance and Remind, rename, phone,
                    // UPI ids, merge.
                    onTap: actions?.people == null
                        ? null
                        : () => showSplitsPerson(
                            context,
                            people: actions!.people!,
                            name: p.name,
                            balance: p,
                            reminders: reminders,
                            paybacks: actions!.paybacks,
                          ),
                    borderRadius: BorderRadius.circular(Radii.tile),
                    child: Row(
                      children: [
                        _Initial(p.name, color: p.amountMinor > 0 ? c.positive : c.muted),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.name, style: t.titleMedium),
                              Text(
                                [
                                  p.amountMinor > 0
                                      ? 'owes you'
                                      : p.amountMinor < 0
                                      ? 'you owe'
                                      : 'settled up',
                                  // Money they sent that waits on their sheet (T13).
                                  if (p.suggestions.isNotEmpty)
                                    '${SplitReminder.rupees(p.suggestions.fold(0, (a, x) => a + x.amountMinor))} to match',
                                  if (p.amountMinor > 0 && p.remindedAt != null)
                                    remindedLabel(p.remindedAt!, reminders?.now() ?? DateTime.now()),
                                ].join(' · '),
                                style: t.bodySmall?.copyWith(color: c.muted),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        Amount(p.amountMinor.abs(), credit: p.amountMinor > 0, style: t.titleMedium),
                        if (actions?.people != null) Icon(Icons.chevron_right, color: c.muted),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  const Divider(height: 1),
                  RowGroup(
                    children: [
                      for (final g in p.groups)
                        _GroupLineRow(line: g, onOpen: openGroup == null ? null : () => openGroup!(context, g.groupId)),
                      for (final s in p.loosePayments)
                        _ShareRow(person: p.name, share: s, actions: actions, onOpen: () => _open(context, s.payment)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  /// A payment still listed opens its sheet (edit or delete the split
  /// there); an orphaned one offers to delete its split.
  Future<void> _open(BuildContext context, SplitPayment payment) async {
    final txn = txns.where((t) => t.id == payment.txnId).firstOrNull;
    if (txn != null) {
      await showTxnSheet(
        context,
        txn,
        details: details,
        decisions: decisions,
        splits: actions,
        knownPeople: knownPeople,
        entries: entries,
        payees: payees,
        payeeMemory: payeeMemory,
        accounts: accounts,
        trackedFrom: trackedFrom,
        groups: groups,
      );
      return;
    }
    final split = actions;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(payment.orphaned ? 'Payment no longer recorded' : payment.title),
        content: Text(
          payment.orphaned
              ? 'Its messages turned out not to be a payment, were merged into another, or were read again '
                    'with a different amount (then it is listed as a new payment: split that one and delete '
                    'this). Until you delete it, this split is kept but not counted.'
              : 'This payment is from before your Track-from date, so it is not listed in Activity.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep')),
          if (split != null)
            TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete split')),
        ],
      ),
    );
    if (delete != true || split == null) return;
    try {
      await split.deleteSplit(payment.txnId);
      messenger?.showSnackBar(const SnackBar(content: Text('Split deleted.')));
    } on Object catch (e) {
      debugPrint('Split delete failed: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't delete the split. Try again.")));
    }
  }
}

/// The Groups section: each open group on its card (name, dates, where the
/// owner stands), New group, and the archived ones in one quiet card.
class _Groups extends StatelessWidget {
  const _Groups({required this.groups, this.onOpen, this.onNew});
  final List<GroupView> groups;
  final void Function(int groupId)? onOpen;
  final VoidCallback? onNew;

  @override
  Widget build(BuildContext context) {
    final open = groups.where((g) => !g.archived).toList();
    final archived = groups.where((g) => g.archived).toList();
    if (groups.isEmpty && onNew == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Groups',
          action: onNew == null
              ? null
              : TextButton.icon(
                  key: const ValueKey('new-group'),
                  onPressed: onNew,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('New group'),
                ),
        ),
        if (groups.isEmpty)
          Surface(
            padding: const EdgeInsets.all(Space.lg),
            child: Text(
              'A trip, a flat or an event: put its payments in a group to see who pays whom at the end.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.of(context).muted),
            ),
          ),
        for (final (i, g) in open.indexed) ...[
          if (i > 0) const SizedBox(height: Space.md),
          _GroupCard(group: g, onTap: onOpen == null ? null : () => onOpen!(g.id)),
        ],
        if (archived.isNotEmpty) ...[
          if (open.isNotEmpty) const SizedBox(height: Space.md),
          Surface(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            child: RowGroup(
              children: [
                for (final g in archived) _GroupRow(group: g, onTap: onOpen == null ? null : () => onOpen!(g.id)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// An open group: name, dates and people, and the owner's net in it.
class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.group, this.onTap});
  final GroupView group;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final f = group.figures;
    final net = f.yourNetMinor;
    final dates = groupDates(group);
    return Surface(
      key: ValueKey('group-card-${group.id}'),
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.card),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Row(
            children: [
              IconDisc(Icons.groups_2_outlined, color: c.accent, size: 40),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(group.name, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      [if (dates.isNotEmpty) dates, '${1 + group.members.length} people'].join(' · '),
                      style: t.bodySmall?.copyWith(color: c.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (net == 0)
                    Text(
                      f.settled && group.entries.isNotEmpty ? 'Settled' : '—',
                      style: t.titleSmall?.copyWith(color: c.muted),
                    )
                  else
                    Amount(net.abs(), credit: net > 0, style: t.titleMedium),
                  Text(
                    net > 0
                        ? "you're owed"
                        : net < 0
                        ? 'you owe'
                        : 'of ${SplitReminder.rupees(f.totalMinor)}',
                    style: t.bodySmall?.copyWith(color: c.muted),
                  ),
                ],
              ),
              Icon(Icons.chevron_right, color: c.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// An archived group: a quiet row.
class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.group, this.onTap});
  final GroupView group;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return InkWell(
      key: ValueKey('group-row-${group.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            Icon(Icons.inventory_2_outlined, size: 18, color: c.muted),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                group.name,
                style: t.bodyMedium?.copyWith(color: c.muted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text('Archived', style: t.bodySmall?.copyWith(color: c.muted)),
          ],
        ),
      ),
    );
  }
}

/// A person's line in a group's settle-up plan, under them: opens the group.
class _GroupLineRow extends StatelessWidget {
  const _GroupLineRow({required this.line, this.onOpen});
  final PersonGroupLine line;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final owes = line.amountMinor > 0;
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Row(
          children: [
            Icon(Icons.groups_2_outlined, size: 18, color: c.muted),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.name,
                    style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    owes ? 'Owes you in the group' : 'You owe them in the group',
                    style: t.bodySmall?.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            Amount(line.amountMinor.abs(), credit: owes, style: t.bodyMedium),
            if (onOpen != null)
              SizedBox(
                width: 76,
                child: TextButton(onPressed: onOpen, child: const Text('Open')),
              ),
          ],
        ),
      ),
    );
  }
}

/// One payment under a person: what it was, their part, Settle or Undo.
class _ShareRow extends StatefulWidget {
  const _ShareRow({required this.person, required this.share, required this.onOpen, this.actions});
  final String person;
  final PersonShare share;
  final SplitActions? actions;
  final VoidCallback onOpen;

  @override
  State<_ShareRow> createState() => _ShareRowState();
}

class _ShareRowState extends State<_ShareRow> {
  var _busy = false;

  /// Undo of a share a friend's payment paid (T13): takes back what that
  /// payment paid, and it is never applied again.
  Future<void> _undoPayback(String creditId) async {
    final paybacks = widget.actions?.paybacks;
    if (paybacks == null) return _settle(false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      final reverted = await paybacks.undo(creditId);
      messenger?.showSnackBar(SnackBar(content: Text(paybackUndone(reverted))));
    } on Object catch (e) {
      debugPrint('Payback undo failed: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save that. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Marks the share paid in full ([settled]), or open again. Its Undo
  /// puts back what was paid before (a part payment stays).
  /// Reopening a share settled by hand after a friend's payment paid part of
  /// it goes back to that part (the payment stands; its own Undo is on the
  /// person's sheet).
  Future<void> _settle(bool settled) async {
    final actions = widget.actions!;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final txnId = widget.share.payment.txnId;
    final person = widget.person;
    final before = widget.share.paidMinor;
    final amount = widget.share.amountMinor;
    final partPaid = widget.share.settledBy?.paidAfterMinor ?? 0;
    setState(() => _busy = true);
    try {
      if (!settled && partPaid > 0 && partPaid < amount) {
        await actions.payShare(txnId, person, partPaid - amount, expectedPaid: amount);
      } else {
        await actions.settleShare(txnId, person, settled: settled);
      }
      messenger?.showSnackBar(
        SnackBar(
          content: Text(settled ? 'Settled with $person.' : 'Open again.'),
          action: settled
              ? SnackBarAction(
                  label: 'Undo',
                  onPressed: () =>
                      actions.payShare(txnId, person, before - amount, expectedPaid: amount).catchError((Object e) {
                        debugPrint('Settle undo failed: ${e.runtimeType}');
                        return const ShareChange(appliedMinor: 0, paidMinor: 0, amountMinor: 0, changed: false);
                      }),
                )
              : null,
        ),
      );
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Settle failed: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save that. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final s = widget.share;
    final p = s.payment;
    final at = p.at;
    final note = p.orphaned
        ? 'No longer recorded, not counted'
        : p.changed
        ? 'Amount changed'
        : null;
    final meta = [
      if (at != null) shortDate(at),
      if (s.partPaid)
        '${SplitReminder.rupees(s.paidMinor)} of ${SplitReminder.rupees(s.amountMinor)} paid back'
      else if (s.settledBy case final by? when s.settledByPayment)
        'Paid back ${shortDate(by.at)}'
      else if (s.settled)
        'Settled',
    ].join(' · ');
    // Not counted in any balance: muted, and deleted rather than settled.
    final quiet = s.settled || p.orphaned;
    return InkWell(
      onTap: widget.onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.title,
                    style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500, color: quiet ? c.muted : null),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        if (note != null) ...[
                          TextSpan(
                            text: note,
                            style: TextStyle(color: c.attention),
                          ),
                          if (meta.isNotEmpty) const TextSpan(text: ' · '),
                        ],
                        TextSpan(text: meta),
                      ],
                    ),
                    style: t.bodySmall?.copyWith(color: c.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            // What is still owed: a part paid shows its rest.
            Amount(
              s.partPaid ? s.openMinor : s.amountMinor,
              credit: !quiet && !p.credit,
              style: t.bodyMedium?.copyWith(color: quiet ? c.muted : null),
            ),
            if (widget.actions != null)
              SizedBox(
                width: 76,
                child: p.orphaned
                    ? TextButton(onPressed: widget.onOpen, child: const Text('Delete'))
                    : TextButton(
                        onPressed: _busy
                            ? null
                            : s.settledByPayment
                            ? () => _undoPayback(s.settledBy!.creditId)
                            : () => _settle(!s.settled),
                        child: Text(s.settled ? 'Undo' : 'Settle'),
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A person's initial on a round tint.
class _Initial extends StatelessWidget {
  const _Initial(this.name, {required this.color});
  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.of(context).tint(color)),
    child: Text(
      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color),
    ),
  );
}
