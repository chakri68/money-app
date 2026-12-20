import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/motion.dart';
import 'package:money_app/app/share.dart';
import 'package:money_app/app/studio.dart';
import 'package:money_app/app/theme.dart';

/// The studio's signature (decisions.md, UI): the breathing loader and
/// Settings' footer that opens the studio's site.
void main() {
  Future<void> pump(WidgetTester t, Widget child, {bool reduceMotion = false}) => t.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );

  StudioMarkPainter painter(WidgetTester t) => t
      .widget<CustomPaint>(find.descendant(of: find.byType(BreatheIndicator), matching: find.byType(CustomPaint)))
      .painter! as StudioMarkPainter;

  testWidgets('the loader breathes: apart and back once a breath', (t) async {
    await pump(t, const BreatheIndicator());
    expect(painter(t).spread, 0);
    await t.pump(Motion.breathe ~/ 2);
    expect(painter(t).spread, closeTo(1, 0.01));
    await t.pump(Motion.breathe ~/ 2);
    expect(painter(t).spread, closeTo(0, 0.01));
    expect(t.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('still at rest under reduced motion', (t) async {
    await pump(t, const BreatheIndicator(), reduceMotion: true);
    await t.pump(Motion.breathe ~/ 2);
    expect(painter(t).spread, 0);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the footer opens the studio site, and says when it cannot', (t) async {
    final opener = MemoryTextSharer();
    await pump(t, StudioFooter(opener: opener));
    expect(find.text('things in theory'), findsOneWidget);
    expect(find.text(studioSite), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('studio-footer')));
    await t.pump();
    expect(opener.studioSiteOpened, 1);

    await pump(t, const StudioFooter(opener: _NoBrowser()));
    await t.tap(find.byKey(const ValueKey('studio-footer')));
    await t.pump();
    expect(find.text('No browser to open $studioSite'), findsOneWidget);
  });
}

class _NoBrowser implements StudioSiteOpener {
  const _NoBrowser();
  @override
  Future<void> openStudioSite() async => throw const ShareUnavailable();
}
