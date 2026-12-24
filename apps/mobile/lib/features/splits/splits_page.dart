import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/entry_actions.dart';
import '../../app/receipts.dart';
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

/// Splits (spec §7): who owes whom. Groups, then one row per person with
/// where they stand; their split payments (each with Settle and Undo) and
/// group lines are on their sheet (owner, 2026-12-24: the page was
/// cluttered). Someone whose only dealings are in groups is listed there,
/// not again under People.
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
    this.receipts,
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

  /// Receipts on a payment's sheet (T19).
  final ReceiptActions? receipts;

  /// Change a payee's category (payee memory), from a payment's sheet.
  final PayeeActions? payees;
  final PayeeMemory? payeeMemory;
  final List<AccountChoice> accounts;

  /// The first day counted: payments entered by hand start there.
  final DateTime? trackedFrom;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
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
              child: Builder(
                builder: (context) {
                  Widget figure(String label, Widget amount) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: labelStyle(context)),
                      const SizedBox(height: Space.xs),
                      amount,
                    ],
                  );
                  final owedTo = figure('Owed to you', Amount(owed, credit: owed > 0, style: t.headlineSmall));
                  final youOweThem = figure('You owe', Amount(owe, style: t.headlineSmall));
                  // At large text one over the other, so neither amount breaks.
                  return largeText(context)
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            owedTo,
                            const SizedBox(height: Space.lg),
                            youOweThem,
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: owedTo),
                            Expanded(child: youOweThem),
                          ],
                        );
                },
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
          if (_listed.isNotEmpty) ...[
            if (groups.isNotEmpty) const SectionHeading('People') else const SizedBox(height: Space.md),
            GroupedRows(
              indent: Sizes.avatar + Space.md,
              children: [
                for (final p in _listed)
                  _PersonRow(person: p, reminders: reminders, onOpen: () => _openPerson(context, p)),
              ],
            ),
          ],
        ],
      ],
    );
  }

  /// People listed under People: everyone but those whose only dealings
  /// with the owner are in groups (their groups show them).
  List<PersonBalance> get _listed => [
    for (final p in people)
      if (p.loosePayments.isNotEmpty || p.groups.isEmpty || p.suggestions.isNotEmpty) p,
  ];

  /// [p]'s rows on their sheet: group lines, then payments with Settle.
  List<Widget> _rowsOf(BuildContext context, PersonBalance p) => [
    for (final g in p.groups)
      _GroupLineRow(line: g, onOpen: openGroup == null ? null : () => openGroup!(context, g.groupId)),
    for (final s in p.loosePayments)
      _ShareRow(person: p.name, share: s, actions: actions, onOpen: () => _open(context, s.payment)),
  ];

  /// Their sheet (F7): balance and Remind, their splits, rename, phone,
  /// UPI ids, merge; without the people actions, their splits alone.
  Future<void> _openPerson(BuildContext context, PersonBalance p) async {
    final rows = _rowsOf(context, p);
    if (actions?.people case final people?) {
      await showSplitsPerson(
        context,
        people: people,
        name: p.name,
        balance: p,
        reminders: reminders,
        paybacks: actions!.paybacks,
        splits: rows,
      );
      return;
    }
    await showAppSheet<void>(
      context,
      builder: (_) => SheetFrame(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
          children: [
            SheetHeader(title: p.name, subtitle: Text(_standing(p))),
            if (rows.isNotEmpty) PersonSplits(rows: rows),
          ],
        ),
      ),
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
        receipts: receipts,
        payees: payees,
        payeeMemory: payeeMemory,
        accounts: accounts,
        trackedFrom: trackedFrom,
        groups: groups,
        reminders: reminders,
        payments: txns,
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

/// The Groups section: each open group on its card (its cover badge, name,
/// dates, members and where the owner stands), New group, and the archived
/// ones in one quiet group of rows.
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
        SectionHeading(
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
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.of(context).muted),
            ),
          ),
        for (final (i, g) in open.indexed) ...[
          if (i > 0) const SizedBox(height: Space.md),
          _GroupCard(group: g, onTap: onOpen == null ? null : () => onOpen!(g.id)),
        ],
        if (archived.isNotEmpty) ...[
          if (open.isNotEmpty) const SizedBox(height: Space.md),
          GroupedRows(
            indent: Sizes.iconSmall + Space.md,
            children: [
              for (final g in archived) _GroupRow(group: g, onTap: onOpen == null ? null : () => onOpen!(g.id)),
            ],
          ),
        ],
      ],
    );
  }
}

