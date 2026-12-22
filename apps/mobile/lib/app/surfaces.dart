import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'amount.dart' show PrivacyMode;
import 'motion.dart';
import 'theme.dart';

/// Surfaces (2026-12-03 restyle, UI-3a): content sits on solid [Surface]
/// cards with no border (a card stands off the page by its fill: white on
/// paper in light, `card` on charcoal in dark); frosted glass ([Frosted]) is
/// only for chrome that floats over content: the tab bar, the top bar once
/// content scrolls under it, and bottom sheets. On a sheet ([SheetFrame],
/// whose fill is the card colour) a card becomes a `raised` group. Controls
/// (fields, chips, segmented tracks, tonal and disabled buttons) fill one
/// step off what they sit on ([fillOn]): `raised` in a card or on a sheet,
/// `card` on the page or in a raised group: never the same fill on the
/// same fill.

/// How far a [Surface] sits off the page.
enum SurfaceLevel {
  /// A card on the page.
  card,

  /// A tile inside a card or a sheet (a message, a candidate payment).
  raised,
}

/// Whether [context] is on a bottom sheet ([SheetFrame]).
bool onSheet(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_OnSheet>() != null;

/// The fill that stands off what [context] sits on (a field, a chip, a
/// segmented track, a tonal or disabled button): [AppColors.card] on the
/// page or in a raised group, [AppColors.raised] in a card or on a sheet.
Color fillOn(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_ControlFill>()?.color ?? AppColors.of(context).card;

/// Fields, chips and segmented tracks under it fill with [color]
/// ([fillOn]; the theme's input and chip fills too).
class _ControlFill extends InheritedWidget {
  const _ControlFill({required this.color, required super.child});
  final Color color;

  @override
  bool updateShouldNotify(_ControlFill oldWidget) => color != oldWidget.color;
}

/// [child] with its controls filled with [color] (see [fillOn]): the
/// theme's fields, chips and disabled primary buttons too.
Widget _withControlFill(BuildContext context, Color color, Widget child) {
  final theme = Theme.of(context);
  final c = AppColors.of(context);
  return Theme(
    data: theme.copyWith(
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(fillColor: color),
      chipTheme: theme.chipTheme.copyWith(backgroundColor: color),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          disabledBackgroundColor: color,
        ).merge(theme.filledButtonTheme.style),
      ),
    ),
    child: _ControlFill(color: color, child: child),
  );
}

class _OnSheet extends InheritedWidget {
  const _OnSheet({required super.child});

  @override
  bool updateShouldNotify(_OnSheet oldWidget) => false;
}

/// A solid card with no border: [AppColors.card] on a page; on a sheet, and
/// for a tile inside a card ([SurfaceLevel.raised]), [AppColors.raised].
/// Controls inside take the other fill ([fillOn]).
/// Sections use [Radii.card], inner tiles [Radii.tile].
class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.lg),
    this.radius = Radii.card,
    this.level = SurfaceLevel.card,
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final SurfaceLevel level;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    final raised = level == SurfaceLevel.raised || onSheet(context);
    final content = Padding(padding: padding, child: child);
    return Material(
      color: raised ? c.raised : c.card,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        // Controls fill one step off it: raised in a card, card in a raised group.
        child: _withControlFill(context, raised ? c.card : c.raised, content),
      ),
    );
  }
}

/// A tappable area with no ripple or grey highlight: its content fades a
/// little while pressed (tester feedback: the ripple behind rows looked bad).
/// Keeps a button's semantics, and a long press.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  var _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: widget.onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        child: AnimatedOpacity(
          opacity: _down ? 0.55 : 1,
          duration: reduce ? Duration.zero : Duration(milliseconds: _down ? 60 : 160),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Frosted glass for floating chrome only: a mostly opaque fill over a soft
/// blur. Never for cards or lists (blur is costly and hurts legibility).
class Frosted extends StatelessWidget {
  const Frosted({super.key, required this.child, this.borderRadius = BorderRadius.zero, this.border, this.color});
  final Widget child;
  final BorderRadius borderRadius;

  /// The fill; defaults to [AppColors.chrome].
  final Color? color;

