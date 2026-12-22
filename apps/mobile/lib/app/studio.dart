/// The studio behind the app, things in theory (decisions.md, UI: "the
/// studio signs the app"): its mark in the app's own colours, the loader
/// drawn from it (the mark in orbit), its signature at the end of Settings
/// and Overview (linking to thingsintheory.com), and Overview's finale. The app keeps its own identity (`money.`, Manrope,
/// pear); the studio only signs it.
library;

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import 'controls.dart' show Wordmark;
import 'motion.dart';
import 'share.dart';
import 'theme.dart';

/// The studio's site, as the footer shows it. `Share.kt` opens it at a
/// fixed address (`openStudio`); the only other web page the app opens is
/// the local model's download (`openModelDownload`).
const studioSite = 'thingsintheory.com';

/// The studio's mark: two soft, tilted shapes, the overlap cut out
/// ("things" meeting "theory"). [ink] is the first shape, [accent] the
/// second, [cut] the overlap (the surface behind, so it reads as a hole;
/// null: a true hole, for a mark over a moving or translucent surface).
class StudioMarkPainter extends CustomPainter {
  StudioMarkPainter({required this.ink, required this.accent, this.cut});
  final Color ink;
  final Color accent;
  final Color? cut;

  /// The mark's box in its own units (as drawn for the brand kit).
  static const _box = Rect.fromLTWH(26, 30, 116, 108);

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
    final left = _ellipse(const Offset(68, 92), 35, 31, -30);
    final right = _ellipse(const Offset(100, 76), 33, 36, 25);
    final cut = this.cut;
    if (cut == null) {
      // A true hole: each shape without the other.
      canvas
        ..drawPath(Path.combine(PathOperation.difference, left, right), Paint()..color = ink)
        ..drawPath(Path.combine(PathOperation.difference, right, left), Paint()..color = accent);
    } else {
      canvas
        ..drawPath(left, Paint()..color = ink)
        ..drawPath(right, Paint()..color = accent)
        ..drawPath(Path.combine(PathOperation.intersect, left, right), Paint()..color = cut);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(StudioMarkPainter old) => old.ink != ink || old.accent != accent || old.cut != cut;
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
/// the studio's mark in orbit, turning as one at an even pace (a turn every
/// [Motion.orbit]). Still, in its own pose, when the system asks for less
/// motion. [ink] and [surface] default to the text and page colours;
/// over the photo viewer's scrim pass its own.
class StudioLoader extends StatefulWidget {
  const StudioLoader({super.key, this.size = 40, this.ink, this.surface, this.label = 'Loading'});
  final double size;
  final Color? ink;
  final Color? surface;

  /// Read by screen readers.
  final String label;

  @override
  State<StudioLoader> createState() => _StudioLoaderState();
}

class _StudioLoaderState extends State<StudioLoader> with SingleTickerProviderStateMixin {
  late final _orbit = AnimationController(vsync: this, duration: Motion.orbit);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.of(context, Motion.orbit) == Motion.instant) {
      _orbit
        ..stop()
        ..value = 0;
    } else if (!_orbit.isAnimating) {
      _orbit.repeat();
    }
  }

  @override
  void dispose() {
    _orbit.dispose();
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
          animation: _orbit,
          builder: (context, child) => Transform.rotate(angle: 2 * math.pi * _orbit.value, child: child),
          child: CustomPaint(
            painter: StudioMarkPainter(
              ink: widget.ink ?? c.text,
              accent: c.markAccent,
              cut: widget.surface ?? c.background,
            ),
          ),
        ),
      ),
    );
  }
}

/// The studio's wordmark, "things *in theory*", in its own face (Cormorant
/// Garamond 600, "in theory" italic) with the mark as its full stop; under
/// 24 px a plain sage dot instead (the mark is unreadable smaller). Read as
/// "things in theory".
class StudioWordmark extends StatelessWidget {
  const StudioWordmark({super.key, this.size = 26, this.surface, this.stopScale = 1});
  final double size;

  /// The full stop's scale (the finale lands it last); 1 at rest.
  final double stopScale;

