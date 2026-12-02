import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Glass look: frosted, translucent surfaces over a soft gradient backdrop
/// tinted with the app palette (user's request, 2026-12-01).
///
/// Blur is expensive on phones: blur only large surfaces (cards, the nav
/// bar), never each row of a list. Rows inside a [Glass] card are plain.

/// Full-screen backdrop: a base colour with three blurred colour fields.
class GradientBackdrop extends StatelessWidget {
  const GradientBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? const Color(0xFF0E110F) : Palette.paper;
    final a = dark ? 0.85 : 0.8;
    return DecoratedBox(
      decoration: BoxDecoration(color: base),
      child: Stack(
        children: [
          Positioned.fill(
            // The colour fields reach past the edges; keep them inside.
            child: ClipRect(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _FieldsPainter([
                    (
                      const Alignment(-1.1, -0.95),
                      0.95,
                      Palette.sage.withValues(alpha: a),
                    ),
                    (
                      const Alignment(1.15, -0.35),
                      0.85,
                      Palette.lavender.withValues(alpha: a),
                    ),
                    (
                      const Alignment(-0.6, 1.1),
                      0.9,
                      Palette.amber.withValues(alpha: a * 0.8),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _FieldsPainter extends CustomPainter {
  _FieldsPainter(this.fields);
  final List<(Alignment, double, Color)> fields;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide;
    for (final (at, scale, color) in fields) {
      final c = at.alongSize(size);
      final radius = r * scale;
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_FieldsPainter old) => old.fields != fields;
}

/// A frosted card. [blur] false gives the same look without the backdrop
/// filter, for surfaces repeated many times on screen.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
    this.blur = true,
    this.tint,
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool blur;
  final Color? tint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    final fill = tint ?? (dark ? Colors.white : Colors.white);
    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            fill.withValues(alpha: dark ? 0.12 : 0.62),
            fill.withValues(alpha: dark ? 0.05 : 0.38),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? 0.12 : 0.7),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    if (blur) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: surface,
      );
    }
    return ClipRRect(borderRadius: shape, child: surface);
  }
}

/// Floating frosted bottom navigation.
class GlassNavBar extends StatelessWidget {
  const GlassNavBar({
    super.key,
    required this.index,
    required this.onSelect,
    required this.items,
  });
  final int index;
  final ValueChanged<int> onSelect;
  final List<(IconData, IconData, String)> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Glass(
        radius: 32,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            for (final (i, (icon, selected, label)) in items.indexed)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: label,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(26),
                    onTap: () => onSelect(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        color: i == index
                            ? scheme.primary.withValues(alpha: 0.18)
                            : null,
                      ),
                      child: ExcludeSemantics(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              i == index ? selected : icon,
                              color: i == index
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              label,
                              style: t.labelSmall?.copyWith(
                                color: i == index
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                                fontWeight: i == index ? FontWeight.w600 : null,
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
      ),
    );
  }
}

/// Section heading used on glass screens.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
        ?action,
      ],
    ),
  );
}