/// An open group: its cover badge (a hue of its own, stable per id), name,
/// dates and people, the members' avatars, and the owner's net in it:
/// owed in positive, owing in the text colour (owing is not an error).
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
    final hue = CategoryColors.cover(group.id, c.brightness);
    // At large text the net goes under the name, so the name keeps its room.
    final large = largeText(context);
    final netLine = Column(
      crossAxisAlignment: large ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        if (net == 0)
          Text(f.settled && group.entries.isNotEmpty ? 'Settled' : '—', style: t.titleSmall?.copyWith(color: c.muted))
        else
          Amount(net.abs(), credit: net > 0, style: t.titleMedium),
        Text(
          net > 0
              ? "you're owed"
              : net < 0
              ? 'you owe'
              : 'of ${inlineAmount(context, f.totalMinor)}',
          style: t.bodySmall?.copyWith(color: net > 0 ? c.positive : c.muted),
        ),
      ],
    );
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
              CoverBadge(key: ValueKey('group-cover-${group.id}'), hue: hue),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(group.name, style: t.titleMedium, maxLines: large ? 2 : 1, overflow: TextOverflow.ellipsis),
                    Text(
                      [if (dates.isNotEmpty) dates, '${1 + group.members.length} people'].join(' · '),
                      style: t.bodySmall?.copyWith(color: c.muted),
                      maxLines: large ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (group.members.isNotEmpty) ...[
                      const SizedBox(height: Space.tight),
                      AvatarStack(names: ['You', for (final m in group.members) m.name], ownerFirst: true),
                    ],
                    if (large) ...[const SizedBox(height: Space.sm), netLine],
                  ],
                ),
              ),
              if (!large) ...[const SizedBox(width: Space.sm), netLine],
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
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Sizes.target),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Row(
            children: [
              Icon(Icons.inventory_2_outlined, size: Sizes.iconSmall, color: c.muted),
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
      ),
    );
  }
}

/// "owes you", "you owe" or "settled up".
String _standing(PersonBalance p) => p.amountMinor > 0
    ? 'owes you'
    : p.amountMinor < 0
    ? 'you owe'
    : 'settled up';

