import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'surfaces.dart';
import 'theme.dart';

/// Shared controls (UI-3a). Buttons come in three kinds, all pills at least
/// [Sizes.target] tall:
/// - primary: a plain `FilledButton` (the theme gives it the accent fill and
///   onAccent text; disabled is raised with faint text);
/// - secondary: [TonalButton] (the surface's raised fill, text colour);
/// - quiet: a plain `TextButton` (accent text).
/// Chips are the theme's (`ChoiceChip`, `ActionChip`: no outline, selected
/// in the accent); text fields are the theme's (filled, radius 16, accent
/// ring on focus); switches are the theme's. On a sheet all of them take
/// the fills of what they sit on by themselves (`fillOn`).

/// A secondary action: a tonal pill one step off what it sits on ([fillOn]:
/// raised on a sheet or in a card, card on the page or in a raised group)
/// with text-coloured label and icon. [expand] fills the width.
class TonalButton extends StatelessWidget {
  const TonalButton({super.key, required this.label, this.onPressed, this.icon, this.expand = false});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final style = FilledButton.styleFrom(
      backgroundColor: fillOn(context),
      foregroundColor: c.text,
      disabledBackgroundColor: fillOn(context),
      disabledForegroundColor: c.faint,
      minimumSize: Size(expand ? double.infinity : 64, Sizes.target),
    );
    final text = Text(label, maxLines: 2, textAlign: TextAlign.center);
    return icon == null
        ? FilledButton.tonal(onPressed: onPressed, style: style, child: text)
        : FilledButton.tonal(
            onPressed: onPressed,
            style: style,
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: Space.sm),
                Flexible(child: text),
              ],
            ),
          );
  }
}

/// A segmented control (UI-3a): a pill track ([fillOn]) with the selected segment an accent pill (onAccent
/// text, a step bolder), [Sizes.target] tall. [expand] spreads the segments
/// over the width; else it is as wide as its labels. Each segment is a
/// button in a mutually exclusive group for screen readers.
class SegmentedControl<T> extends StatelessWidget {
  const SegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    this.onChanged,
    this.expand = false,
  });

  /// Each segment's value and label.
  final List<(T, String)> segments;
  final T selected;
  final ValueChanged<T>? onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    final last = segments.length - 1;
    // Each segment's hit area is the full track height (a 48 px target):
    // the pill is drawn inset inside it.
    Widget segment(int i, T value, String label) {
      final on = value == selected;
      return Semantics(
        button: true,
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onChanged == null || on ? null : () => onChanged!(value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.target),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                i == 0 ? Space.xs : Space.xxs,
                Space.xs,
                i == last ? Space.xs : Space.xxs,
                Space.xs,
              ),
              child: Material(
                key: ValueKey('segment-$value'),
                color: on ? c.accent : Colors.transparent,
                shape: const StadiumBorder(),
                animationDuration: Motion.of(context, Motion.fast),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.tight),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: t.labelLarge?.copyWith(
                        color: on ? c.onAccent : c.text,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: fillOn(context),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (final (i, (value, label)) in segments.indexed)
            if (expand) Expanded(child: segment(i, value, label)) else segment(i, value, label),
        ],
      ),
    );
  }
}

/// The model's lavender mark (Ask, its suggestions): a [Sizes.mark] disc in
/// [AppColors.intelligence] with a sparkle in [AppColors.onIntelligence].
class IntelligenceMark extends StatelessWidget {
  const IntelligenceMark({super.key, this.size = Sizes.mark});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.intelligence, shape: BoxShape.circle),
      child: Icon(Icons.auto_awesome, size: size * Sizes.markIcon / Sizes.mark, color: c.onIntelligence),
    );
  }
}

/// A labelled detail in a grouped list (a payment's category, a bill's due
/// date): a muted [icon] and [label], then the [value] (a string or any
/// widget) with an optional muted [detail] under it. With [onTap] the row is
/// a button with a chevron. At least [Sizes.target] tall; at large text the
/// label sits above the value instead of beside it.
class DetailRow extends StatelessWidget {
  const DetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.detail,
    this.onTap,
    this.iconColor,
  });
  final IconData icon;
  final String label;
  final Object value;
  final String? detail;
  final VoidCallback? onTap;

  /// Defaults to muted (a category's own colour, for one).
  final Color? iconColor;

  /// The label column's width at normal text size.
  static const labelWidth = 92.0;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final stacked = MediaQuery.textScalerOf(context).scale(16) / 16 > 1.3;
    final labelText = Text(label, style: t.bodyMedium?.copyWith(color: c.muted));
    final valueStyle = t.bodyMedium?.copyWith(fontWeight: FontWeight.w500);
    final value = switch (this.value) {
      final String s => Text(s, style: valueStyle),
      final Widget w => DefaultTextStyle.merge(style: valueStyle, child: w),
      final other => Text('$other', style: valueStyle),
    };
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stacked) labelText,
        value,
        if (detail != null) ...[
          const SizedBox(height: Space.xxs),
          Text(detail!, style: t.bodySmall?.copyWith(color: c.muted)),
        ],
      ],
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.target),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: Space.xxs),
              child: Icon(icon, size: 18, color: iconColor ?? c.muted),
            ),
            const SizedBox(width: Space.md),
            if (!stacked) SizedBox(width: labelWidth, child: labelText),
            Expanded(child: body),
            if (onTap != null) Icon(Icons.chevron_right, size: 20, color: c.muted),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(Radii.tile), child: row);
  }
}

/// A row in a settings-like list (a picker, a category, a recent question):
/// an optional [leading] mark, a [title] with an optional muted [subtitle],
/// and a [trailing] widget, at least [Sizes.target] tall (taller with large
/// text). With [onTap] the whole row is the button.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.selected = false,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Read as selected by screen readers (the current choice).
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Semantics(
      selected: selected,
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.tile),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Sizes.target + Space.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.sm),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: Space.md)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                      if (subtitle != null) Text(subtitle!, style: t.bodySmall?.copyWith(color: c.muted)),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: Space.sm), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rows grouped on one surface with inset hairlines: a [Surface] (raised on
/// a sheet, card on a page) at [Radii.card] (a section) holding a [RowGroup].
class GroupedRows extends StatelessWidget {
  const GroupedRows({super.key, required this.children, this.indent = 0, this.horizontalPadding = Space.lg});
  final List<Widget> children;

  /// Where the hairlines start (past the rows' icons).
  final double indent;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) => Surface(
    radius: Radii.card,
    padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: Space.xs),
    child: RowGroup(indent: indent, children: children),
  );
}
