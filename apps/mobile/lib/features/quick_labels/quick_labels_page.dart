import 'package:material_ui/material_ui.dart';

import '../../app/prefs.dart';
import '../../app/settings_frame.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../activity/txn_row.dart' show CategoryBadge;

/// Opens Settings → Notifications → Quick labels (T20) over [context].
Future<void> showQuickLabels(BuildContext context, {required Prefs prefs}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QuickLabelsPage(prefs: prefs)));

/// The quick labels (T20): the owner's list, in their order (drag to
/// reorder), each editable (name, category, "Remember this UPI ID") and
/// deletable; "Add a label" up to [QuickLabel.max]. Reads and writes only
/// through [Prefs] (`Prefs.quickLabels`), and follows it.
class QuickLabelsPage extends StatefulWidget {
  const QuickLabelsPage({super.key, required this.prefs});
  final Prefs prefs;

  @override
  State<QuickLabelsPage> createState() => _QuickLabelsPageState();
}

class _QuickLabelsPageState extends State<QuickLabelsPage> {
  List<QuickLabel>? _labels;

  @override
  void initState() {
    super.initState();
    widget.prefs.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.prefs.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final labels = await widget.prefs.read(Prefs.quickLabels);
      if (mounted) setState(() => _labels = labels);
    } on Object catch (e) {
      debugPrint('Quick labels unreadable: ${e.runtimeType}');
      if (mounted) setState(() => _labels = const []);
    }
  }

  Future<void> _save(List<QuickLabel> labels) async {
    final before = _labels;
    setState(() => _labels = labels);
    try {
      await widget.prefs.setQuickLabels(labels);
    } on Object catch (e) {
      debugPrint('Quick labels not saved: ${e.runtimeType}');
      if (mounted) {
        setState(() => _labels = before);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text("Couldn't save the labels.")));
      }
    }
  }

  Future<void> _edit(List<QuickLabel> labels, int? index) async {
    final edited = await showQuickLabelSheet(
      context,
      label: index == null ? null : labels[index],
      taken: {
        for (final (i, l) in labels.indexed)
          if (i != index) l.key,
      },
    );
    if (edited == null || !mounted) return;
    final (label,) = edited;
    await _save([
      for (final (i, l) in labels.indexed)
        if (i != index) l else ?label,
      if (index == null) ?label,
    ]);
  }

  void _reorder(List<QuickLabel> labels, int from, int to) {
    final list = [...labels];
    final moved = list.removeAt(from);
    // [to] is already adjusted for the removed item (`onReorderItem`).
    list.insert(to, moved);
    _save(list);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final labels = _labels;
    return SettingsFrame(
      title: 'Quick labels',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, Space.lg),
          child: Text(
            'A UPI payment to a person, such as a ride paid to the driver, can be labelled in one tap: '
            'from its notification (the first three, most used first) or its sheet. '
            'A label names that payment only, unless it remembers the UPI ID.',
            style: t.bodyMedium?.copyWith(color: c.muted),
          ),
        ),
        if (labels == null)
          const LinearProgressIndicator()
        else ...[
          if (labels.isEmpty)
            Surface(
              padding: const EdgeInsets.all(Space.xl),
              child: Text('No labels. Add one below.', style: t.bodyMedium?.copyWith(color: c.muted)),
            )
          else
            Surface(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: ReorderableListView(
                key: const ValueKey('quick-labels'),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: (from, to) => _reorder(labels, from, to),
                children: [
                  for (final (i, l) in labels.indexed)
                    ListTile(
                      key: ValueKey('quick-label-${l.key}'),
                      contentPadding: const EdgeInsets.only(left: Space.lg, right: Space.xs),
                      leading: CategoryBadge(l.category, size: 36),
                      title: Text(l.name),
                      subtitle: Text(
                        l.remember ? '${l.category.label} · remembers the UPI ID' : l.category.label,
                        style: t.bodySmall?.copyWith(color: c.muted),
                      ),
                      onTap: () => _edit(labels, i),
                      trailing: ReorderableDragStartListener(
                        index: i,
                        child: Padding(
                          padding: const EdgeInsets.all(Space.md),
                          child: Icon(Icons.drag_handle, color: c.muted, semanticLabel: 'Reorder'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: Space.lg),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('quick-label-add'),
              onPressed: labels.length >= QuickLabel.max ? null : () => _edit(labels, null),
              icon: const Icon(Icons.add),
              label: const Text('Add a label'),
            ),
          ),
          if (labels.length >= QuickLabel.max) ...[
            const SizedBox(height: Space.sm),
            Text(
              'Up to ${QuickLabel.max} labels. Delete one to add another.',
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ],
        ],
      ],
    );
  }
}

/// The sheet to add a quick label or change [label]: its name (at most
/// [QuickLabel.maxName] characters, not one of [taken], case aside), its
/// category, and "Remember this UPI ID". Completes with the label, `null`
/// in a record for "Delete", or null when closed.
Future<(QuickLabel?,)?> showQuickLabelSheet(BuildContext context, {QuickLabel? label, Set<String> taken = const {}}) =>
    showModalBottomSheet<(QuickLabel?,)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      elevation: 0,
      builder: (_) => QuickLabelSheet(label: label, taken: taken),
    );