/// A person on the Spaces tab, one row: their initial, name, where they
/// stand and how many splits; their net (owed in positive, owing muted).
/// Opens their sheet, where the splits are.
class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.person, required this.onOpen, this.reminders});
  final PersonBalance person;
  final VoidCallback onOpen;
  final Reminders? reminders;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final p = person;
    final owes = p.amountMinor > 0;
    final open = p.loosePayments.where((s) => !s.settled && !s.payment.orphaned).length + p.groups.length;
    // At large text the net goes under the name.
    final large = largeText(context);
    final amount = Amount(
      p.amountMinor.abs(),
      credit: owes,
      style: rowAmountStyle(context).copyWith(color: p.amountMinor <= 0 ? c.muted : null),
    );
    return InkWell(
      key: ValueKey('person-row-${p.name}'),
      onTap: onOpen,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Sizes.target),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Row(
            children: [
              PersonAvatar(p.name, color: owes ? c.positive : c.muted),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      [
                        _standing(p),
                        if (open > 0) '$open ${open == 1 ? 'split' : 'splits'}',
                        // Money they sent that waits on their sheet (T13).
                        if (p.suggestions.isNotEmpty)
                          '${inlineAmount(context, p.suggestions.fold(0, (a, x) => a + x.amountMinor))} to match',
                        if (owes && p.remindedAt != null)
                          remindedLabel(p.remindedAt!, reminders?.now() ?? DateTime.now()),
                      ].join(' · '),
                      style: t.bodySmall?.copyWith(color: c.muted),
                      maxLines: large ? 3 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (large) amount,
                  ],
                ),
              ),
              if (!large) ...[const SizedBox(width: Space.sm), amount],
              Icon(Icons.chevron_right, color: c.muted),
            ],
          ),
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
    final info = Expanded(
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
    );
    final badge = CoverBadge(hue: CategoryColors.cover(line.groupId, c.brightness), size: Sizes.avatarSmall);
    final trailing = [
      Amount(
        line.amountMinor.abs(),
        credit: owes,
        style: t.bodyMedium?.copyWith(color: owes ? null : c.muted),
      ),
      if (onOpen != null) ...[const SizedBox(width: Space.sm), TonalButton(label: 'Open', onPressed: onOpen)],
    ];
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        // At large text the amount and Open go under the group.
        child: largeText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      badge,
                      const SizedBox(width: Space.sm),
                      info,
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: trailing),
                ],
              )
            : Row(
                children: [
                  badge,
                  const SizedBox(width: Space.sm),
                  info,
                  const SizedBox(width: Space.sm),
                  ...trailing,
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

  /// Settled (true) or opened again (false) from this row: the sheet it is
  /// on is not rebuilt by the reload, so it says so itself.
  bool? _here;

  /// Takes back a Settle made here: what was paid before comes back.
  Future<void> Function()? _takeBack;

  Future<void> _undoHere() async {
    final back = _takeBack;
    if (back == null) return;
    if (mounted) {
      setState(() {
        _here = false;
        _takeBack = null;
      });
    }
    await back();
  }

  /// Undo of a share a friend's payment paid (T13): takes back what that
  /// payment paid, and it is never applied again.
  Future<void> _undoPayback(String creditId) async {
    final paybacks = widget.actions?.paybacks;
    if (paybacks == null) return _settle(false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      final reverted = await paybacks.undo(creditId);
      if (mounted) setState(() => _here = false);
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
      if (mounted) {
        setState(() {
          _here = settled;
          _takeBack = settled
              ? () => actions.payShare(txnId, person, before - amount, expectedPaid: amount).then<void>(
                  (_) {},
                  onError: (Object e) => debugPrint('Settle undo failed: ${e.runtimeType}'),
                )
              : null;
        });
      }
      messenger?.showSnackBar(
        SnackBar(
          content: Text(settled ? 'Settled with $person.' : 'Open again.'),
          action: settled ? SnackBarAction(label: 'Undo', onPressed: _undoHere) : null,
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
    final settled = _here ?? s.settled;
    final byPayment = _here == null && s.settledByPayment;
    final note = p.orphaned
        ? 'No longer recorded, not counted'
        : p.changed
        ? 'Amount changed'
        : null;
    final meta = [
      if (at != null) shortDate(at),
      if (s.partPaid && _here == null)
        '${inlineAmount(context, s.paidMinor)} of ${inlineAmount(context, s.amountMinor)} paid back'
      else if (s.settledBy case final by? when byPayment)
        'Paid back ${shortDate(by.at)}'
      else if (settled)
        'Settled',
    ].join(' · ');
    // Not counted in any balance: muted, and deleted rather than settled.
    final quiet = settled || p.orphaned;
    final info = Column(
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
    );
    final trailing = [
      // What is still owed: a part paid shows its rest.
      Amount(
        s.partPaid && _here == null ? s.openMinor : s.amountMinor,
        credit: !quiet && !p.credit,
        style: t.bodyMedium?.copyWith(color: quiet ? c.muted : null),
      ),
      if (widget.actions != null) ...[
        const SizedBox(width: Space.sm),
        // Settle is the row's action (a tonal pill); Undo and Delete
        // are quiet.
        if (p.orphaned)
          TextButton(onPressed: widget.onOpen, child: const Text('Delete'))
        else if (settled)
          TextButton(
            onPressed: _busy
                ? null
                : _takeBack != null && _here == true
                ? _undoHere
                : byPayment
                ? () => _undoPayback(s.settledBy!.creditId)
                : () => _settle(false),
            child: const Text('Undo'),
          )
        else
          TonalButton(label: 'Settle', onPressed: _busy ? null : () => _settle(true)),
      ],
    ];
    return InkWell(
      onTap: widget.onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        // At large text the amount and the action go under the payment.
        child: largeText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  info,
                  const SizedBox(height: Space.xs),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: trailing),
                ],
              )
            : Row(
                children: [
                  Expanded(child: info),
                  const SizedBox(width: Space.sm),
                  ...trailing,
                ],
              ),
      ),
    );
  }
}
