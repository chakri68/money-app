import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/theme.dart';

/// WCAG 2 contrast of every text-on-surface pairing the tokens define, in
/// both themes (guide §4): 4.5:1 for text, 3:1 for non-text ([AppColors.faint]
/// placeholders and outlines). Translucent fills are composited over the
/// surfaces they sit on. Adjust the tokens, never a screen, to pass.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

void main() {
  for (final c in [AppColors.light, AppColors.dark]) {
    final name = c.brightness.name;
    final surfaces = {'background': c.background, 'card': c.card, 'raised': c.raised};
    final chromes = {'chrome': Color.alphaBlend(c.chrome, c.background), 'sheet': Color.alphaBlend(c.sheet, c.background)};

    void atLeast(double min, String fg, Color f, String bg, Color b) {
      expect(contrast(f, b), greaterThanOrEqualTo(min), reason: '$name: $fg on $bg is ${contrast(f, b).toStringAsFixed(2)}');
    }

    test('$name: text and muted text on every surface and on chrome', () {
      for (final s in {...surfaces, ...chromes}.entries) {
        atLeast(4.5, 'text', c.text, s.key, s.value);
        atLeast(4.5, 'muted', c.muted, s.key, s.value);
      }
    });

    test('$name: status colours (negative, positive, attention, accent) on every surface', () {
      for (final s in surfaces.entries) {
        atLeast(4.5, 'negative', c.negative, s.key, s.value);
        atLeast(4.5, 'positive', c.positive, s.key, s.value);
        atLeast(4.5, 'attention', c.attention, s.key, s.value);
        // The accent is text in places (a text button, "Review").
        atLeast(4.5, 'accent', c.accent, s.key, s.value);
      }
    });

    test('$name: text on the filled surfaces', () {
      atLeast(4.5, 'onAccent', c.onAccent, 'accent', c.accent);
      atLeast(4.5, 'onBrand', c.onBrand, 'brand', c.brand);
      atLeast(4.5, 'onBrandMuted', c.onBrandMuted, 'brand', c.brand);
      atLeast(4.5, 'onBrandAlert', c.onBrandAlert, 'brandAlert', c.brandAlert);
      // The alert chip stands out from the pear card it sits on.
      atLeast(3, 'brandAlert', c.brandAlert, 'brand', c.brand);
      atLeast(4.5, 'onIntelligence', c.onIntelligence, 'intelligence', c.intelligence);
      // The receipt viewer's chrome over its scrim (T19).
      atLeast(4.5, 'onScrim', c.onScrim, 'scrim', c.scrim);
      atLeast(4.5, 'onScrimMuted', c.onScrimMuted, 'scrim', c.scrim);
    });

    test('$name: text on the soft tints, over a card and over chrome', () {
      for (final under in {'card': c.card, 'chrome': chromes['chrome']!}.entries) {
        atLeast(4.5, 'onAccentSoft', c.onAccentSoft, 'accentSoft/${under.key}', Color.alphaBlend(c.accentSoft, under.value));
        atLeast(
          4.5,
          'onNegativeSoft',
          c.onNegativeSoft,
          'negativeSoft/${under.key}',
          Color.alphaBlend(c.negativeSoft, under.value),
        );
      }
    });

    test('$name: faint (placeholders, outlines, the sheet handle) reaches 3:1', () {
      for (final s in surfaces.entries) {
        atLeast(3, 'faint', c.faint, s.key, s.value);
      }
    });

    test('$name: the snackbar (inverted in light) and its action', () {
      final theme = buildTheme(c.brightness).snackBarTheme;
      atLeast(4.5, 'snackbar text', theme.contentTextStyle!.color!, 'snackbar', theme.backgroundColor!);
      atLeast(4.5, 'snackbar action', theme.actionTextColor!, 'snackbar', theme.backgroundColor!);
    });
  }

  for (final b in Brightness.values) {
    final c = b == Brightness.dark ? AppColors.dark : AppColors.light;
    final scheme = buildTheme(b).colorScheme;

    test('${b.name}: the colour scheme\'s on-colours (error, secondary)', () {
      expect(contrast(scheme.onError, scheme.error), greaterThanOrEqualTo(4.5));
      expect(contrast(scheme.onSecondary, scheme.secondary), greaterThanOrEqualTo(4.5));
    });

    test('${b.name}: text on the field highlights (Fix reading), over a card and a raised tile', () {
      for (final colour in [c.accent, CategoryColors.food, CategoryColors.transport, CategoryColors.subscriptions]) {
        for (final under in [c.card, c.raised]) {
          final bg = Color.alphaBlend(c.highlight(colour), under);
          expect(contrast(c.text, bg), greaterThanOrEqualTo(4.5), reason: '$colour');
        }
      }
    });

    test('${b.name}: a space\'s cover (group header): text, muted and the status colours 4.5:1, its hue 3:1', () {
      for (var id = 0; id < CategoryColors.covers.length; id++) {
        final hue = CategoryColors.cover(id, b);
        final fill = c.coverFill(hue);
        for (final (name, fg) in [
          ('text', c.text),
          ('muted', c.muted),
          ('positive', c.positive),
          ('attention', c.attention),
        ]) {
          expect(contrast(fg, fill), greaterThanOrEqualTo(4.5), reason: '${b.name}: $name on cover $id');
        }
        // The pill in the header: the net's tint over the cover.
        for (final status in [c.positive, c.muted]) {
          expect(
            contrast(c.text, Color.alphaBlend(c.tint(status), fill)),
            greaterThanOrEqualTo(4.5),
            reason: '${b.name}: text on a status pill on cover $id',
          );
        }
        // The cover badge's icon on its tint, and the hue on the cover.
        expect(contrast(hue, Color.alphaBlend(c.tint(hue), c.card)), greaterThanOrEqualTo(3), reason: '${b.name}: badge $id');
        expect(contrast(hue, fill), greaterThanOrEqualTo(3), reason: '${b.name}: hue on cover $id');
      }
    });
  }

  test('pear is never text on paper: the light accent is forest, not the brand', () {
    expect(AppColors.light.accent, isNot(AppColors.light.brand));
    expect(contrast(AppColors.light.brand, AppColors.light.background), lessThan(3));
  });
}
