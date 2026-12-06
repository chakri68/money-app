// UI-3b fix wave: large text on small phones with the real fonts (the test
// font's square glyphs exaggerate overflow; these measure what a phone
// draws). Sample data only.
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/review_actions.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/review/review_page.dart';
import 'package:money_app/features/setup/first_run_page.dart';
import 'package:money_app/features/splits/group_page.dart';
import 'package:money_app/preview/sample_setup.dart';
import 'package:money_app/preview/sample_source.dart';

/// A small phone: [width]×[height] dp with a 24 dp status bar and a 48 dp
/// navigation bar.
void smallPhone(WidgetTester t, {double width = 360, double height = 640}) {
  t.view.physicalSize = Size(width * 3, height * 3);
  t.view.devicePixelRatio = 3;
  t.view.padding = const FakeViewPadding(top: 24 * 3, bottom: 48 * 3);
  t.view.viewPadding = const FakeViewPadding(top: 24 * 3, bottom: 48 * 3);
  addTearDown(t.view.reset);
}

Widget app(Widget home, {double scale = 2, Brightness brightness = Brightness.light}) => MaterialApp(
  theme: buildTheme(brightness),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: home,
);

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      (AppFonts.display, 'assets/fonts/manrope/Manrope-Variable.ttf'),
      (AppFonts.body, 'assets/fonts/geist/Geist-Variable.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final (w, h) in [(360.0, 640.0), (320.0, 640.0), (360.0, 740.0)]) {
    testWidgets('first run at 2× on ${w.toInt()}×${h.toInt()}: no overflow, the main button and Not now on screen', (
      t,
    ) async {
      smallPhone(t, width: w, height: h);
      await t.pumpWidget(
        app(
          FirstRunPage(
            actions: SampleSetup(pause: Duration.zero),
            onDone: () {},
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final visibleBottom = h - 48;
      for (final label in ['Allow SMS access', 'Not now']) {
        final r = t.getRect(find.text(label));
        expect(r.top, greaterThan(24), reason: label);
        expect(r.bottom, lessThanOrEqualTo(visibleBottom), reason: '$label ends at ${r.bottom}');
      }
      // The brand and the step's text scroll with the card instead.
      await t.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getRect(find.text('Allow SMS access')).bottom, lessThanOrEqualTo(visibleBottom));
    });
  }

  for (final w in [320.0, 360.0]) {
    testWidgets('the group header at 2× on ${w.toInt()} dp: the net pill wraps, nothing overflows', (t) async {
      smallPhone(t, width: w);
      final source = SampleMoneySource();
      final money = MoneyModel(source);
      await money.refresh();
      final g = money.snapshot!.groups.first;
      await t.pumpWidget(app(GroupPage(money: money, groups: source.groups, groupId: g.id)));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.textContaining("You're owed", findRichText: true), findsOneWidget);
    });
  }

  testWidgets('a Review card at 2×: the buttons stack full width, the same height, no word broken', (t) async {
    smallPhone(t);
    const item = ReviewItem(
      id: 'sms:1',
      kind: ReviewKind.check,
      title: 'Payee unclear',
      detail: 'A card payment named only by a code.',
      amountMinor: 30000,
    );
    await t.pumpWidget(
      app(
        Scaffold(
          body: ReviewPage(items: const [item], actions: _NoActions()),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final a = t.getSize(find.widgetWithText(FilledButton, 'Not a payment'));
    final b = t.getSize(find.widgetWithText(FilledButton, "It's a payment"));
    expect(a.height, b.height);
    expect(a.height, greaterThanOrEqualTo(48));
    // One over the other, each the card's width, the primary on top.
    expect(a.width, b.width);
    expect(
      t.getTopLeft(find.widgetWithText(FilledButton, "It's a payment")).dy,
      lessThan(t.getTopLeft(find.widgetWithText(FilledButton, 'Not a payment')).dy),
    );
  });
}

class _NoActions implements ReviewActions {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
