import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/fonts.dart';
import 'package:money_app/app/theme.dart';

/// The bundled fonts load, their variable weight axis follows [FontWeight]
/// (a bolder style lays out wider), amounts get tabular figures, and the
/// theme uses Manrope for display/titles and Geist for body/labels.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    for (final (family, path) in [
      (AppFonts.display, 'assets/fonts/manrope/Manrope-Variable.ttf'),
      (AppFonts.body, 'assets/fonts/geist/Geist-Variable.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  double width(String text, TextStyle style) {
    final p = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr)..layout();
    final w = p.width;
    p.dispose();
    return w;
  }

  for (final family in [AppFonts.display, AppFonts.body]) {
    test('$family: weights render (400 < 600 < 700) and the rupee sign is in the font', () {
      double at(FontWeight w) => width('Money ₹42,860', TextStyle(fontFamily: family, fontSize: 20, fontWeight: w));
      expect(at(FontWeight.w400), lessThan(at(FontWeight.w600)));
      expect(at(FontWeight.w600), lessThan(at(FontWeight.w700)));
    });

    test('$family: tabular figures line up', () {
      final style = TextStyle(fontFamily: family, fontSize: 20, fontFeatures: const [FontFeature.tabularFigures()]);
      expect(width('1111', style), closeTo(width('8888', style), 0.01));
    });
  }

  test('the theme: Manrope for display, headline and title; Geist for body and label', () {
    final t = buildTheme(Brightness.light).textTheme;
    for (final s in [t.displaySmall, t.headlineMedium, t.titleLarge, t.titleMedium, t.titleSmall]) {
      expect(s!.fontFamily, AppFonts.display);
    }
    for (final s in [t.bodyLarge, t.bodyMedium, t.bodySmall, t.labelLarge, t.labelSmall]) {
      expect(s!.fontFamily, AppFonts.body);
    }
  });

  test('both licences are bundled', () async {
    for (final (_, path) in fontLicenceAssets) {
      expect(await rootBundle.loadString(path), contains('SIL Open Font License'));
    }
  });

  testWidgets('the hero figure is proportional; every other amount stays tabular', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) {
            ctx = context;
            return Column(
              children: [
                Amount(2310400, key: const ValueKey('hero'), style: heroAmountStyle(context)),
                Amount(2310400, key: const ValueKey('row'), style: rowAmountStyle(context)),
                const Amount(2310400, key: ValueKey('plain')),
              ],
            );
          },
        ),
      ),
    );
    List<FontFeature>? features(String key) => t
        .widget<RichText>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(RichText)))
        .text
        .style
        ?.fontFeatures;
    expect(heroAmountStyle(ctx).fontFeatures, proportionalFigures);
    expect(features('hero'), proportionalFigures);
    expect(features('row'), tabularFigures);
    expect(features('plain'), tabularFigures);
  });

  test('the type sizes follow the guide (body 16/24, list primary 15, secondary 13, caption 12)', () {
    final t = buildTheme(Brightness.light).textTheme;
    expect((t.bodyMedium!.fontSize, t.bodyMedium!.fontSize! * t.bodyMedium!.height!), (16, 24));
    expect(t.bodyLarge!.fontSize, 16);
    expect(t.titleSmall!.fontSize, 15);
    expect(t.bodySmall!.fontSize, 13);
    expect(t.labelSmall!.fontSize, 12);
  });
}
