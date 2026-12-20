/// The studio behind the app, things in theory (decisions.md, UI: "the
/// studio signs the app"): its mark in the app's own colours, the breathing
/// loader drawn from it, and the footer at the end of Settings that links to
/// thingsintheory.com. The app keeps its own identity (`money.`, Manrope,
/// pear); the studio only signs it.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'controls.dart' show Wordmark;
import 'motion.dart';
import 'share.dart';
import 'theme.dart';

/// The studio's site, as the footer shows it. `Share.kt` opens only this
/// (`openStudio`); the app opens no other web page.
const studioSite = 'thingsintheory.com';

/// The studio's mark: two soft, tilted shapes, the overlap cut out
/// ("things" meeting "theory"). [ink] is the first shape, [accent] the
/// second, [cut] the overlap (the surface behind, so it reads as a hole).
/// [spread] 0 is the mark at rest; 1 pulls the shapes apart (the loader).
class StudioMarkPainter extends CustomPainter {
  StudioMarkPainter({required this.ink, required this.accent, required this.cut, this.spread = 0});
  final Color ink;
  final Color accent;
  final Color cut;
  final double spread;

  /// The mark's box in its own units (as drawn for the brand kit).
  static const _box = Rect.fromLTWH(26, 30, 116, 108);

  /// How far the shapes part at [spread] 1, in the mark's units.
  static const _part = Offset(9, -5);

  /// A rotated ellipse as a polygon (smooth at any size the app draws).
  static Path _ellipse(Offset c, double rx, double ry, double degrees) {
    final a = degrees * math.pi / 180;
    final cosA = math.cos(a), sinA = math.sin(a);
    final path = Path();
    const steps = 96;
    for (var i = 0; i < steps; i++) {
      final t = 2 * math.pi * i / steps;
      final x = rx * math.cos(t), y = ry * math.sin(t);
      final p = Offset(c.dx + x * cosA - y * sinA, c.dy + x * sinA + y * cosA);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / _box.width, size.height / _box.height);
    canvas
      ..save()
      ..translate((size.width - _box.width * scale) / 2, (size.height - _box.height * scale) / 2)
      ..scale(scale)
      ..translate(-_box.left, -_box.top);
    final shift = _part * spread;
    final left = _ellipse(const Offset(68, 92) - shift, 35, 31, -30);
    final right = _ellipse(const Offset(100, 76) + shift, 33, 36, 25);
    canvas
      ..drawPath(left, Paint()..color = ink)
      ..drawPath(right, Paint()..color = accent)
      ..drawPath(Path.combine(PathOperation.intersect, left, right), Paint()..color = cut)
      ..restore();
  }

  @override
  bool shouldRepaint(StudioMarkPainter old) =>
      old.ink != ink || old.accent != accent || old.cut != cut || old.spread != spread;
}

/// The studio's mark at [size], on [surface] (default: the page background).
class StudioMark extends StatelessWidget {
  const StudioMark({super.key, this.size = 24, this.surface});
  final double size;
  final Color? surface;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: StudioMarkPainter(ink: c.text, accent: c.markAccent, cut: surface ?? c.background),
      ),
    );
  }
}

/// The app's loader for a wait of unknown length (a sheet or page loading):
/// the studio's mark breathing, its shapes drifting apart and back
/// ([Motion.breathe] a breath). Still, at rest, when the system asks for
/// less motion. [ink] and [surface] default to the text and page colours;
/// over the photo viewer's scrim pass its own.
class BreatheIndicator extends StatefulWidget {
  const BreatheIndicator({super.key, this.size = 40, this.ink, this.surface, this.label = 'Loading'});
  final double size;
  final Color? ink;
  final Color? surface;

  /// Read by screen readers.
  final String label;

  @override
  State<BreatheIndicator> createState() => _BreatheIndicatorState();
}

class _BreatheIndicatorState extends State<BreatheIndicator> with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(vsync: this, duration: Motion.breathe);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context, Motion.breathe) == Motion.instant) {
      _breath
        ..stop()
        ..value = 0;
    } else if (!_breath.isAnimating) {
      _breath.repeat();
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      label: widget.label,
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _breath,
          builder: (context, _) => CustomPaint(
            painter: StudioMarkPainter(
              ink: widget.ink ?? c.text,
              accent: c.markAccent,
              cut: widget.surface ?? c.background,
              // Apart and back once a breath, easing at both ends.
              spread: (1 - math.cos(2 * math.pi * _breath.value)) / 2,
            ),
          ),
        ),
      ),
    );
  }
}

/// The end of Settings: the app's wordmark, then "made by things in theory"
/// with the studio's mark, which opens [studioSite] in the browser. When no
/// browser opens it, says so.
class StudioFooter extends StatelessWidget {
  const StudioFooter({super.key, required this.opener});
  final StudioSiteOpener opener;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await opener.openStudioSite();
    } on ShareUnavailable {
      messenger?.showSnackBar(const SnackBar(content: Text('No browser to open $studioSite')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: Space.section, bottom: Space.xxl),
      child: Column(
        children: [
          const Wordmark(size: 20),
          const SizedBox(height: Space.xs),
          Semantics(
            link: true,
            label: 'Made by things in theory. Opens $studioSite',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('studio-footer'),
              borderRadius: BorderRadius.circular(Radii.pill),
              onTap: () => _open(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Sizes.target),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.md),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('made by', style: t.bodySmall?.copyWith(color: c.muted)),
                      const SizedBox(width: Space.tight),
                      const StudioMark(size: 18),
                      const SizedBox(width: Space.xs),
                      Text('things in theory', style: t.bodySmall?.copyWith(color: c.text, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Text(studioSite, style: t.bodySmall?.copyWith(color: c.muted)),
        ],
      ),
    );
  }
}