class QuickLabelSheet extends StatefulWidget {
  const QuickLabelSheet({super.key, this.label, this.taken = const {}});
  final QuickLabel? label;
  final Set<String> taken;

  @override
  State<QuickLabelSheet> createState() => _QuickLabelSheetState();
}

class _QuickLabelSheetState extends State<QuickLabelSheet> {
  late final _name = TextEditingController(text: widget.label?.name ?? '');
  late Category? _category = widget.label?.category;
  late bool _remember = widget.label?.remember ?? false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _clean => QuickLabel.cleanName(_name.text);

  String? get _problem {
    final n = _clean;
    if (n.isEmpty) return null;
    if (widget.taken.contains(n.toLowerCase())) return 'There is a label with that name.';
    return null;
  }

  bool get _ready => _clean.isNotEmpty && _problem == null && _category != null;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final editing = widget.label != null;
    return SheetFrame(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
          children: [
            const SheetHandle(),
            Text(editing ? 'Edit label' : 'New label', style: t.titleLarge),
            const SizedBox(height: Space.xs),
            Text(
              'What a payment to a person was: a ride, a tip, a shop.',
              style: t.bodyMedium?.copyWith(color: c.muted),
            ),
            const SizedBox(height: Space.lg),
            TextField(
              key: const ValueKey('quick-label-name'),
              controller: _name,
              autofocus: !editing,
              maxLength: QuickLabel.maxName,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: 'Name', hintText: 'Rapido', errorText: _problem),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Space.sm),
            Text('Category', style: t.titleSmall),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final k in QuickLabel.offered)
                  ChoiceChip(
                    key: ValueKey('quick-label-cat-${k.name}'),
                    avatar: Icon(k.icon, size: 18, color: k.colorIn(context)),
                    label: Text(k.label),
                    selected: _category == k,
                    onSelected: (_) => setState(() => _category = k),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            // Its own Material: the sheet's fill would hide the tile's ink.
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                key: const ValueKey('quick-label-remember'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Remember this UPI ID'),
                subtitle: Text(
                  'Off: only the payment you label. On: every later payment to the same UPI ID gets this label too, '
                  'when the bank names the UPI ID (for a shop you pay often, not a ride: each driver is different).',
                  style: t.bodySmall?.copyWith(color: c.muted),
                ),
                value: _remember,
                onChanged: (v) => setState(() => _remember = v),
              ),
            ),
            const SizedBox(height: Space.lg),
            Row(
              children: [
                if (editing)
                  TextButton(
                    key: const ValueKey('quick-label-delete'),
                    onPressed: () => Navigator.of(context).pop((null,)),
                    child: const Text('Delete'),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('quick-label-save'),
                  onPressed: _ready
                      ? () => Navigator.of(context).pop((QuickLabel(_clean, _category!, remember: _remember),))
                      : null,
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
