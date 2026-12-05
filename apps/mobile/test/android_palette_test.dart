import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/theme.dart';

/// The home-screen widget, tile and shortcut icons (Android resources, capture
/// build) use theme.dart's tokens: one palette, kept equal by this test.
void main() {
  const res = 'android/app/src/capture/res';

  Map<String, String> values(String file, String tag) {
    final text = File('$res/$file').readAsStringSync();
    return {
      for (final m in RegExp('<$tag name="([a-z_]+)">([^<]+)</$tag>').allMatches(text)) m[1]!: m[2]!.trim(),
    };
  }

  String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

  Map<String, Color> tokens(AppColors c) => {
    'money_card': c.card,
    'money_raised': c.raised,
    'money_border': c.border,
    'money_text': c.text,
    'money_muted': c.muted,
    'money_accent': c.accent,
    'money_on_accent': c.onAccent,
  };

  for (final (file, colors) in [('values/colors.xml', AppColors.light), ('values-night/colors.xml', AppColors.dark)]) {
    test('$file equals AppColors.${colors.brightness.name}', () {
      expect(values(file, 'color')..remove('shortcut_glyph'), {
        for (final e in tokens(colors).entries) e.key: hex(e.value),
      });
    });
  }

  test('launcher shortcut glyphs are forest in both themes (a white disc at night too)', () {
    expect(values('values/colors.xml', 'color')['shortcut_glyph'], hex(AppColors.light.accent));
    expect(values('values-night/colors.xml', 'color'), isNot(contains('shortcut_glyph')));
    for (final name in ['ic_quick_add', 'ic_quick_cash', 'ic_quick_review']) {
      final xml = File('$res/drawable/$name.xml').readAsStringSync();
      expect(xml, contains('@color/shortcut_glyph'), reason: name);
    }
  });

  test('launcher icon and splash colours equal AppColors', () {
    final text = File('android/app/src/main/res/values/colors.xml').readAsStringSync();
    final main = {
      for (final m in RegExp('<color name="([a-z_]+)">([^<]+)</color>').allMatches(text)) m[1]!: m[2]!.trim(),
    };
    expect(main, {
      // The m monogram: ink on electric pear, the same in both themes.
      'ic_launcher_background': hex(AppColors.dark.brand),
      'ic_launcher_mark': hex(AppColors.dark.onBrand),
      'splash_background_light': hex(AppColors.light.background),
      'splash_background_dark': hex(AppColors.dark.background),
    });
  });

  test('the brand colours are the same in both themes (one launcher icon)', () {
    expect(AppColors.light.brand, AppColors.dark.brand);
    expect(AppColors.light.onBrand, AppColors.dark.onBrand);
  });

  test('dimens equal Space and Radii', () {
    final dimens = values('values/dimens.xml', 'dimen');
    expect({for (final e in dimens.entries) if (!e.key.startsWith('money_widget_')) e.key: e.value}, {
      'money_space_sm': '${Space.sm.toInt()}dp',
      'money_space_md': '${Space.md.toInt()}dp',
      'money_space_lg': '${Space.lg.toInt()}dp',
      'money_radius_card': '${Radii.card.toInt()}dp',
      'money_radius_tile': '${Radii.tile.toInt()}dp',
    });
  });

  test('the layout and drawables use those resources, never a colour literal', () {
    for (final dir in ['layout', 'drawable']) {
      for (final f in Directory('$res/$dir').listSync().whereType<File>()) {
        expect(f.readAsStringSync(), isNot(contains(RegExp(r'"#[0-9A-Fa-f]{3,8}"'))), reason: f.path);
        if (dir == 'layout') {
          // Sizes from dimens.xml too (0dp is a weight, not a size).
          expect(f.readAsStringSync(), isNot(contains(RegExp(r'"(?!0dp)\d+(dp|sp)"'))), reason: f.path);
        }
      }
    }
  });
}
