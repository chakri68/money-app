import 'package:material_ui/material_ui.dart';

import '../../app/controls.dart';
import '../../app/motion.dart';
import '../../app/prefs.dart';
import '../../app/snapshot.dart' show Category;
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../activity/txn_row.dart' show CategoryBadge;

/// What Money is, in four slides, before a new install's setup (tester
/// feedback 2026-12-22, the owner's draft): spending from bank SMS; it all
/// stays on the phone; splits and trips; the optional on-phone AI. Skip on
/// every slide; Next, then Get started. Each picture is drawn from the
/// app's own badges and colours. The SMS disclosure stays where it is, on
/// setup's first step right before the permission prompt (Play policy):
/// this only says what the app is.
class IntroCarousel extends StatefulWidget {
  const IntroCarousel({super.key, required this.onDone, this.doneLabel = 'Get started'});

  /// Skip or Get started.
  final VoidCallback onDone;

  /// The last slide's button: "Get started" before setup, "Done" over an
  /// app already set up ([showIntroOnce]).
  final String doneLabel;

  @override
  State<IntroCarousel> createState() => _IntroCarouselState();
}

/// A slide: its picture, title and line.
typedef _Slide = (Widget, String, String);

const List<_Slide> _slides = [
  (
    _SmsPicture(),
    'Your spending, from your bank SMS',
    'Once you allow SMS access, payments show up as your bank, card and wallet messages arrive.',
  ),
  (
    _PhonePicture(),
    'Everything stays on your phone',
    'The app has no internet access, so nothing is uploaded.',
  ),
  (_SplitPicture(), 'Split bills and track trips', 'Share a payment with friends and see who owes what.'),
  (
    _ModelPicture(),
    'An optional AI model',
    "It runs on your phone and reads bank messages the app doesn't recognise yet. You can add it later.",
  ),
];

class _IntroCarouselState extends State<IntroCarousel> {
  final _pages = PageController();
  var _at = 0;

  bool get _last => _at == _slides.length - 1;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _goTo(int i) {
    final d = Motion.of(context, Motion.emphasis);
    if (d == Duration.zero) {
      _pages.jumpToPage(i);
    } else {
      _pages.animateToPage(i, duration: d, curve: Motion.move);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return PopScope(
      // Back goes a slide back; from the first, out as usual.
      canPop: _at == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goTo(_at - 1);
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const AppMark(size: Sizes.avatarMedium),
                    const SizedBox(width: Space.sm),
                    const Expanded(child: Align(alignment: Alignment.centerLeft, child: Wordmark(size: 20))),
                    TextButton(
                      key: const ValueKey('intro-skip'),
                      style: TextButton.styleFrom(
                        foregroundColor: c.text,
                        minimumSize: const Size(Sizes.minButtonWidth, Sizes.target),
                      ),
                      onPressed: widget.onDone,
                      child: const Text('Skip'),
                    ),
                  ],
                ),
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => setState(() => _at = i),
                    children: [
                      for (final (i, (picture, title, line)) in _slides.indexed)
                        _SlideView(
                          key: ValueKey('intro-slide-$i'),
                          picture: picture,
                          title: title,
                          line: line,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.md),
                Semantics(
                  label: 'Slide ${_at + 1} of ${_slides.length}',
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _slides.length; i++)
                          AnimatedContainer(
                            duration: Motion.of(context, Motion.fast),
                            curve: Motion.move,
                            width: i == _at ? Space.xl : Space.sm,
                            height: Space.sm,
                            margin: const EdgeInsets.symmetric(horizontal: Space.xs),
                            decoration: BoxDecoration(
                              color: i == _at ? c.accent : c.chart,
                              borderRadius: BorderRadius.circular(Radii.pill),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.xl),
                FilledButton(
                  key: const ValueKey('intro-next'),
                  onPressed: _last ? widget.onDone : () => _goTo(_at + 1),
                  child: Text(_last ? widget.doneLabel : 'Next'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One slide: the picture in the space left over, the title and the line
/// under it; all of it scrolls at large text.
class _SlideView extends StatelessWidget {
  const _SlideView({super.key, required this.picture, required this.title, required this.line});
  final Widget picture;
  final String title;
  final String line;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  height: (box.maxHeight * 0.5).clamp(160.0, 260.0),
                  child: Center(child: FittedBox(child: picture)),
                ),
              ),
              const SizedBox(height: Space.xxl),
              Text(title, style: t.headlineMedium, textAlign: TextAlign.center),
              const SizedBox(height: Space.md),
              Text(line, style: t.bodyLarge?.copyWith(color: c.muted), textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

/// A grey bar standing in for a line of text.
class _Bar extends StatelessWidget {
  const _Bar(this.width);
  final double width;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: Space.sm,
    decoration: BoxDecoration(color: AppColors.of(context).chart, borderRadius: BorderRadius.circular(Radii.pill)),
  );
}

/// A bank message turning into a payment: a message bubble, an arrow, a
/// payment row with its category badge and amount.
class _SmsPicture extends StatelessWidget {
  const _SmsPicture();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: 260,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(Radii.row),
                  topRight: Radius.circular(Radii.row),
                  bottomRight: Radius.circular(Radii.row),
                  bottomLeft: Radius.circular(Space.xs),
                ),
              ),
              child: Row(
                children: [
                  IconDisc(Icons.sms_outlined, color: c.muted, size: Sizes.discSmall),
                  const SizedBox(width: Space.md),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [_Bar(150), SizedBox(height: Space.sm), _Bar(110), SizedBox(height: Space.sm), _Bar(70)],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Icon(Icons.arrow_downward, color: c.accent),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
              decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(Radii.row)),
              child: Row(
                children: [
                  CategoryBadge(Category.food, size: Sizes.avatar),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(Category.food.label, style: t.titleSmall),
                        const SizedBox(height: Space.xs),
                        const _Bar(60),
                      ],
                    ),
                  ),
                  Text('₹240', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A phone with a lock on it, and the cloud crossed out beside it.
class _PhonePicture extends StatelessWidget {
  const _PhonePicture();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      width: 240,
      height: 220,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 120,
            height: 210,
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(Radii.card),
              border: Border.all(color: c.border, width: 3),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconDisc(Icons.lock_outline, color: c.positive, size: 64),
                const SizedBox(height: Space.lg),
                const _Bar(64),
                const SizedBox(height: Space.sm),
                const _Bar(44),
              ],
            ),
          ),
          Positioned(right: 0, top: Space.lg, child: IconDisc(Icons.cloud_off_outlined, color: c.muted, size: 56)),
        ],
      ),
    );
  }
}