  /// Hairline edges; defaults to all round.
  final Border? border;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color ?? c.chrome,
            borderRadius: borderRadius,
            border: border ?? Border.all(color: c.border),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The frosted top bar over a page: clear while the page is at its top,
/// frosted with a hairline once content scrolls under it ([offset] > 4).
/// [title] fades in once the page's own header has scrolled away, unless
/// [alwaysTitle]. [height] is below the status bar.
class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.offset,
    this.title,
    this.leading,
    this.height = 48,
    this.alwaysTitle = false,
    this.actions = const [],
  });
  final double offset;
  final String? title;
  final bool alwaysTitle;
  final Widget? leading;
  final double height;

  /// Buttons at the end (a page's share or menu).
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final insets = MediaQuery.paddingOf(context);
    final top = insets.top;
    final scrolled = offset > 4;
    final showTitle = title != null && (alwaysTitle || offset > 56);
    final bar = SizedBox(
      height: top + height,
      child: Padding(
        // Clear of the status bar, and of side system bars in landscape.
        padding: EdgeInsets.only(top: top, left: insets.left, right: insets.right),
        child: Row(
          children: [
            if (leading != null) leading! else const SizedBox(width: Space.page),
            Expanded(
              child: AnimatedOpacity(
                opacity: showTitle ? 1 : 0,
                duration: Motion.of(context, Motion.fast),
                child: Text(
                  title ?? '',
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: leading == null ? TextAlign.center : TextAlign.start,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (actions.isNotEmpty) ...[
              ...actions,
              const SizedBox(width: Space.xs),
            ] else
              SizedBox(width: leading == null ? Space.page : 56),
          ],
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: scrolled ? 1 : 0,
              duration: Motion.of(context, Motion.fast),
              child: Frosted(
                border: Border(bottom: BorderSide(color: c.border)),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
        bar,
      ],
    );
  }
}

/// How far [n] scrolled a page's main list (null: a nested or horizontal
/// list), for [TopBar.offset].
double? pageScrollOffset(ScrollNotification n) {
  if (n.depth != 0 || n.metrics.axis != Axis.vertical) return null;
  return n.metrics.pixels;
}

/// Floating frosted bottom navigation. The selected tab's pill glides
/// over to a newly picked tab with the screens ([Motion.tab],
/// [Motion.glide]), stretching a little on the way; instant under reduced
/// motion.
class FrostedNavBar extends StatefulWidget {
  const FrostedNavBar({super.key, required this.index, required this.onSelect, required this.items});
  final int index;
  final ValueChanged<int> onSelect;
  final List<(IconData, IconData, String)> items;

  @override
  State<FrostedNavBar> createState() => _FrostedNavBarState();
}

class _FrostedNavBarState extends State<FrostedNavBar> with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(vsync: this, value: 1, duration: Motion.tab);
  late double _from = widget.index.toDouble();

  @override
  void didUpdateWidget(FrostedNavBar old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    // From wherever the pill is now, on its way to the old tab (it may be
    // mid-slide).
    _from = _from + (old.index - _from) * Motion.glide.transform(_slide.value);
    _slide
      ..duration = Motion.of(context, Motion.tab)
      ..value = 0;
    // With the screens (AppShell): the clock starts after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _slide.value == 0) _slide.forward();
    });
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  /// The pill's position, in tabs.
  double get _at => _from + (widget.index - _from) * Motion.glide.transform(_slide.value);

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    final index = widget.index;
    final items = widget.items;
    // The side margin past any side system bar (landscape).
    final insets = MediaQuery.paddingOf(context);
    return SafeArea(
      top: false,
      left: false,
      right: false,
      minimum: const EdgeInsets.only(bottom: Space.md),
      child: Padding(
        padding: EdgeInsets.only(left: insets.left + Space.page, right: insets.right + Space.page),
        child: DecoratedBox(
          // A soft lift so the bar reads as floating over solid content.
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.pill),
            boxShadow: [BoxShadow(color: c.shadow, blurRadius: 24, offset: const Offset(0, 8))],
          ),
          child: Frosted(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: LayoutBuilder(
                builder: (context, box) {
                  final slot = box.maxWidth / items.length;
                  return Stack(
                    children: [
                      // The pill, under the row.
                      Positioned.fill(
                        child: AnimatedBuilder(
                          animation: _slide,
                          builder: (context, _) {
                            // Stretches in its direction of travel, most at
                            // mid-way, and gathers back as it lands.
                            final travel = (widget.index - _from).abs();
                            final stretch = travel == 0
                                ? 0.0
                                : 0.25 * slot * math.sin(math.pi * Motion.move.transform(_slide.value.clamp(0.0, 1.0)));
                            final left = _at * slot - (widget.index > _from ? 0 : stretch);
                            return Stack(
                              children: [
                                Positioned(
                                  left: left,
                                  top: 0,
                                  bottom: 0,
                                  width: slot + stretch,
                                  child: DecoratedBox(
                                    decoration: ShapeDecoration(shape: const StadiumBorder(), color: c.accentSoft),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      Row(
                        children: [
                          for (final (i, (icon, selected, label)) in items.indexed)
                            Expanded(
                              child: Semantics(
                                button: true,
                                selected: i == index,
                                label: label,
                                child: InkWell(
                                  customBorder: const StadiumBorder(),
                                  // The pill is the feedback: no ripple under it.
                                  splashFactory: NoSplash.splashFactory,
                                  highlightColor: Colors.transparent,
                                  onTap: () => widget.onSelect(i),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 7),
                                    child: ExcludeSemantics(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            i == index ? selected : icon,
                                            size: 22,
                                            color: i == index ? c.onAccentSoft : c.muted,
                                          ),
                                          const SizedBox(height: 2),
                                          // One line at any text size: shrinks rather than wraps.
                                          FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: AnimatedDefaultTextStyle(
                                              duration: Motion.of(context, Motion.fast),
                                              style: t.labelSmall!.copyWith(
                                                color: i == index ? c.onAccentSoft : c.muted,
                                                fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                                              ),
                                              child: Text(label),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round icon on a soft tint of [color] (list rows, stat tiles, states).
class IconDisc extends StatelessWidget {
  const IconDisc(this.icon, {super.key, this.color, this.size = 40});
  final IconData icon;

  /// Defaults to the accent.
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = this.color ?? c.accent;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: c.tint(color)),
      child: Icon(icon, size: size * 0.5, color: color),
    );
  }
}

/// Section heading on a page or in a sheet.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.xs, Space.section, Space.xs, Space.sm),
    // At least 32 tall; grows with large text, never clips.
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
          ?action,
        ],
      ),
    ),
  );
}

/// Rows on one card, split by inset hairlines.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children, this.indent = 0});
  final List<Widget> children;

  /// Where the hairline starts (past a row's icon).
  final double indent;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, w) in children.indexed) ...[if (i > 0) Divider(height: 1, indent: indent), w],
    ],
  );
}

/// Opens a bottom sheet the one way every sheet opens (UI-3a): scroll-
/// controlled, clear of the status bar, no elevation (the [SheetFrame] is
/// the surface), sliding in over [Motion.emphasis] and out over
/// [Motion.standard] (instant with reduced motion). The sheet's route sits
/// above the shell's [PrivacyMode]: it is carried over, so amounts (and
/// message text) stay blurred.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  RouteSettings? routeSettings,
  bool useSafeArea = true,
}) {
  final privacy = PrivacyMode.of(context);
  return showModalBottomSheet<T>(
    context: context,
    routeSettings: routeSettings,
    isScrollControlled: true,
    useSafeArea: useSafeArea,
    elevation: 0,
    sheetAnimationStyle: AnimationStyle(
      duration: Motion.of(context, Motion.emphasis),
      reverseDuration: Motion.of(context, Motion.standard),
    ),
    builder: privacy == null
        ? builder
        : (_) => PrivacyMode(
            notifier: privacy,
            child: Builder(builder: builder),
          ),
  );
}

/// The frame of a bottom sheet: near-opaque chrome ([AppColors.sheet]) with
/// [Radii.sheet] top corners and no border. The fill runs behind the system
/// navigation bar, but [child] stops above it, and above the keyboard when it
/// is up, so content never scrolls under either (sheets need no keyboard
/// padding of their own: [child] sees no view insets). What sits on it takes
/// the sheet's fills ([fillOn], [onSheet]).
class SheetFrame extends StatelessWidget {
  const SheetFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bar = MediaQuery.viewPaddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Frosted(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
      border: const Border(),
      color: c.sheet,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard > bar ? keyboard : bar),
        child: MediaQuery.removeViewInsets(
          context: context,
          removeBottom: true,
          child: Builder(
            builder: (context) => MediaQuery.removeViewPadding(
              context: context,
              removeBottom: true,
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: _withControlFill(context, c.raised, _OnSheet(child: child)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A sheet's drag handle.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: Sizes.handleWidth,
      height: Sizes.handleHeight,
      margin: const EdgeInsets.only(bottom: Space.lg),
      decoration: BoxDecoration(color: AppColors.of(context).faint, borderRadius: BorderRadius.circular(Radii.pill)),
    ),
  );
}

/// The top of a sheet (UI-3a): the drag handle, then a Manrope [title] (with
/// an optional [subtitle] and [leading] mark), round [actions] and a round
/// close button (pops the sheet; [onClose] instead when given; hidden with
/// `showClose: false`). [title] may be a [String] or any widget.
class SheetHeader extends StatelessWidget {
  const SheetHeader({
    super.key,
    this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
    this.showClose = true,
    this.onClose,
    this.titleStyle,
  });
  final Object? title;
  final Widget? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final bool showClose;
  final VoidCallback? onClose;

  /// Defaults to [sheetTitleStyle].
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context) {
    final style = titleStyle ?? sheetTitleStyle(context);
    final title = switch (this.title) {
      final String s => Text(s, style: style),
      final Widget w => DefaultTextStyle.merge(style: style, child: w),
      _ => null,
    };
    final hasRow = title != null || leading != null || actions.isNotEmpty || showClose;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SheetHandle(),
        if (hasRow)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: Space.md)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ?title,
                      if (subtitle case final s?)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.xxs),
                          child: DefaultTextStyle.merge(
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.of(context).muted),
                            child: s,
                          ),
                        ),
                    ],
                  ),
                ),
                for (final a in actions)
                  Padding(
                    padding: const EdgeInsets.only(left: Space.sm),
                    child: a,
                  ),
                if (showClose)
                  Padding(
                    padding: const EdgeInsets.only(left: Space.sm),
                    child: SheetIconButton(
                      key: const ValueKey('sheet-close'),
                      icon: Icons.close,
                      tooltip: 'Close',
                      onPressed: onClose ?? () => Navigator.of(context).maybePop(),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A round icon action on a sheet (close, share): drawn [Sizes.control] on
/// the sheet's raised fill, a [Sizes.target] tap target.
class SheetIconButton extends StatelessWidget {
  const SheetIconButton({super.key, required this.icon, required this.tooltip, this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(
        backgroundColor: fillOn(context),
        foregroundColor: c.text,
        fixedSize: const Size.square(Sizes.control),
        minimumSize: const Size.square(Sizes.control),
        shape: const CircleBorder(),
      ),
    );
  }
}

/// A round 44 px icon action on [AppColors.card] (a page header's add,
/// privacy and settings buttons): 48 px tap target.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.tooltip, this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: Space.sm),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 22),
        style: IconButton.styleFrom(
          backgroundColor: c.card,
          foregroundColor: c.text,
          disabledBackgroundColor: c.card,
          fixedSize: const Size.square(Sizes.control),
          minimumSize: const Size.square(Sizes.control),
          shape: const CircleBorder(),
        ),
      ),
    );
  }
}

/// A section heading on a page (guide §5: Manrope 20/600) with an optional
/// action at the end ("See all").
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.xs, Space.section, 0, Space.xs),
    // At least a tap target tall; grows with large text, never clips.
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.target),
      child: Row(
        children: [
          Expanded(child: Text(text, style: sectionHeadingStyle(context))),
          ?action,
        ],
      ),
    ),
  );
}
