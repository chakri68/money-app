import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../../app/category_actions.dart';
import '../../app/controls.dart';
import '../../app/own_categories.dart';
import '../../app/payee_memory.dart' show Undo;
import '../../app/settings_frame.dart';
import '../../app/snapshot.dart' show Category;
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../activity/txn_row.dart' show CategoryBadge;

/// Settings' Categories row: how many of their own and how many hidden;
/// opens [CategoriesPage].
class CategoriesSettingsSection extends StatelessWidget {
  const CategoriesSettingsSection({super.key, required this.actions});
  final CategoryActions actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return ListenableBuilder(
      listenable: actions.prefs,
      builder: (context, _) => FutureBuilder(
        future: actions.settings,
        builder: (context, snap) {
          final s = snap.data ?? CategorySettings.none;
          final line = [
            if (s.own.isNotEmpty) s.own.length == 1 ? '1 of your own' : '${s.own.length} of your own',
            if (s.hidden.isNotEmpty) '${s.hidden.length} hidden',
          ].join(' · ');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeading('Categories'),
              Surface(
                key: const ValueKey('settings-categories'),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => CategoriesPage(actions: actions))),
                padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Add, rename or hide', style: t.titleSmall),
                          const SizedBox(height: Space.xxs),
                          Text(
                            line.isEmpty ? 'The app\'s own' : line,
                            style: t.bodySmall?.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: c.muted),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The owner's own categories (add, rename, change the icon or colour,
/// remove) and the app's (hide or show). Removing or hiding one puts its
/// payments back to the app's pick, with Undo.
class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key, required this.actions});
  final CategoryActions actions;

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  CategoryActions get _actions => widget.actions;
  var _busy = false;