/// A trip's badge over three friends and their equal shares.
class _SplitPicture extends StatelessWidget {
  const _SplitPicture();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return MediaQuery.withNoTextScaling(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CoverBadge(hue: c.accent, icon: Icons.flight_takeoff, size: 72),
          const SizedBox(height: Space.xl),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, name) in const ['Asha', 'Ravi', 'Meera'].indexed) ...[
                if (i > 0) const SizedBox(width: Space.lg),
                Column(
                  children: [
                    PersonAvatar(name, color: i == 0 ? c.accent : c.positive, size: 56),
                    const SizedBox(height: Space.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
                      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(Radii.pill)),
                      child: Text('₹400', style: t.labelLarge),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// The model's mark, with a message and a receipt it reads, on the phone.
class _ModelPicture extends StatelessWidget {
  const _ModelPicture();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: 240,
        height: 220,
        child: Stack(
          alignment: Alignment.center,
          children: [
            const IntelligenceMark(size: 96),
            Positioned(left: Space.lg, top: Space.lg, child: IconDisc(Icons.sms_outlined, color: c.intelligence, size: 52)),
            Positioned(
              right: Space.lg,
              top: Space.xxl,
              child: IconDisc(Icons.receipt_long_outlined, color: c.intelligence, size: 52),
            ),
            Positioned(
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.tight),
                decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(Radii.pill)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.phone_android, size: Sizes.iconSmall, color: c.muted),
                    const SizedBox(width: Space.xs),
                    Text('On this phone', style: t.labelLarge),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The intro, once per install, over an app set up before it existed
/// (owner, 2026-12-24): a new install sees it before setup
/// ([Prefs.introSeen]), so this shows nothing there. Seen when it opens, so
/// a closed app never shows it twice. Never throws.
Future<void> showIntroOnce(BuildContext context, Prefs prefs) async {
  try {
    if (await prefs.read(Prefs.introSeen)) return;
    await prefs.write(Prefs.introSeen, true);
  } on Object catch (e) {
    debugPrint('Intro state unknown: ${e.runtimeType}');
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (page) => IntroCarousel(doneLabel: 'Done', onDone: () => Navigator.of(page).pop()),
    ),
  );
}