  /// Behind the wordmark (the mark's cut-out); default the page background.
  final Color? surface;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final style = TextStyle(
      fontFamily: AppFonts.studio,
      fontSize: size,
      fontWeight: FontWeight.w600,
      height: 1.1,
      color: c.text,
    );
    final dot = size * 0.5;
    return Semantics(
      label: 'things in theory',
      child: ExcludeSemantics(
        child: Text.rich(
          TextSpan(
            style: style,
            children: [
              const TextSpan(text: 'things '),
              const TextSpan(
                text: 'in theory',
                style: TextStyle(fontStyle: FontStyle.italic),
              ),
              WidgetSpan(
                alignment: PlaceholderAlignment.aboveBaseline,
                baseline: TextBaseline.alphabetic,
                child: Transform.scale(
                  scale: stopScale,
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.only(left: size * 0.06),
                    child: size >= 24
                        ? StudioMark(size: dot, surface: surface)
                        : Container(
                            width: size * 0.2,
                            height: size * 0.2,
                            margin: EdgeInsets.only(bottom: size * 0.02),
                            decoration: BoxDecoration(color: c.markAccent, shape: BoxShape.circle),
                          ),
                  ),
                ),
              ),
            ],
          ),
          textScaler: TextScaler.noScaling,
        ),
      ),
    );
  }
}

/// The line over the studio's wordmark, "made with care by", in the
/// studio's own italic, muted: a signature, not a credit line.
class _MadeBy extends StatelessWidget {
  const _MadeBy();

  @override
  Widget build(BuildContext context) => Text(
    'made with care by',
    textScaler: TextScaler.noScaling,
    style: TextStyle(
      fontFamily: AppFonts.studio,
      fontStyle: FontStyle.italic,
      fontWeight: FontWeight.w600,
      fontSize: 19,
      height: 1.1,
      color: AppColors.of(context).muted,
    ),
  );
}

/// Opens the studio's site, saying so when no browser opens it.
Future<void> _openStudio(BuildContext context, StudioSiteOpener opener) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await opener.openStudioSite();
  } on ShareUnavailable {
    messenger?.showSnackBar(const SnackBar(content: Text('No browser to open $studioSite')));
  }
}

/// The studio's signature, tappable when [opener] is set: [child] in a
/// link that reads "Made with care by things in theory. Opens
/// thingsintheory.com". No ripple or highlight behind it: pressed, it only
/// softens.
class _StudioLink extends StatefulWidget {
  const _StudioLink({required this.opener, required this.child});
  final StudioSiteOpener? opener;
  final Widget child;

  @override
  State<_StudioLink> createState() => _StudioLinkState();
}