  Future<void> _do(Future<void> Function() action, {String? error}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on ArgumentError catch (e) {
      _snack('${e.message}');
    } on Object catch (e) {
      debugPrint('Categories change failed: ${e.runtimeType}');
      _snack(error ?? "Couldn't change that. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String text, {Undo? undo}) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(text),
        persist: false,
        duration: const Duration(seconds: 6),
        action: undo == null
            ? null
            : SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  try {
                    await undo();
                  } on Object catch (e) {
                    debugPrint('Categories undo failed: ${e.runtimeType}');
                  }
                },
              ),
      ),
    );
  }

  Future<void> _add(CategorySettings s) async {
    final edit = await showCategoryEditSheet(context, settings: s);
    if (edit == null || !mounted) return;
    await _do(() async {
      final made = await _actions.add(edit.label, icon: edit.icon, colour: edit.colour);
      _snack('Added ${made.label}.');
    });
  }

  Future<void> _edit(CategorySettings s, OwnCategory o) async {
    final edit = await showCategoryEditSheet(context, settings: s, editing: o);
    if (edit == null || !mounted) return;
    if (edit.remove) {
      await _do(() async {
        final undo = await _actions.remove(o.category);
        _snack("Removed ${o.label}. Its payments show the app's pick.", undo: undo);
      });
      return;
    }
    await _do(() => _actions.edit(o.id, label: edit.label, icon: edit.icon, colour: edit.colour));
  }

  Future<void> _hide(Category c, {required bool hidden}) => _do(() async {
    final undo = await _actions.setHidden(c, hidden: hidden);
    _snack(hidden ? "Hid ${c.label}. Its payments show the app's pick." : 'Showing ${c.label} again.', undo: undo);
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return ListenableBuilder(
      listenable: _actions.prefs,
      builder: (context, _) => FutureBuilder(
        future: _actions.settings,
        builder: (context, snap) {
          final s = snap.data ?? CategorySettings.none;
          final full = s.own.length >= maxOwnCategories;
          return SettingsFrame(
            title: 'Categories',
            children: [
              SettingsSection(
                'Yours',
                action: TextButton.icon(
                  key: const ValueKey('categories-add'),
                  onPressed: _busy || full || !snap.hasData ? null : () => _add(s),
                  icon: const Icon(Icons.add, size: Sizes.iconSmall),
                  label: const Text('Add'),
                ),
                children: [
                  if (s.own.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.sm),
                      child: Text(
                        'Make your own, like Pets or Rent. Pick them for a payment or a payee as you would any other.',
                        style: t.bodyMedium?.copyWith(color: c.muted),
                      ),
                    )
                  else
                    for (final o in s.own)
                      ListRow(
                        key: ValueKey('categories-own-${o.id}'),
                        leading: CategoryBadge(o.category, size: Sizes.avatarSmall),
                        title: o.label,
                        trailing: Icon(Icons.chevron_right, color: c.muted),
                        onTap: _busy ? null : () => _edit(s, o),
                      ),
                  if (full)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.sm),
                      child: Text(
                        'That is the most: $maxOwnCategories of your own.',
                        style: t.bodySmall?.copyWith(color: c.muted),
                      ),
                    ),
                ],
              ),
              SettingsSection(
                "The app's",
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.sm),
                    child: Text(
                      "A hidden one isn't offered anywhere, and its payments show the app's next pick.",
                      style: t.bodySmall?.copyWith(color: c.muted),
                    ),
                  ),
                  for (final b in Category.builtIns)
                    ListRow(
                      key: ValueKey('categories-builtin-${b.name}'),
                      leading: CategoryBadge(b, size: Sizes.avatarSmall),
                      title: b.label,
                      subtitle: Category.kept.contains(b.name) ? 'Always shown' : null,
                      trailing: Category.kept.contains(b.name)
                          ? null
                          : Switch(
                              key: ValueKey('categories-shown-${b.name}'),
                              value: !s.hidden.contains(b.name),
                              onChanged: _busy ? null : (shown) => _hide(b, hidden: !shown),
                            ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// "New category" from a picker (a payment's category, the add sheet):
/// the same sheet as Settings → Categories, then the category made, or null
/// when closed (or it could not be made: said in a snackbar).
Future<Category?> makeCategory(BuildContext context, CategoryActions actions) async {
  try {
    final s = await actions.settings;
    if (!context.mounted) return null;
    final edit = await showCategoryEditSheet(context, settings: s);
    if (edit == null || edit.remove) return null;
    return await actions.add(edit.label, icon: edit.icon, colour: edit.colour);
  } on Object catch (e) {
    debugPrint('Category not made: ${e.runtimeType}');
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(e is ArgumentError ? '${e.message}' : "Couldn't add it. Try again."), persist: false),
      );
    }
    return null;
  }
}

/// What the edit sheet gives back: a name, icon and colour, or [remove].
typedef CategoryEdit = ({String label, int icon, int colour, bool remove});

/// The sheet to make a category ([editing] null) or change or remove one.
Future<CategoryEdit?> showCategoryEditSheet(
  BuildContext context, {
  required CategorySettings settings,
  OwnCategory? editing,
}) => showAppSheet<CategoryEdit>(
  context,
  builder: (_) => CategoryEditSheet(settings: settings, editing: editing),
);

class CategoryEditSheet extends StatefulWidget {
  const CategoryEditSheet({super.key, required this.settings, this.editing});
  final CategorySettings settings;
  final OwnCategory? editing;

  @override
  State<CategoryEditSheet> createState() => _CategoryEditSheetState();
}

class _CategoryEditSheetState extends State<CategoryEditSheet> {
  late final _name = TextEditingController(text: widget.editing?.label ?? '');
  // A new one gets the next colour along, so two made in a row differ.
  late var _icon = widget.editing?.icon ?? 0;
  late var _colour = widget.editing?.colour ?? widget.settings.own.length % CategoryColors.own.length;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? get _problem => categoryNameProblem(_name.text, widget.settings, except: widget.editing?.id);

  bool get _changed {
    final e = widget.editing;
    return e == null || cleanCategoryName(_name.text) != e.label || _icon != e.icon || _colour != e.colour;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final editing = widget.editing;
    final problem = _name.text.trim().isEmpty ? null : _problem;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final preview = OwnCategory(id: 'preview', label: 'x', icon: _icon, colour: _colour).category;
    return SheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.sm),
              children: [
                SheetHeader(
                  leading: CategoryBadge(preview, size: Sizes.sheetBadge),
                  title: editing == null ? 'New category' : 'Edit category',
                ),
                TextField(
                  key: const ValueKey('category-name'),
                  controller: _name,
                  autofocus: editing == null,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [LengthLimitingTextInputFormatter(maxCategoryName)],
                  decoration: InputDecoration(labelText: 'Name', errorText: problem),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Space.lg),
                Text('Icon', style: t.titleSmall),
                const SizedBox(height: Space.sm),
                _EvenGrid(
                  children: [
                    for (final (i, icon) in ownCategoryIcons.indexed)
                      _Choice(
                        key: ValueKey('category-icon-$i'),
                        selected: i == _icon,
                        onTap: () => setState(() => _icon = i),
                        semantics: ownCategoryIconNames[i],
                        child: Icon(icon, color: preview.colorIn(context)),
                      ),
                  ],
                ),
                const SizedBox(height: Space.lg),
                Text('Colour', style: t.titleSmall),
                const SizedBox(height: Space.sm),
                _EvenGrid(
                  cell: _colourCell,
                  children: [
                    for (final (i, (light, darkTone)) in CategoryColors.own.indexed)
                      _Choice(
                        key: ValueKey('category-colour-$i'),
                        selected: i == _colour,
                        size: _colourCell,
                        onTap: () => setState(() => _colour = i),
                        semantics: 'Colour ${i + 1}',
                        child: Container(
                          width: Sizes.iconSmall + Space.sm,
                          height: Sizes.iconSmall + Space.sm,
                          decoration: BoxDecoration(color: dark ? darkTone : light, shape: BoxShape.circle),
                        ),
                      ),
                  ],
                ),
                if (editing != null) ...[
                  const SizedBox(height: Space.lg),
                  Text(
                    "Removing it puts its payments back to the app's pick. You can undo it.",
                    style: t.bodySmall?.copyWith(color: c.muted),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (editing != null)
                  DestructiveButton(
                    key: const ValueKey('category-remove'),
                    label: 'Remove',
                    onPressed: () =>
                        Navigator.of(context).pop((label: editing.label, icon: _icon, colour: _colour, remove: true)),
                  )
                else
                  const SizedBox.shrink(),
                FilledButton(
                  key: const ValueKey('category-save'),
                  onPressed: _problem != null || !_changed
                      ? null
                      : () => Navigator.of(context).pop((
                          label: cleanCategoryName(_name.text),
                          icon: _icon,
                          colour: _colour,
                          remove: false,
                        )),
                  child: Text(editing == null ? 'Add' : 'Save'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A colour's choice: smaller than an icon's, so all of them fit one row
/// on a phone.
const _colourCell = Sizes.target - Space.sm;

/// Choices ([cell] square) in even columns edge to edge: as many
/// a row as fit, rows as full as each other (8 colours: two rows of 4), the
/// last row's gaps kept so every column lines up.
class _EvenGrid extends StatelessWidget {
  const _EvenGrid({required this.children, this.cell = Sizes.target});
  final List<Widget> children;
  final double cell;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final n = children.length;
      final fit = ((box.maxWidth + Space.xxs) / (cell + Space.xxs)).floor().clamp(1, n);
      final rows = (n / fit).ceil();
      final cols = (n / rows).ceil();
      return Column(
        children: [
          for (var r = 0; r < rows; r++)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : Space.sm),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = r * cols; i < (r + 1) * cols; i++)
                    i < n ? children[i] : SizedBox(width: cell, height: cell),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// A round choice: ringed in the accent when [selected]; fades while pressed.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.semantics,
    this.size = Sizes.target,
  });
  final bool selected;
  final double size;
  final VoidCallback onTap;
  final Widget child;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: semantics,
      // No ripple: the ring says which is picked.
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: selected ? c.accent : Colors.transparent, width: 2),
          ),
          child: child,
        ),
      ),
    );
  }
}
