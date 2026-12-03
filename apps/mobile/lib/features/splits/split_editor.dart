import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:money_domain/money_domain.dart'
    show AmountOutOfRange, InvalidSplit, Money, formatInr, splitByAmounts, splitByShares, splitEqually;

import '../../app/amount.dart';
import '../../app/groups.dart' show GroupMember, GroupProblem, GroupView;
import '../../app/people.dart' show ContactPick, KnownPerson;
import '../../app/person_sheet.dart' show PersonChange, showPersonSheet;
import '../../app/person_chooser.dart';
import '../../app/snapshot.dart';
import '../../app/split_actions.dart';
import '../../app/shell.dart' show keepOnLink;
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// What the split editor did.
enum SplitEdit { saved, deleted }

/// Opens the split editor for [txn] (its current split, if any, to edit).
/// [knownPeople] are offered as suggestions; people come from contacts too
/// when [actions] has the people foundation (`SplitActions.people`).
/// Completes with what was saved, or null when the editor was closed
/// without a change.
Future<SplitEdit?> showSplitEditor(
  BuildContext context,
  Txn txn, {
  required SplitActions actions,
  List<String> knownPeople = const [],
  ContactPick? contactQuestion,
}) {
  final privacy = PrivacyMode.of(context);
  return showModalBottomSheet<SplitEdit>(
    context: context,
    // A link (notification tap) does not throw away what is typed.
    routeSettings: keepOnLink,
    isScrollControlled: true,
    useSafeArea: true,
    elevation: 0,
    builder: (_) {
      final sheet = SplitEditor(txn: txn, actions: actions, knownPeople: knownPeople, contactQuestion: contactQuestion);
      return privacy == null ? sheet : PrivacyMode(notifier: privacy, child: sheet);
    },
  );
}

/// One other person in the editor.
class _Entry {
  _Entry(this.name, {int amountMinor = 0, this.weight = 1, this.personId})
    : amount = TextEditingController(text: amountMinor == 0 ? '' : _rupees(amountMinor));

  /// As shown; follows a rename or merge from a person sheet.
  String name;

  /// The remembered person (null: someone new, remembered on save). Saved
  /// by it, so a person renamed while the editor is open stays them.
  int? personId;
  final TextEditingController amount;
  int weight;

  /// The user typed in this person's amount field.
  var touched = false;
}

String _rupees(int minor) => formatInr(minor, symbol: false).replaceAll(',', '').replaceFirst(RegExp(r'\.00$'), '');

/// Split a payment between you and people: pick people (add by name or from
/// contacts, [PersonChooser]; remembered), equal by default, or by amounts or shares. The parts always
/// add up to the payment exactly (the remainder paise are yours); Save is
/// off until they do. Edit and delete an existing split.
class SplitEditor extends StatefulWidget {
  const SplitEditor({
    super.key,
    required this.txn,
    required this.actions,
    this.knownPeople = const [],
    this.contactQuestion,
  });
  final Txn txn;
  final SplitActions actions;
  final List<String> knownPeople;

  /// A picked contact the chooser asks about at once (preview screenshots).
  final ContactPick? contactQuestion;

  @override
  State<SplitEditor> createState() => _SplitEditorState();
}

class _SplitEditorState extends State<SplitEditor> {
  late SplitMethod _method = widget.txn.split?.method ?? SplitMethod.equal;
  late int _yourWeight = widget.txn.split?.yourWeight ?? 1;
  late final List<_Entry> _people = [
    for (final x in widget.txn.split?.shares ?? const <SplitShare>[])
      _Entry(x.name, amountMinor: x.amountMinor, weight: x.weight ?? 1, personId: x.personId),
  ];
  var _busy = false;
  String? _error;

  /// The user typed an amount: switching back to Amounts keeps what they
  /// typed instead of prefilling it again.
  var _typed = false;

  int get _total => widget.txn.amountMinor;

  /// The group the payment is in (T14): its settle-up counts it. Choosing
  /// one adds its members to the split.
  late int? _groupId = widget.txn.split?.groupId;
  var _groups = const <GroupView>[];

  @override
  void initState() {
    super.initState();
    _loadGroups();
  }

