import 'package:material_ui/material_ui.dart';

/// Provisional concept colours from the v0.2 spec. Not approved; the design
/// pass (spec §6) replaces these with contrast-tested semantic tokens.
abstract final class Palette {
  static const paper = Color(0xFFF6F5F0);
  static const ink = Color(0xFF151815);
  static const sage = Color(0xFFB5D3A7);
  static const amber = Color(0xFFE4B783);
  static const lavender = Color(0xFFADA5D4);
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: Palette.sage,
    brightness: brightness,
    surface: dark ? Palette.ink : Palette.paper,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    // Tabular figures so amounts line up in lists.
    textTheme: Typography.material2021(platform: TargetPlatform.android)
        .englishLike
        .apply(
          bodyColor: scheme.onSurface,
          displayColor: scheme.onSurface,
        ),
  );
}

const tabularFigures = [FontFeature.tabularFigures()];