class _StudioLinkState extends State<_StudioLink> {
  var _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.opener;
    if (open == null) return widget.child;
    return Semantics(
      link: true,
      label: 'Made with care by things in theory. Opens $studioSite',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('studio-footer'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: () => _openStudio(context, open),
        child: AnimatedOpacity(
          opacity: _down ? 0.55 : 1,
          duration: Motion.of(context, Motion.micro),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Sizes.target),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The end of Overview: a colophon. A hairline either side of the studio's
/// mark, then "made with care by" over the studio's wordmark; it opens
/// [studioSite]. As the owner pulls on past it ([StudioFinale]) the mark
/// gathers itself up out of the line and the rest steps back.
class StudioSignOff extends StatelessWidget {
  const StudioSignOff({super.key, this.opener});
  final StudioSiteOpener? opener;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final pull = _FinaleScope.maybeOf(context)?.pull ?? const AlwaysStoppedAnimation(0.0);
    Widget rule() => Container(height: 1, color: c.border);
    Widget recede(Widget child) => ValueListenableBuilder<double>(
      valueListenable: pull,
      builder: (context, p, child) => Opacity(opacity: (1 - 0.8 * p).clamp(0.0, 1.0), child: child),
      child: child,
    );
    return Padding(
      padding: const EdgeInsets.only(top: Space.section * 2, bottom: Space.section),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: recede(rule())),
              const _TurningMark(),
              Expanded(child: recede(rule())),
            ],
          ),
          const SizedBox(height: Space.lg),
          recede(
            _StudioLink(
              opener: opener,
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MadeBy(),
                  SizedBox(height: Space.xxs),
                  StudioWordmark(size: 28),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The sign-off's mark: a tap turns it a quarter, springing past and back
/// (the brand's hover, `Motion.spring`); still under reduced motion. As the
/// owner pulls past the end of Overview ([StudioFinale]) it winds up: a
/// quarter turn, half again its size and rising out of the line, where the
/// finale takes it from.
class _TurningMark extends StatefulWidget {
  const _TurningMark();

  @override
  State<_TurningMark> createState() => _TurningMarkState();
}

class _TurningMarkState extends State<_TurningMark> {
  var _turns = 0;

  @override
  Widget build(BuildContext context) {
    final scope = _FinaleScope.maybeOf(context);
    return Semantics(
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('studio-mark'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _turns++),
        child: SizedBox.square(
          dimension: Sizes.target,
          child: Center(
            child: AnimatedRotation(
              turns: -_turns / 4,
              duration: Motion.of(context, Motion.celebration),
              curve: Motion.spring,
              child: ValueListenableBuilder<double>(
                valueListenable: scope?.pull ?? const AlwaysStoppedAnimation(0.0),
                builder: (context, p, child) => Transform.translate(
                  // Rising slowly at first, then faster: the lift builds.
                  offset: Offset(0, -StudioFinale.rise * math.pow(math.max(p, 0), 2)),
                  child: Transform.rotate(
                    angle: -p * math.pi / 2,
                    child: Transform.scale(scale: 1 + p / 2, child: child),
                  ),
                ),
                child: KeyedSubtree(key: scope?.markKey, child: const StudioMark(size: 24)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The end of Settings: the app's wordmark, then "made with care by" over the
/// studio's wordmark, then its site; tapping opens [studioSite] in the
/// browser.
class StudioFooter extends StatelessWidget {
  const StudioFooter({super.key, required this.opener});
  final StudioSiteOpener opener;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: Space.section, bottom: Space.xxl),
      child: Column(
        children: [
          const Wordmark(size: 20),
          const SizedBox(height: Space.md),
          _StudioLink(
            opener: opener,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _MadeBy(),
                const SizedBox(height: Space.xxs),
                const StudioWordmark(size: 24),
                const SizedBox(height: Space.xs),
                Text(studioSite, style: t.labelSmall?.copyWith(color: c.faint, fontSize: 11, letterSpacing: 0.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What [StudioFinale] shares with the sign-off below it: how far the pull
/// has gone (0 to 1) and the key of the mark the finale flies from.
class _FinaleScope extends InheritedWidget {
  const _FinaleScope({required this.pull, required this.markKey, required super.child});
  final ValueListenable<double> pull;
  final GlobalKey markKey;

  static _FinaleScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_FinaleScope>();

  @override
  bool updateShouldNotify(_FinaleScope old) => old.pull != pull || old.markKey != markKey;
}

/// The Overview's easter egg, around its list. From the very end, pull on
/// past it and the sign-off's mark gathers itself up with the finger
/// (turning, growing, rising out of the line as the rest steps back); past
/// [threshold] it arms (a tick), and letting go there plays the finale: the
/// app fades into the page, the mark carries on from where the finger left
/// it to the middle and settles into orbit, the studio's signature writes
/// itself in, and a tap (or Back) opens the app again at its top. Let go
/// early, or slide back first, and the mark springs back into the line.
/// Never by accident: only a drag that starts at the end counts (not a
/// swipe that runs into it, nor a fling), and only on release.
class StudioFinale extends StatefulWidget {
  const StudioFinale({super.key, required this.child});
  final Widget child;

  /// How far past the end, in logical pixels, a pull arms the finale.
  static const threshold = 340.0;

  /// How far the sign-off's mark has risen out of its line when armed.
  static const rise = 56.0;

  @override
  State<StudioFinale> createState() => _StudioFinaleState();
}

class _StudioFinaleState extends State<StudioFinale> with SingleTickerProviderStateMixin {
  final _markKey = GlobalKey();
  final _pull = ValueNotifier(0.0);

  /// Let go early: the mark springs back into its line, unhurried.
  late final AnimationController _settle = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))
    ..addListener(() => _pull.value = _settleFrom * (1 - Motion.spring.transform(_settle.value)));
  var _settleFrom = 0.0;
  var _pulled = 0.0;
  var _playing = false;

  /// This drag began with the list already at its end: only such a pull
  /// counts, never a swipe that runs into the end.
  var _fromEnd = false;

  /// Pulled past [StudioFinale.threshold] and not back: letting go plays it.
  var _armed = false;
  BuildContext? _scrollContext;

  @override
  void dispose() {
    _settle.dispose();
    _pull.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical || _playing) return false;
    final m = n.metrics;
    switch (n) {
      case ScrollStartNotification(dragDetails: final d):
        _fromEnd = d != null && m.pixels >= m.maxScrollExtent - 1;
        _scrollContext = n.context;
      // Only a finger pulling (never a fling or its momentum), and only from
      // the end.
      case _ when !_fromEnd:
        break;
      // Android's stretch and glow: the list stays at its end and reports
      // the finger's travel past it.
      case OverscrollNotification(dragDetails: _?, overscroll: final o) when o > 0:
        _pullTo(_pulled + o);
      // A bouncing list (iOS, the web): the list itself goes past its end,
      // against resistance, so its travel counts double.
      case ScrollUpdateNotification(dragDetails: _?) when m.pixels > m.maxScrollExtent:
        _pullTo((m.pixels - m.maxScrollExtent) * 2);
      // Back up: unwinds (and disarms) as the finger returns.
      case ScrollUpdateNotification(dragDetails: _?):
        if (_pulled > 0) _pullTo(0);
      case ScrollEndNotification():
        _release();
      default:
    }
    return false;
  }

  void _pullTo(double pulled) {
    _pulled = pulled;
    _settle.stop();
    _pull.value = (pulled / StudioFinale.threshold).clamp(0.0, 1.0);
    final armed = pulled >= StudioFinale.threshold;
    // A tick as it arms; none as it disarms.
    if (armed && !_armed) HapticFeedback.selectionClick();
    _armed = armed;
  }

  void _release() {
    _pulled = 0;
    _fromEnd = false;
    if (_armed) {
      _armed = false;
      _play(_scrollContext);
      return;
    }
    if (_pull.value == 0 || _playing) return;
    _settleFrom = _pull.value;
    _settle.forward(from: 0);
  }

  void _play(BuildContext? scrollContext) {
    HapticFeedback.mediumImpact();
    final position = scrollContext == null ? null : Scrollable.maybeOf(scrollContext)?.position;
    // Where the wound-up mark is on screen now (risen, turned, grown): the
    // finale carries on from exactly there.
    final box = _markKey.currentContext?.findRenderObject() as RenderBox?;
    Rect? origin;
    if (box != null && box.hasSize && box.attached) {
      final center = box.localToGlobal(box.size.center(Offset.zero));
      final side = box.size.shortestSide * (1 + _pull.value / 2);
      origin = Rect.fromCenter(center: center, width: side, height: side);
    }
    _playing = true;
    Navigator.of(context, rootNavigator: true)
        .push(
          PageRouteBuilder<void>(
            opaque: false,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => _Finale(
              origin: origin,
              onCovered: () {
                if (mounted && position != null && position.hasPixels) position.jumpTo(position.minScrollExtent);
                _pull.value = 0;
                _pulled = 0;
              },
            ),
          ),
        )
        .whenComplete(() => _playing = false);
  }

  @override
  Widget build(BuildContext context) => _FinaleScope(
    pull: _pull,
    markKey: _markKey,
    child: NotificationListener<ScrollNotification>(onNotification: _onScroll, child: widget.child),
  );
}

/// The finale, a see-through route over the whole app. In (ms): the page
/// draws over the app (0–650); the mark carries on from where the pull left
/// it to the middle, springing a quarter turn into its own pose (0–950),
/// and settles into a slow orbit; "made with care by" rises in (1300), the
/// wordmark (1450), its full stop lands last (2150, a tick), then, a few
/// seconds on, a quiet "tap to go back to the money app" with a finger
/// pressing ([_TapHint], 5000). It waits there, orbiting, for a tap or Back: then the
/// signature fades, the list underneath is back at its top ([onCovered])
/// and the page lifts away. Reduced motion: the still signature, and a tap
/// closes it at once.
class _Finale extends StatefulWidget {
  const _Finale({required this.origin, required this.onCovered});

  /// Where the sign-off's mark is on screen; null: it grows from the middle.
  final Rect? origin;
  final VoidCallback onCovered;

  @override
  State<_Finale> createState() => _FinaleState();
}

class _FinaleState extends State<_Finale> with TickerProviderStateMixin {
  static const _introMs = 5700.0, _stopMs = 2150.0, _orbitFrom = 950.0, _hintFrom = 5000.0;

  /// One slow turn of the settled mark: calmer than the loader's.
  static const _orbitTurn = Duration(milliseconds: 7200);

  late final _intro = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _introMs.round()),
  )..addListener(_cues);
  late final _orbit = AnimationController(vsync: this, duration: _orbitTurn);
  late final _exit = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) Navigator.of(context).pop();
    });
  var _still = false;
  var _started = false;
  var _ticked = false;
  var _leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _still = Motion.of(context, Motion.orbit) == Motion.instant;
    if (_still) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  double get _ms => _intro.value * _introMs;

  void _cues() {
    if (!_ticked && _ms >= _stopMs) {
      _ticked = true;
      HapticFeedback.selectionClick();
    }
    if (!_orbit.isAnimating && _ms >= _orbitFrom) _orbit.repeat();
  }

  /// A tap or Back: open the app again.
  void _open() {
    if (_leaving) return;
    _leaving = true;
    widget.onCovered();
    if (_still) {
      Navigator.of(context).pop();
      return;
    }
    _intro.stop();
    _exit.forward();
  }

  @override
  void dispose() {
    _intro.dispose();
    _orbit.dispose();
    _exit.dispose();
    super.dispose();
  }

  /// [a]..[b] ms of the intro as 0..1 through [curve].
  double _span(double a, double b, [Curve curve = Curves.linear]) =>
      _still ? 1 : curve.transform(((_ms - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _open();
      },
      child: Semantics(
        button: true,
        label: 'Made with care by things in theory. Tap to go back to the money app',
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _open,
            child: AnimatedBuilder(
              animation: Listenable.merge([_intro, _orbit, _exit]),
              builder: (context, _) {
                // The overlay's own box (the preview draws the app in a
                // phone frame, smaller than the window): sizes and the
                // mark's start in its coordinates.
                final box = context.findRenderObject() as RenderBox?;
                final laidOut = box != null && box.hasSize;
                final screen = laidOut ? box.size : MediaQuery.sizeOf(context);
                final at = laidOut ? box.localToGlobal(Offset.zero) : Offset.zero;
                final cover = _span(0, 650, Motion.enter);
                // Out: the signature goes first, then the page, so they
                // never cross the app coming back underneath.
                final gone = Motion.exit.transform((_exit.value / 0.45).clamp(0.0, 1.0));
                final lift = Motion.exit.transform(_exit.value);
                final fly = _span(0, 950, Motion.enter);
                final turn = _span(0, 1050, Motion.spring);
                final orbit = _orbit.isAnimating || _orbit.value > 0 ? 2 * math.pi * _orbit.value : 0.0;
                final center = Offset(screen.width / 2, screen.height * 0.36);
                final to = Rect.fromCenter(center: center, width: 120, height: 120);
                final from = widget.origin?.shift(-at) ?? Rect.fromCenter(center: center, width: 0, height: 0);
                final mark = Rect.lerp(from, to, fly)!;
                Widget rise(double at, Widget child) {
                  final p = _span(at, at + 550, Motion.enter);
                  return Opacity(
                    opacity: p,
                    child: Transform.translate(offset: Offset(0, 14 * (1 - p)), child: child),
                  );
                }

                return Stack(
                  children: [
                    Positioned.fill(
                      child: Opacity(
                        opacity: 1 - lift,
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 16 * cover, sigmaY: 16 * cover),
                          child: ColoredBox(color: c.background.withValues(alpha: cover)),
                        ),
                      ),
                    ),
                    Positioned.fromRect(
                      rect: mark,
                      child: Opacity(
                        opacity: 1 - gone,
                        child: Transform.rotate(
                          // On from the pull's quarter turn, springing into
                          // the logo's own pose; then the orbit.
                          angle: -(1 - turn) * math.pi / 2 + orbit,
                          child: CustomPaint(
                            painter: StudioMarkPainter(ink: c.text, accent: c.markAccent),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: Space.xl,
                      right: Space.xl,
                      top: to.bottom + Space.section * 1.5,
                      child: Opacity(
                        opacity: 1 - gone,
                        child: Transform.scale(
                          scale: 1 - 0.04 * gone,
                          child: Column(
                            children: [
                              rise(1300, const _MadeBy()),
                              const SizedBox(height: Space.xs),
                              rise(
                                1450,
                                StudioWordmark(
                                  size: 36,
                                  stopScale: Motion.spring.transform(_span(_stopMs, _stopMs + 450)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: Space.section * 3,
                      child: Opacity(
                        opacity: (1 - gone) * _span(_hintFrom, _hintFrom + 700, Motion.enter),
                        child: Transform.translate(
                          offset: Offset(0, 8 * (1 - _span(_hintFrom, _hintFrom + 700, Motion.enter))),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _TapHint(still: _still, ink: c.faint),
                              const SizedBox(height: Space.sm),
                              Text(
                                'tap to go back to the money app',
                                textAlign: TextAlign.center,
                                style: t.labelMedium?.copyWith(color: c.faint, letterSpacing: 0.4),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The finale's hint: a finger pressing, softly, again and again. It dips
/// and the ring at its fingertip spreads and fades, then it rests before
/// the next press. Still under reduced motion.
class _TapHint extends StatefulWidget {
  const _TapHint({required this.still, required this.ink});
  final bool still;
  final Color ink;

  @override
  State<_TapHint> createState() => _TapHintState();
}

class _TapHintState extends State<_TapHint> with SingleTickerProviderStateMixin {
  late final _press = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void initState() {
    super.initState();
    if (!widget.still) _press.repeat();
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const size = 30.0;
    return SizedBox(
      width: size * 2,
      height: size * 1.5,
      child: AnimatedBuilder(
        animation: _press,
        builder: (context, _) {
          final v = _press.value;
          // Down over 0–0.18, up by 0.36, resting after.
          final down = v < 0.18
              ? Motion.enter.transform(v / 0.18)
              : 1 - Motion.exit.transform(((v - 0.18) / 0.18).clamp(0.0, 1.0));
          // The ring starts as the finger touches and spreads for a while.
          final ring = Motion.enter.transform(((v - 0.14) / 0.5).clamp(0.0, 1.0));
          final ringOn = v >= 0.14 && ring < 1;
          // Where the fingertip is in the hand icon.
          const tip = Offset(size, size * 0.42);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              if (ringOn)
                Positioned(
                  left: tip.dx - 6 - 12 * ring,
                  top: tip.dy - 6 - 12 * ring,
                  child: Container(
                    width: 12 + 24 * ring,
                    height: 12 + 24 * ring,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: widget.ink.withValues(alpha: 0.7 * (1 - ring)), width: 1.2),
                    ),
                  ),
                ),
              Positioned(
                left: size / 2,
                top: 2 + 3 * down,
                child: Transform.scale(
                  scale: 1 - 0.08 * down,
                  child: Icon(Icons.touch_app_outlined, size: size, color: widget.ink),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