  Future<void> _loadGroups() async {
    final groups = widget.actions.groups;
    if (groups == null) return;
    try {
      final open = await groups.actions.openGroups();
      if (mounted) setState(() => _groups = open);
    } on Object catch (e) {
      debugPrint('Groups not read: ${e.runtimeType}');
    }
  }

  void _chooseGroup(GroupView? g) => setState(() {
    _groupId = g?.id;
    for (final m in g?.members ?? const <GroupMember>[]) {
      if (_people.any((p) => p.personId == m.personId || p.name.toLowerCase() == m.name.toLowerCase())) continue;
      _people.add(_Entry(m.name, personId: m.personId));
    }
  });

  @override
  void dispose() {
    for (final p in _people) {
      p.amount.dispose();
    }
    super.dispose();
  }

  void _add(String name, KnownPerson? person) {
    setState(() {
      if (_people.any(
        (p) => p.name.toLowerCase() == name.toLowerCase() || (person != null && p.personId == person.id),
      )) {
        return;
      }
      // In amounts mode a newcomer starts at 0: yours absorbs it.
      _people.add(_Entry(name, personId: person?.id));
    });
  }

  /// A person sheet renamed or merged [c]: their row follows (by id, else by
  /// the name it had). Merged into someone already in the split: one row
  /// for them stays (the survivor's), the other goes.
  void _changed(PersonChange c) => setState(() {
    final key = c.name.toLowerCase();
    for (final e in _people.toList()) {
      if (!(e.personId == c.id || (e.personId == null && e.name.toLowerCase() == key))) continue;
      if (_people.any((o) => o != e && o.personId == c.now.id)) {
        _people.remove(e);
        e.amount.dispose();
        continue;
      }
      e
        ..personId = c.now.id
        ..name = c.now.name;
    }
  });

  /// The person's sheet from their row: rename, phone, merge; the row
  /// follows what changed.
  Future<void> _openSheet(_Entry e) async {
    final people = widget.actions.people;
    if (people == null) return;
    final change = await showPersonSheet(context, people: people, name: e.name);
    if (change != null && mounted) _changed(change);
  }

  void _remove(_Entry e) => setState(() {
    _people.remove(e);
    e.amount.dispose();
  });

  void _setMethod(SplitMethod m) => setState(() {
    // Amounts start from what the split was showing, unless the user typed
    // some already.
    if (m == SplitMethod.amounts && _method != SplitMethod.amounts && !_typed) {
      final (parts, _) = _compute();
      if (parts != null) {
        for (final (i, p) in _people.indexed) {
          p.amount.text = _rupees(parts.othersMinor[i]);
        }
      }
    }
    _method = m;
  });

  /// The parts as entered, or why they cannot be saved (null, null: nobody
  /// added yet).
  (SplitParts?, String?) _compute() {
    if (_people.isEmpty) return (null, null);
    try {
      final (parts, problem) = switch (_method) {
        SplitMethod.equal => (splitEqually(_total, _people.length), null),
        SplitMethod.shares => (
          splitByShares(_total, you: _yourWeight, others: [for (final p in _people) p.weight]),
          null,
        ),
        SplitMethod.amounts => _amounts(),
      };
      // A person with nothing to pay is not part of the split. In amounts
      // mode someone just added starts at ₹0: said only once their amount
      // was typed (until then Save is simply off).
      if (parts != null && parts.othersMinor.any((a) => a == 0)) {
        final untyped = [
          for (final (i, p) in _people.indexed)
            if (parts.othersMinor[i] == 0 && _method == SplitMethod.amounts && !p.touched) p,
        ];
        final zeros = parts.othersMinor.where((a) => a == 0).length;
        if (untyped.length == zeros) return (null, null);
        return (null, 'Everyone needs a part above ₹0; remove them instead.');
      }
      return (parts, problem);
    } on InvalidSplit {
      return (null, 'Give at least one share.');
    }
  }

