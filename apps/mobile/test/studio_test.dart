import 'dart:math' as math;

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

  double angle(WidgetTester t) {
    final m = t
        .widget<Transform>(find.descendant(of: find.byType(StudioLoader), matching: find.byType(Transform)))
        .transform;
    return math.atan2(m.entry(1, 0), m.entry(0, 0));
  }

  testWidgets('the loader orbits: the mark turns as one, a turn per Motion.orbit', (t) async {
    await pump(t, const StudioLoader());
    expect(angle(t), closeTo(0, 1e-6));
    await t.pump(Motion.orbit ~/ 4);
    expect(angle(t), closeTo(math.pi / 2, 0.01));
    await t.pump(Motion.orbit * 3 ~/ 4);
    expect(angle(t), closeTo(0, 0.01));
    expect(t.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('still, in its own pose, under reduced motion', (t) async {
    await pump(t, const StudioLoader(), reduceMotion: true);
    await t.pump(Motion.orbit ~/ 4);
    expect(angle(t), closeTo(0, 1e-6));
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the footer opens the studio site, and says when it cannot', (t) async {
    final opener = MemoryTextSharer();
    await pump(t, StudioFooter(opener: opener));
    expect(find.byType(StudioWordmark), findsOneWidget);
    expect(find.text(studioSite), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('studio-footer')));
    await t.pump();
    expect(opener.studioSiteOpened, 1);

    await pump(t, const StudioFooter(opener: _NoBrowser()));
    await t.tap(find.byKey(const ValueKey('studio-footer')));
    await t.pump();
    expect(find.text('No browser to open $studioSite'), findsOneWidget);
  });

  testWidgets('the wordmark is in the studio face; its full stop is the mark from 24 px', (t) async {
    await pump(t, const StudioWordmark(size: 28));
    final rich = t.widget<RichText>(find.descendant(of: find.byType(StudioWordmark), matching: find.byType(RichText)));
    expect(rich.text.toStringDeep(), contains('family: ${AppFonts.studio}'));
    expect(find.byType(StudioMark), findsOneWidget);
    await pump(t, const StudioWordmark(size: 18));
    expect(find.byType(StudioMark), findsNothing);
    expect(find.bySemanticsLabel('things in theory'), findsOneWidget);
  });

  testWidgets("Overview's sign-off: the mark turns on a tap; the wordmark opens the site", (t) async {
    final opener = MemoryTextSharer();
    await pump(t, SingleChildScrollView(child: StudioSignOff(opener: opener)));
    double turns() => t.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns;
    expect(turns(), 0);
    await t.tap(find.byKey(const ValueKey('studio-mark')));
    await t.pumpAndSettle();
    expect(turns(), -0.25);
    expect(opener.studioSiteOpened, 0);
    await t.tap(find.byKey(const ValueKey('studio-footer')));
    await t.pump();
    expect(opener.studioSiteOpened, 1);
  });

  group('the finale (pull past the end of Overview)', () {
    Widget page() => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: StudioFinale(
          child: ListView(
            children: [
              for (var i = 0; i < 30; i++) SizedBox(height: 80, child: Text('row $i')),
              const StudioSignOff(),
            ],
          ),
        ),
      ),
    );
    // The finale's own wordmark (the sign-off's is smaller).
    final finale = find.byWidgetPredicate((w) => w is StudioWordmark && w.size == 36);

    Future<void> toEnd(WidgetTester t) async {
      await t.pumpWidget(page());
      final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
      // The list is lazy: its end is known once the last child is laid out.
      for (var i = 0; i < 3; i++) {
        pos.jumpTo(pos.maxScrollExtent);
        await t.pumpAndSettle();
      }
    }

    Future<void> pull(WidgetTester t, {double by = 360, bool back = false}) async {
      final gesture = await t.startGesture(t.getCenter(find.byType(ListView)));
      for (var moved = 0.0; moved < by; moved += 30) {
        await gesture.moveBy(const Offset(0, -30));
        await t.pump(const Duration(milliseconds: 16));
      }
      if (back) {
        for (var moved = 0.0; moved < by; moved += 30) {
          await gesture.moveBy(const Offset(0, 30));
          await t.pump(const Duration(milliseconds: 16));
        }
      }
      await gesture.up();
    }

    /// From the end: far enough past it to arm the finale (and let go).
    Future<TestGesture> armed(WidgetTester t, {bool release = true}) async {
      final gesture = await t.startGesture(t.getCenter(find.byType(ListView)));
      for (var moved = 0.0; moved < StudioFinale.threshold + 90; moved += 30) {
        await gesture.moveBy(const Offset(0, -30));
        await t.pump(const Duration(milliseconds: 16));
      }
      if (release) {
        await gesture.up();
        await t.pump(); // the finale's clock starts on its first frame
      }
      return gesture;
    }

    testWidgets('never by accident: a swipe that runs into the end, or a pull taken back', (t) async {
      await t.pumpWidget(page());
      final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
      pos.jumpTo(pos.maxScrollExtent - 300);
      await t.pump();
      // One long swipe from above the end, well past it.
      await pull(t, by: 1200);
      await t.pump(const Duration(milliseconds: 2000));
      expect(finale, findsNothing);
      await t.pumpAndSettle();
      // From the end, armed, then slid back before letting go.
      await pull(t, by: StudioFinale.threshold + 90, back: true);
      await t.pump(const Duration(milliseconds: 2000));
      expect(finale, findsNothing);
    });

    testWidgets('a pull just short of the threshold springs back; nothing plays', (t) async {
      await toEnd(t);
      await pull(t, by: StudioFinale.threshold - 60);
      await t.pumpAndSettle();
      expect(finale, findsNothing);
      expect(find.text('row 29'), findsOneWidget);
    });

    testWidgets('it plays on release, not on crossing the threshold', (t) async {
      await toEnd(t);
      final gesture = await armed(t, release: false);
      await t.pump(const Duration(milliseconds: 1500));
      expect(finale, findsNothing);
      await gesture.up();
      await t.pump();
      await t.pump(const Duration(milliseconds: 2500));
      expect(finale, findsOneWidget);
    });

    testWidgets('it waits, orbiting, until a tap opens the app at its top', (t) async {
      await toEnd(t);
      await armed(t);
      await t.pump(const Duration(milliseconds: 3500));
      // The hint comes a few seconds after the signature, not with it.
      final hint = find.text('tap to go back to the money app');
      Opacity hintOpacity() => t.widget<Opacity>(find.ancestor(of: hint, matching: find.byType(Opacity)).first);
      expect(hintOpacity().opacity, 0);
      await t.pump(const Duration(milliseconds: 2500));
      expect(hintOpacity().opacity, greaterThan(0.9));
      expect(find.byIcon(Icons.touch_app_outlined), findsOneWidget);
      // Still there long after: it waits for the owner.
      await t.pump(const Duration(seconds: 10));
      expect(finale, findsOneWidget);
      expect(t.binding.hasScheduledFrame, isTrue); // the orbit
      await t.tapAt(const Offset(20, 20));
      await t.pump();
      expect(find.text('row 0'), findsOneWidget);
      await t.pumpAndSettle();
      expect(finale, findsNothing);
    });

    testWidgets('Back opens the app too, without leaving the page', (t) async {
      await toEnd(t);
      await armed(t);
      await t.pump(const Duration(milliseconds: 1000));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(finale, findsNothing);
      expect(find.text('row 0'), findsOneWidget);
    });
  });
}

class _NoBrowser implements StudioSiteOpener {
  const _NoBrowser();
  @override
  Future<void> openStudioSite() async => throw const ShareUnavailable();
}
