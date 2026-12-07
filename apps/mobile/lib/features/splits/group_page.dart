import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/groups.dart';
import '../../app/money_source.dart';
import '../../app/money_view.dart' show PageHeader, StateCard, StateTone;
import '../../app/people.dart';
import '../../app/reminders.dart';
import '../../app/settings_frame.dart';
import '../../app/share.dart' show ShareUnavailable;
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../overview/overview_page.dart' show shortDate;
import 'group_sheets.dart';
import 'remind.dart';

/// Opens a payment's sheet (the device's and the preview's own sources).
typedef OpenGroupPayment = Future<void> Function(BuildContext context, Txn txn);

/// Pushes group [groupId]'s page (T14); it follows [money].
Future<void> showGroup(
  BuildContext context, {
  required MoneyModel money,
  required Groups groups,
  required int groupId,
  OpenGroupPayment? openPayment,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => GroupPage(money: money, groups: groups, groupId: groupId, openPayment: openPayment),
  ),
);

/// A group's page: what was spent together, the settle-up plan, everyone's
/// figures and its payments. Reads the snapshot only (figures from insights,
/// `GroupView.figures`); each button is one small write through [groups].
class GroupPage extends StatelessWidget {
  const GroupPage({super.key, required this.money, required this.groups, required this.groupId, this.openPayment});
  final MoneyModel money;
  final Groups groups;
  final int groupId;
  final OpenGroupPayment? openPayment;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: money,
    builder: (context, _) => switch (money.snapshot) {
      final data? => switch (data.group(groupId)) {
        final g? => GroupScreen(data: data, group: g, groups: groups, openPayment: openPayment),
        null => const SettingsFrame(
          title: 'Group',
          children: [
            SizedBox(height: Space.lg),
            StateCard(
              icon: Icons.group_outlined,
              tone: StateTone.muted,
              title: 'This group is gone',
              detail: 'It was deleted.',
            ),
          ],
        ),
      },
      null => const SettingsFrame(title: 'Group', children: []),
    },
  );
}

/// A group's page over one snapshot.
class GroupScreen extends StatefulWidget {
  const GroupScreen({super.key, required this.data, required this.group, required this.groups, this.openPayment});
  final MoneySnapshot data;
  final GroupView group;
  final Groups groups;
  final OpenGroupPayment? openPayment;

  @override
  State<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends State<GroupScreen> {
  /// Remembered people by id (UPI ids for Pay, phones for Remind).
  var _people = const <int, KnownPerson>{};
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _loadPeople();
  }

  @override
  void didUpdateWidget(GroupScreen old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _loadPeople();
  }

  Future<void> _loadPeople() async {
    final people = widget.groups.people;
    if (people == null) return;
    try {
      final all = await people.actions.allPeople();
      if (mounted) setState(() => _people = {for (final p in all) p.id: p});
    } on Object catch (e) {
      debugPrint('People not read: ${e.runtimeType}');
    }
  }

  GroupView get _g => widget.group;