  (SplitParts?, String?) _amounts() {
    final amounts = <int>[];
    for (final p in _people) {
      final text = p.amount.text.trim().replaceAll(',', '');
      if (text.isEmpty) {
        amounts.add(0);
        continue;
      }
      try {
        final m = Money.parse(text, 'INR').minor;
        if (m < 0) return (null, 'Amounts cannot be negative.');
        amounts.add(m);
      } on FormatException {
        return (null, 'Enter amounts like 250 or 250.50.');
      } on AmountOutOfRange {
        return (null, 'That amount is too large.');
      }
    }
    final theirs = amounts.fold(0, (a, b) => a + b);
    if (theirs > _total) return (null, '${formatInr(theirs - _total)} more than the payment.');
    return (splitByAmounts(_total, amounts), null);
  }

  Future<void> _save(SplitParts parts) async {
    final id = widget.txn.id;
    if (id == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.actions.saveSplit(
        id,
        TxnSplit(
          totalMinor: _total,
          method: _method,
          yourMinor: parts.yourMinor,
          yourWeight: _method == SplitMethod.shares ? _yourWeight : null,
          shares: [
            for (final (i, p) in _people.indexed)
              SplitShare(
                p.name,
                parts.othersMinor[i],
                weight: _method == SplitMethod.shares ? p.weight : null,
                personId: p.personId,
              ),
          ],
          groupId: _groupId,
        ),
      );
      if (mounted) Navigator.of(context).pop(SplitEdit.saved);
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Split save failed: ${e.runtimeType}');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is GroupProblem ? e.message : "Couldn't save the split. Try again.";
        });
      }
    }
  }

  Future<void> _delete() async {
    final id = widget.txn.id;
    if (id == null) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this split?'),
        content: const Text('The payment stays. Who owes what for it, and what was settled, goes.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.actions.deleteSplit(id);
      if (mounted) Navigator.of(context).pop(SplitEdit.deleted);
    } on Object catch (e) {
      debugPrint('Split delete failed: ${e.runtimeType}');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't delete the split. Try again.";
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final txn = widget.txn;
    final (parts, problem) = _compute();
    final theirs = parts == null ? 0 : parts.totalMinor - parts.yourMinor;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scroll) => SheetFrame(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
                  children: [
                    const SheetHandle(),
                    Text(txn.split == null ? 'Split payment' : 'Edit split', style: t.titleLarge),
                    const SizedBox(height: Space.xs),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${txn.title} · ',
                            style: t.bodyMedium?.copyWith(color: c.muted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Amount(_total, style: t.bodyMedium?.copyWith(color: c.muted)),
                      ],
                    ),
                    if (txn.split case final old? when old.totalMinor != _total) ...[
                      const SizedBox(height: Space.sm),
                      Text(
                        'The payment changed since it was split; the parts below are worked out again.',
                        style: t.bodySmall?.copyWith(color: c.attention),
                      ),
                    ],
                    const SectionTitle('With'),
                    PersonChooser(
                      known: widget.knownPeople,
                      chosen: [for (final p in _people) p.name],
                      people: widget.actions.people,
                      question: widget.contactQuestion,
                      onChosen: _add,
                      onChanged: _changed,
                    ),
                    if (_groups.isNotEmpty || _groupId != null) ...[
                      const SectionTitle('Group'),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          ChoiceChip(
                            key: const ValueKey('split-group-none'),
                            label: const Text('None'),
                            selected: _groupId == null,
                            onSelected: _busy ? null : (_) => _chooseGroup(null),
                          ),
                          for (final g in _groups)
                            ChoiceChip(
                              key: ValueKey('split-group-${g.id}'),
                              label: Text(g.name),
                              selected: _groupId == g.id,
                              onSelected: _busy ? null : (_) => _chooseGroup(g),
                            ),
                          if (_groupId != null && !_groups.any((g) => g.id == _groupId))
                            const ChoiceChip(label: Text('An archived group'), selected: true),
                        ],
                      ),
                    ],
                    const SectionTitle('How'),
                    SegmentedButton<SplitMethod>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: SplitMethod.equal, label: Text('Equally')),
                        ButtonSegment(value: SplitMethod.amounts, label: Text('Amounts')),
                        ButtonSegment(value: SplitMethod.shares, label: Text('Shares')),
                      ],
                      selected: {_method},
                      onSelectionChanged: (s) => _setMethod(s.single),
                    ),
                    const SizedBox(height: Space.md),
                    Surface(
                      level: SurfaceLevel.raised,
                      radius: Radii.tile + 4,
                      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
                      child: RowGroup(
                        children: [
                          _PartRow(
                            name: 'You',
                            minor: parts?.yourMinor,
                            trailing: _method == SplitMethod.shares
                                ? _Stepper(
                                    value: _yourWeight,
                                    min: 0,
                                    label: 'your shares',
                                    onChanged: (v) => setState(() => _yourWeight = v),
                                  )
                                : null,
                          ),
                          for (final (i, p) in _people.indexed)
                            _PartRow(
                              name: p.name,
                              // In amounts mode the field shows it.
                              minor: _method == SplitMethod.amounts ? null : parts?.othersMinor[i],
                              onRemove: () => _remove(p),
                              onOpen: widget.actions.people == null ? null : () => _openSheet(p),
                              trailing: switch (_method) {
                                SplitMethod.amounts => SizedBox(
                                  width: 112,
                                  child: TextField(
                                    key: ValueKey('amount-${p.name}'),
                                    controller: p.amount,
                                    onChanged: (_) => setState(() {
                                      _typed = true;
                                      p.touched = true;
                                    }),
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                                      LengthLimitingTextInputFormatter(16),
                                    ],
                                    textAlign: TextAlign.end,
                                    decoration: const InputDecoration(prefixText: '₹ ', hintText: '0', isDense: true),
                                  ),
                                ),
                                SplitMethod.shares => _Stepper(
                                  value: p.weight,
                                  min: 0,
                                  label: "${p.name}'s shares",
                                  onChanged: (v) => setState(() => p.weight = v),
                                ),
                                SplitMethod.equal => null,
                              },
                            ),
                        ],
                      ),
                    ),
                    if (_people.isEmpty) ...[
                      const SizedBox(height: Space.sm),
                      Text('Add someone to split with.', style: t.bodySmall?.copyWith(color: c.muted)),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if ((_error ?? problem) case final message?)
                      Text(message, style: t.bodySmall?.copyWith(color: c.negative))
                    else if (parts != null)
                      Row(
                        children: [
                          Text(
                            txn.credit ? 'You owe them ' : 'They owe you ',
                            style: t.bodySmall?.copyWith(color: c.muted),
                          ),
                          Amount(theirs, style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Text(
                              'Adds up to the payment',
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodySmall?.copyWith(color: c.muted),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: Space.sm),
                    Row(
                      children: [
                        if (txn.split != null) ...[
                          TextButton(onPressed: _busy ? null : _delete, child: const Text('Delete split')),
                          const SizedBox(width: Space.sm),
                        ],
                        Expanded(
                          child: FilledButton(
                            onPressed: _busy || parts == null ? null : () => _save(parts),
                            child: const Text('Save split'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A person's part: name, the part, and how it is set ([trailing]).
class _PartRow extends StatelessWidget {
  const _PartRow({required this.name, required this.minor, this.trailing, this.onRemove, this.onOpen});
  final String name;
  final int? minor;
  final Widget? trailing;
  final VoidCallback? onRemove;

  /// Opens the person's sheet (tap on the name).
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final part = minor;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpen,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                  if (part != null) Amount(part, style: t.bodySmall?.copyWith(color: c.muted)),
                ],
              ),
            ),
          ),
          ?trailing,
          if (onRemove != null)
            IconButton(
              tooltip: 'Remove $name',
              icon: Icon(Icons.close, size: 18, color: c.muted),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

/// − n + for a number of shares.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged, required this.label, this.min = 0});
  final int value;
  final int min;
  final String label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Fewer $label',
          icon: const Icon(Icons.remove),
          onPressed: value > min ? () => onChanged(value - 1) : null,
        ),
        SizedBox(
          width: 24,
          child: Text('$value', textAlign: TextAlign.center, style: t.titleSmall),
        ),
        IconButton(
          tooltip: 'More $label',
          icon: const Icon(Icons.add),
          onPressed: value < 99 ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }
}
