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

/// Text is set large (over 1.3×): rows stack their parts instead of
/// squeezing them side by side (DetailRow, Spaces' cards and rows).
bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) / 16 > 1.3;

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
      minimumSize: Size(expand ? double.infinity : Sizes.minButtonWidth, Sizes.target),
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
                Icon(icon, size: Sizes.iconSmall),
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
    final stacked = largeText(context);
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

/// A person's initial on a round tint of [color] (muted by default; the
/// owner in the accent, someone who owes you in positive): the one avatar
/// for people in Spaces, a group's members and its balances (UI-3b).
class PersonAvatar extends StatelessWidget {
  const PersonAvatar(this.name, {super.key, this.color, this.size = Sizes.avatar});
  final String name;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = this.color ?? c.muted;
    final t = Theme.of(context).textTheme;
    final style = (size < 32 ? t.labelMedium : t.titleSmall)?.copyWith(color: color, fontWeight: FontWeight.w700);
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: c.tint(color)),
        // The initial never grows past its disc at large text.
        child: Center(
          child: MediaQuery.withNoTextScaling(
            child: Text(name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(), style: style),
          ),
        ),
      ),
    );
  }
}

/// Up to [max] people's avatars overlapping in a row, then "+N" (a space's
/// members on its card). Each disc is ringed in [ring] (what it sits on) so
/// they read apart. Read as "[names] and N more".
class AvatarStack extends StatelessWidget {
  const AvatarStack({
    super.key,
    required this.names,
    this.max = 4,
    this.size = Sizes.avatarSmall,
    this.ring,
    this.ownerFirst = false,
  });
  final List<String> names;

  /// The first name is the owner ("You"): drawn in the accent, as in a
  /// group's member chips and balances.
  final bool ownerFirst;
  final int max;
  final double size;

  /// The fill under the stack; defaults to [AppColors.card].
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final shown = names.take(max).toList();
    final more = names.length - shown.length;
    final step = size * 0.7;
    final count = shown.length + (more > 0 ? 1 : 0);
    if (count == 0) return const SizedBox.shrink();
    Widget ringed(Widget child) => Container(
      padding: const EdgeInsets.all(Space.xxs),
      decoration: BoxDecoration(shape: BoxShape.circle, color: ring ?? c.card),
      child: child,
    );
    final outer = size + Space.xxs * 2;
    return Semantics(
      label: [shown.join(', '), if (more > 0) 'and $more more'].join(' '),
      child: ExcludeSemantics(
        child: SizedBox(
          width: outer + step * (count - 1),
          height: outer,
          child: Stack(
            children: [
              for (final (i, n) in shown.indexed)
                Positioned(
                  left: step * i,
                  child: ringed(PersonAvatar(n, size: size, color: ownerFirst && i == 0 ? c.accent : null)),
                ),
              if (more > 0)
                Positioned(
                  left: step * shown.length,
                  child: ringed(
                    SizedBox.square(
                      dimension: size,
                      child: DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: c.raised),
                        child: Center(
                          child: MediaQuery.withNoTextScaling(
                            child: Text(
                              '+$more',
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.text),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A space's cover badge: its icon in its cover [hue] on that hue's tint, a
/// rounded square like a category badge.
class CoverBadge extends StatelessWidget {
  const CoverBadge({super.key, required this.hue, this.icon = Icons.groups_2_outlined, this.size = Sizes.avatar});
  final Color hue;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: AppColors.of(context).tint(hue),
      borderRadius: BorderRadius.circular(Radii.avatar * size / Sizes.avatar),
    ),
    child: Icon(icon, size: size * 0.5, color: hue),
  );
}

/// The `m` monogram (guide §3): two arches in [AppColors.onBrand] on a
/// pear ([AppColors.brand]) rounded square, as the launcher icon draws it.
/// Decorative: read by its [semanticLabel] only when given.
class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 56, this.semanticLabel, this.muted = false});
  final double size;
  final String? semanticLabel;

  /// Quiet, for bad news (unavailable, an error): a muted `m` on the raised
  /// fill, never the pear of a brand moment.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final mark = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: muted ? c.raised : c.brand, borderRadius: BorderRadius.circular(size * 0.3)),
      child: CustomPaint(painter: _MonogramPainter(muted ? c.muted : c.onBrand)),
    );
    return semanticLabel == null
        ? ExcludeSemantics(child: mark)
        : Semantics(label: semanticLabel, image: true, child: mark);
  }
}

/// The launcher's `m` path (`ic_launcher_foreground.xml`, a 108 grid) drawn
/// at the square's size, a little larger than in the adaptive icon's safe
/// zone.
class _MonogramPainter extends CustomPainter {
  const _MonogramPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // The mark spans 30.74–77.26 × 37.2–70.96 of 108; scale it to 62% of
    // the square's width, centred.
    const left = 30.74, right = 77.26, top = 37.2, bottom = 70.96;
    final scale = size.width * 0.62 / (right - left);
    canvas
      ..save()
      ..translate(
        (size.width - (right - left) * scale) / 2 - left * scale,
        (size.height - (bottom - top) * scale) / 2 - top * scale,
      )
      ..scale(scale);
    final path = Path()
      ..moveTo(30.74, 70.96)
      ..lineTo(30.74, 48.35)
      ..cubicTo(30.74, 33.49, 52.06, 33.49, 54, 48.35)
      ..lineTo(54, 70.96)
      ..moveTo(54, 48.35)
      ..cubicTo(55.94, 33.49, 77.26, 33.49, 77.26, 48.35)
      ..lineTo(77.26, 70.96);
    canvas
      ..drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_MonogramPainter old) => old.color != color;
}

/// The `money.` wordmark ([wordmarkStyle]) at [size]; read as "The Money App".
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'The Money App',
    child: ExcludeSemantics(
      child: Text('money.', style: wordmarkStyle(context).copyWith(fontSize: size)),
    ),
  );
}