  void _say(String text, {SnackBarAction? action}) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), action: action));

  /// Runs one write; a refusal says why, anything else asks to try again.
  Future<T?> _write<T>(Future<T> Function() write) async {
    setState(() => _busy = true);
    try {
      return await write();
    } on GroupProblem catch (e) {
      _say(e.message);
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Group write failed: ${e.runtimeType}');
      _say("Couldn't save that. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return null;
  }

  Future<void> _share() async {
    final sharer = widget.groups.sharer;
    if (sharer == null) return;
    String? you;
    try {
      you = (await widget.groups.reminders?.payTo())?.name;
    } on Object catch (e) {
      debugPrint('Owner name not read: ${e.runtimeType}');
    }
    try {
      await sharer.share(groupShareText(_g, you: you, now: widget.data.asOf));
    } on ShareUnavailable {
      _say("Couldn't open an app to share with.");
    }
  }

  Future<void> _settle(SettleLine line) async {
    final done = await _write(() => widget.groups.settle(_g, line));
    if (done == null || !mounted) return;
    final who = line.youGet
        ? 'Got ${SplitReminder.rupees(line.amountMinor)} from ${line.from!.name}.'
        : line.youPay
        ? 'Paid ${line.to!.name} ${SplitReminder.rupees(line.amountMinor)}.'
        : '${line.from!.name} paid ${line.to!.name} ${SplitReminder.rupees(line.amountMinor)}.';
    _say(
      who,
      action: SnackBarAction(label: 'Undo', onPressed: () => _undo(done)),
    );
  }

  /// Undo of a settle: says what it really took back (never a success it
  /// did not do: a part paid again meanwhile stays).
  Future<void> _undo(SettledLine done) async {
    final reverted = await _write(() => widget.groups.undo(done));
    if (reverted == null || !mounted) return;
    _say(
      reverted == done.amountMinor
          ? 'Undone.'
          : reverted == 0
          ? 'Nothing to undo: it changed since.'
          : 'Took back ${SplitReminder.rupees(reverted)} of ${SplitReminder.rupees(done.amountMinor)}; '
                'the rest changed since.',
    );
  }

  Future<void> _pay(SettleLine line) async {
    final opener = widget.groups.payLinks;
    final to = _people[line.to?.personId];
    final link = to == null ? null : Groups.payLink(_g, line, to);
    if (opener == null || link == null) return;
    try {
      await opener.openPayLink(link.toString());
    } on ShareUnavailable {
      _say('No UPI app to pay with.');
    }
  }

  Future<void> _remind(SettleLine line) async {
    final reminders = widget.groups.reminders;
    final from = line.from;
    final person = from == null ? null : _people[from.personId];
    if (reminders == null || person == null) return;
    final overall = widget.data.people.where((b) => b.personId == person.id).firstOrNull?.amountMinor;
    final what = Groups.reminderFor(_g, line, overallMinor: overall ?? line.amountMinor);
    if (what == null) {
      _say("${person.name} owes you nothing overall: you owe them elsewhere.");
      return;
    }
    await showRemindSheet(
      context,
      reminders: reminders,
      balance: PersonBalance(person.name, what.amountMinor, personId: person.id),
      person: person,
      choices: [what],
    );
  }

  /// Everyone who owes the owner, in one message (F6).
  Future<void> _remindGroup(List<GroupAsk> asks) async {
    final reminders = widget.groups.reminders;
    if (reminders == null || asks.isEmpty) return;
    await showGroupRemindSheet(
      context,
      reminders: reminders,
      group: _g.name,
      asks: asks,
      // A member netted against other dealings: their own Remind (I4).
      remindOne: (a) async {
        final line = _g.figures.lines.where((l) => l.youGet && l.from?.personId == a.personId).firstOrNull;
        if (line != null) await _remind(line);
      },
    );
  }

  Future<void> _menu(String what) async {
    switch (what) {
      case 'edit':
        await showGroupEditor(context, groups: widget.groups, group: _g, knownPeople: widget.data.knownPeople);
      case 'archive':
        await _write(() => widget.groups.actions.setArchived(_g.id, archived: !_g.archived));
      case 'delete':
        final sure = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete ${_g.name}?'),
            content: const Text('It has no payments, so nothing else changes.'),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
            ],
          ),
        );
        if (sure != true || !mounted) return;
        final navigator = Navigator.of(context);
        final done = await _write(() async {
          await widget.groups.actions.deleteGroup(_g.id);
          return true;
        });
        if (done == true) navigator.maybePop();
    }
  }

  Future<void> _openEntry(GroupEntry e) async {
    switch (e.kind) {
      case GroupEntryKind.payment:
        final txn = widget.data.txns.where((t) => t.id == e.id).firstOrNull;
        if (txn != null) await widget.openPayment?.call(context, txn);
      case GroupEntryKind.expense:
        if (_g.archived) return;
        await showExpenseSheet(context, groups: widget.groups, group: _g, entry: e, now: widget.data.asOf);
      case GroupEntryKind.settlement:
        await _entryMenu(e);
    }
  }

  Future<void> _entryMenu(GroupEntry e) async {
    if (_g.archived) return;
    final payment = e.kind == GroupEntryKind.payment;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(payment ? 'Take ${e.title} out of ${_g.name}?' : 'Delete this?'),
        content: Text(
          payment
              ? 'It stays split with the same people, just not in this group.'
              : e.kind == GroupEntryKind.settlement
              ? 'The group counts it as not paid back.'
              : 'Nobody owes anything for it any more.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(payment ? 'Take out' : 'Delete')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _write(() => payment ? widget.groups.actions.moveSplit(e.id, null) : widget.groups.deleteEntry(e.id));
  }

  @override
  Widget build(BuildContext context) {
    final g = _g;
    final f = g.figures;
    final open = !g.archived;
    final asks = widget.groups.reminders == null ? const <GroupAsk>[] : Groups.asks(g, widget.data.people);
    return SettingsFrame(
      title: g.name,
      header: _Header(group: g, figures: f, now: widget.data.asOf),
      actions: [
        if (widget.groups.sharer != null)
          IconButton(
            key: const ValueKey('group-share'),
            tooltip: 'Share summary',
            icon: const Icon(Icons.ios_share),
            onPressed: _share,
          ),
        PopupMenuButton<String>(
          key: const ValueKey('group-menu'),
          tooltip: 'More',
          onSelected: _menu,
          itemBuilder: (_) => [
            if (open) const PopupMenuItem(value: 'edit', child: Text('Rename or change dates')),
            PopupMenuItem(value: 'archive', child: Text(g.archived ? 'Bring back' : 'Archive')),
            if (g.entries.isEmpty) const PopupMenuItem(value: 'delete', child: Text('Delete group')),
          ],
        ),
      ],
      children: [
        const SizedBox(height: Space.lg),
        _Members(
          group: g,
          busy: _busy,
          onAdd: open
              ? () => showAddMember(context, groups: widget.groups, group: g, knownPeople: widget.data.knownPeople)
              : null,
          onRemove: open ? (m) => _write(() => widget.groups.actions.removeMember(g.id, m.personId)) : null,
        ),
        SectionHeading(f.settled ? 'Settled' : 'Settle up', key: const ValueKey('group-settle-title')),
        _SettleCard(
          group: g,
          busy: _busy,
          people: _people,
          canPay: widget.groups.payLinks != null,
          canRemind: widget.groups.reminders != null,
          onSettle: open ? _settle : null,
          onPay: _pay,
          onRemind: _remind,
          onArchive: open && f.settled && g.entries.isNotEmpty
              ? () => _write(() => widget.groups.actions.setArchived(g.id, archived: true))
              : null,
        ),
        if (asks.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          TonalButton(
            key: const ValueKey('group-remind-all'),
            expand: true,
            onPressed: _busy ? null : () => _remindGroup(asks),
            icon: Icons.notifications_active_outlined,
            label: asks.length == 1 ? 'Remind in the group chat' : 'Remind the group',
          ),
        ],
        if (f.people.any((p) => p.paidMinor != 0 || p.shareMinor != 0)) ...[
          const SectionHeading('Who paid what'),
          _Balances(figures: f),
        ],
        SectionHeading('Payments', action: Text('${g.entries.length}', style: labelStyle(context))),
        if (open) ...[
          Row(
            children: [
              Expanded(
                child: TonalButton(
                  key: const ValueKey('group-add-payments'),
                  expand: true,
                  onPressed: _busy
                      ? null
                      : () => showAddPayments(
                          context,
                          groups: widget.groups,
                          group: g,
                          txns: widget.data.txns,
                          now: widget.data.asOf,
                        ),
                  icon: Icons.playlist_add,
                  label: 'Your payments',
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: TonalButton(
                  key: const ValueKey('group-add-expense'),
                  expand: true,
                  onPressed: _busy || g.members.isEmpty
                      ? null
                      : () => showExpenseSheet(context, groups: widget.groups, group: g, now: widget.data.asOf),
                  icon: Icons.person_add_alt,
                  label: 'Someone paid',
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
        ],
        _Entries(group: g, onOpen: _openEntry, onMore: open ? _entryMenu : null),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, 0),
          child: Text(
            'What others paid is never counted as your spending. Pay and Remind open another app; '
            'nothing is paid or sent from here.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.of(context).muted),
          ),
        ),
      ],
    );
  }
}

/// The group's cover: a light wash of its own hue (stable per id, the same
/// as its card's badge) with its name, dates and people, what was spent
/// together, and where the owner stands. Owing is said plainly, not in red.
class _Header extends StatelessWidget {
  const _Header({required this.group, required this.figures, required this.now});
  final GroupView group;
  final GroupFigures figures;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final net = figures.yourNetMinor;
    final dates = groupDates(group, now: now);
    final people = 1 + group.members.length;
    final hue = CategoryColors.cover(group.id, c.brightness);
    return Material(
      key: const ValueKey('group-header'),
      color: c.coverFill(hue),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card)),
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.groups_2_outlined, size: Sizes.icon, color: hue),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    [if (dates.isNotEmpty) dates, '$people people', if (group.archived) 'Archived'].join(' · '),
                    style: labelStyle(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(group.name, style: PageHeader.style(context)),
            const SizedBox(height: Space.md),
            // The total keeps its size; "spent together" wraps under it at
            // large text instead of shrinking it.
            Wrap(
              spacing: Space.xs,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Amount(
                  figures.totalMinor,
                  paiseIfAny: true,
                  style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.xxs),
                  child: Text('spent together', style: t.titleSmall?.copyWith(color: c.muted)),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Align(
              alignment: Alignment.centerLeft,
              child: _Pill(
                icon: net > 0
                    ? Icons.south_west
                    : net < 0
                    ? Icons.north_east
                    : Icons.check,
                color: net > 0 ? c.positive : c.muted,
                child: net == 0
                    ? Text('You are settled up', style: t.labelLarge)
                    // One paragraph, so it wraps at large text; the amount
                    // is an Amount (privacy mode blurs it), scaled once.
                    : Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: net > 0 ? "You're owed " : 'You owe '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: MediaQuery.withNoTextScaling(
                                child: Amount(net.abs(), paiseIfAny: true, style: t.labelLarge),
                              ),
                            ),
                          ],
                        ),
                        style: t.labelLarge,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A rounded tint with an icon: where the owner stands.
class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.color, required this.child});
  final IconData icon;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.tight),
    decoration: BoxDecoration(
      color: AppColors.of(context).tint(color),
      borderRadius: BorderRadius.circular(Radii.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: Space.tight),
        Flexible(child: child),
      ],
    ),
  );
}

/// The members as chips, and Add.
class _Members extends StatelessWidget {
  const _Members({required this.group, required this.busy, this.onAdd, this.onRemove});
  final GroupView group;
  final bool busy;
  final VoidCallback? onAdd;
  final Future<void> Function(GroupMember member)? onRemove;

  bool _inEntries(GroupMember m) =>
      group.entries.any((e) => e.paidBy?.personId == m.personId || e.split.shares.any((x) => x.personId == m.personId));

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Wrap(
      key: const ValueKey('group-members'),
      spacing: Space.sm,
      runSpacing: Space.sm,
      children: [
        Chip(
          avatar: PersonAvatar('You', color: c.accent, size: Sizes.avatarTiny),
          label: const Text('You'),
        ),
        for (final m in group.members)
          Chip(
            key: ValueKey('group-member-${m.personId}'),
            avatar: PersonAvatar(m.name, size: Sizes.avatarTiny),
            label: Text(m.name),
            // Only someone with nothing in the group can go.
            onDeleted: onRemove == null || busy || _inEntries(m) ? null : () => onRemove!(m),
            deleteButtonTooltipMessage: 'Remove ${m.name}',
          ),
        if (onAdd != null)
          ActionChip(
            key: const ValueKey('group-add-member'),
            avatar: Icon(Icons.add, size: 18, color: c.accent),
            label: const Text('Add'),
            onPressed: busy ? null : onAdd,
          ),
      ],
    );
  }
}

/// The settle-up plan: each transfer with what can be done about it.
class _SettleCard extends StatelessWidget {
  const _SettleCard({
    required this.group,
    required this.busy,
    required this.people,
    required this.canPay,
    required this.canRemind,
    required this.onSettle,
    required this.onPay,
    required this.onRemind,
    this.onArchive,
  });
  final GroupView group;
  final bool busy;
  final Map<int, KnownPerson> people;
  final bool canPay;
  final bool canRemind;
  final Future<void> Function(SettleLine line)? onSettle;
  final Future<void> Function(SettleLine line) onPay;
  final Future<void> Function(SettleLine line) onRemind;
  final VoidCallback? onArchive;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final f = group.figures;
    if (f.settled) {
      return Surface(
        key: const ValueKey('group-settled'),
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.md, Space.md),
        child: Row(
          children: [
            IconDisc(Icons.check, color: c.positive, size: 36),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                group.entries.isEmpty ? 'Nothing to settle yet' : 'Everyone is settled up',
                style: t.bodyMedium,
              ),
            ),
            if (onArchive != null) TonalButton(label: 'Archive', onPressed: busy ? null : onArchive),
          ],
        ),
      );
    }
    return Surface(
      key: const ValueKey('group-settle'),
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
      child: RowGroup(
        children: [
          for (final (i, l) in f.lines.indexed)
            _LineRow(
              key: ValueKey('group-line-$i'),
              line: l,
              busy: busy,
              canPay: canPay && l.youPay && (people[l.to?.personId]?.vpas.isNotEmpty ?? false),
              // Shown and copyable: some UPI apps refuse a payment a link
              // starts; the UPI ID typed in pays the same.
              vpa: l.youPay ? ([...?people[l.to?.personId]?.vpas]..sort()).firstOrNull : null,
              canRemind: canRemind && l.youGet && people[l.from?.personId] != null,
              onSettle: onSettle,
              onPay: onPay,
              onRemind: onRemind,
            ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    super.key,
    required this.line,
    required this.busy,
    required this.canPay,
    required this.canRemind,
    required this.onSettle,
    required this.onPay,
    required this.onRemind,
    this.vpa,
  });
  final SettleLine line;
  final bool busy;
  final bool canPay;

  /// The UPI ID the owner pays them at, when remembered.
  final String? vpa;
  final bool canRemind;
  final Future<void> Function(SettleLine line)? onSettle;
  final Future<void> Function(SettleLine line) onPay;
  final Future<void> Function(SettleLine line) onRemind;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final l = line;
    final (text, color, settleLabel) = l.youPay
        ? ('You pay ${l.to!.name}', c.text, 'Mark paid')
        : l.youGet
        ? ('${l.from!.name} pays you', c.positive, 'Mark received')
        : ('${l.from!.name} pays ${l.to!.name}', c.muted, 'Mark settled');
    final mine = l.youPay || l.youGet;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                l.youPay
                    ? Icons.north_east
                    : l.youGet
                    ? Icons.south_west
                    : Icons.swap_horiz,
                size: 18,
                color: color,
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  text,
                  style: t.bodyMedium?.copyWith(fontWeight: mine ? FontWeight.w600 : null),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Amount(l.amountMinor, paiseIfAny: true, credit: l.youGet, style: rowAmountStyle(context)),
            ],
          ),
          if (vpa case final id?)
            Padding(
              padding: const EdgeInsets.only(left: Space.xl + Space.xxs),
              child: Row(
                children: [
                  Flexible(
                    child: SelectableText(
                      'UPI: $id',
                      key: const ValueKey('group-vpa'),
                      style: t.bodySmall?.copyWith(color: c.muted),
                      maxLines: 1,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy UPI ID',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.copy, size: 16, color: c.muted),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.maybeOf(context);
                      await Clipboard.setData(ClipboardData(text: id));
                      messenger?.showSnackBar(const SnackBar(content: Text('UPI ID copied.')));
                    },
                  ),
                ],
              ),
            ),
          if (onSettle != null) ...[
            const SizedBox(height: Space.xs),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (canPay)
                  TonalButton(
                    key: const ValueKey('group-pay'),
                    onPressed: busy ? null : () => onPay(l),
                    icon: Icons.open_in_new,
                    label: 'Pay',
                  ),
                if (canRemind)
                  TonalButton(
                    key: const ValueKey('group-remind'),
                    onPressed: busy ? null : () => onRemind(l),
                    icon: Icons.notifications_none,
                    label: 'Remind',
                  ),
                TonalButton(label: settleLabel, onPressed: busy ? null : () => onSettle!(l)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Everyone's paid, share and net.
class _Balances extends StatelessWidget {
  const _Balances({required this.figures});
  final GroupFigures figures;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      key: const ValueKey('group-balances'),
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
      child: RowGroup(
        indent: 40,
        children: [
          for (final p in figures.people)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Row(
                children: [
                  PersonAvatar(
                    p.member?.name ?? 'You',
                    color: p.member == null ? c.accent : c.muted,
                    size: Sizes.avatarMedium,
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.member?.name ?? 'You', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                        Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: 'Paid '),
                              WidgetSpan(
                                alignment: PlaceholderAlignment.baseline,
                                baseline: TextBaseline.alphabetic,
                                child: MediaQuery.withNoTextScaling(
                                  child: Amount(
                                    p.paidMinor,
                                    paiseIfAny: true,
                                    style: t.bodySmall?.copyWith(color: c.muted),
                                  ),
                                ),
                              ),
                              const TextSpan(text: ' · share '),
                              WidgetSpan(
                                alignment: PlaceholderAlignment.baseline,
                                baseline: TextBaseline.alphabetic,
                                child: MediaQuery.withNoTextScaling(
                                  child: Amount(
                                    p.shareMinor,
                                    paiseIfAny: true,
                                    style: t.bodySmall?.copyWith(color: c.muted),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          style: t.bodySmall?.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  if (p.netMinor == 0)
                    Text('Settled', style: t.bodySmall?.copyWith(color: c.muted))
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Amount(p.netMinor.abs(), paiseIfAny: true, credit: p.netMinor > 0, style: t.bodyMedium),
                        Text(p.netMinor > 0 ? 'is owed' : 'owes', style: t.bodySmall?.copyWith(color: c.muted)),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The group's payments and entries, newest first.
class _Entries extends StatelessWidget {
  const _Entries({required this.group, required this.onOpen, this.onMore});
  final GroupView group;
  final Future<void> Function(GroupEntry e) onOpen;
  final Future<void> Function(GroupEntry e)? onMore;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    if (group.entries.isEmpty) {
      return Surface(
        padding: const EdgeInsets.all(Space.xl),
        child: Text(
          group.members.isEmpty
              ? 'Add people, then the payments you made for the group, or what someone else paid.'
              : 'Add the payments you made for the group, or what someone else paid. They are split equally; '
                    'change any split from its payment.',
          style: t.bodyMedium?.copyWith(color: c.muted, height: 1.4),
        ),
      );
    }
    // A compact timeline: the days, newest first, each with its entries.
    final days = <DateTime, List<GroupEntry>>{};
    for (final e in group.entries) {
      days.putIfAbsent(DateTime(e.at.year, e.at.month, e.at.day), () => []).add(e);
    }
    Widget row(GroupEntry e) => InkWell(
      key: ValueKey('group-entry-${e.id}'),
      onTap: () => onOpen(e),
      onLongPress: onMore == null ? null : () => onMore!(e),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            IconDisc(
              switch (e.kind) {
                GroupEntryKind.payment => Icons.receipt_long_outlined,
                GroupEntryKind.expense => Icons.person_outline,
                GroupEntryKind.settlement => Icons.swap_horiz,
              },
              color: e.kind == GroupEntryKind.payment ? c.accent : c.muted,
              size: 36,
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.kind == GroupEntryKind.settlement
                        ? '${e.paidBy?.name ?? 'You'} paid ${e.paidTo?.name ?? 'you'}'
                        : e.title,
                    style: t.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: e.orphaned || e.kind == GroupEntryKind.settlement ? c.muted : null,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [
                      if (e.orphaned) 'No longer recorded, not counted',
                      switch (e.kind) {
                        GroupEntryKind.payment => e.credit ? 'You received' : 'You paid',
                        GroupEntryKind.expense => '${e.paidBy?.name ?? 'Someone'} paid',
                        GroupEntryKind.settlement => 'Settled up',
                      },
                    ].join(' · '),
                    style: t.bodySmall?.copyWith(color: e.orphaned ? c.attention : c.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            Amount(
              e.totalMinor,
              paiseIfAny: true,
              style: rowAmountStyle(context)
                  .copyWith(color: e.orphaned || e.kind == GroupEntryKind.settlement ? c.muted : null),
            ),
            if (onMore != null)
              IconButton(
                tooltip: e.kind == GroupEntryKind.payment ? 'Take out of the group' : 'Delete',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.more_vert, size: 18, color: c.muted),
                onPressed: () => onMore!(e),
              ),
          ],
        ),
      ),
    );
    return Surface(
      key: const ValueKey('group-entries'),
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.lg, Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, MapEntry(key: day, value: entries)) in days.entries.indexed) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.only(top: Space.md, bottom: Space.xxs),
              child: Text(shortDate(day), style: t.labelMedium?.copyWith(color: c.muted)),
            ),
            RowGroup(indent: 52, children: [for (final e in entries) row(e)]),
          ],
        ],
      ),
    );
  }
}
