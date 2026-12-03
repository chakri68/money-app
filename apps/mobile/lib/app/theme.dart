import 'package:material_ui/material_ui.dart';

/// Design tokens (2026-12-03 restyle): solid surfaces with hairline borders,
/// one emerald accent, a muted red for "over", greys for charts and a small
/// muted category set. Light and dark follow the system. Feature code takes
/// colours from here ([AppColors.of], the [ColorScheme]), never literals.

/// Colours that the [ColorScheme] has no good slot for, per brightness.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.card,
    required this.raised,
    required this.border,
    required this.text,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.negative,
    required this.negativeSoft,
    required this.attention,
    required this.chart,
    required this.chrome,
  });

  /// The page behind everything.
  final Color background;

  /// A card, one step off [background].
  final Color card;

  /// A tile inside a card (a message, a candidate) or a sheet's group.
  final Color raised;

  /// The 1 px hairline around cards and between rows.
  final Color border;
  final Color text;

  /// Labels and secondary text.
  final Color muted;

  /// Placeholders, future days on a chart.
  final Color faint;

  /// Emerald: selected tab, primary buttons, income, chart highlight.
  final Color accent;
  final Color onAccent;

  /// The accent as a tint behind an icon or a selected pill.
  final Color accentSoft;

  /// "Over by", spend up: a muted red.
  final Color negative;
  final Color negativeSoft;

  /// Things to check (amber).
  final Color attention;

  /// Chart bars that are not highlighted.
  final Color chart;

  /// Fill of frosted chrome (tab bar, scrolled top bar, sheets): mostly opaque.
  final Color chrome;

  static const dark = AppColors(
    background: Color(0xFF0B0C0E),
    card: Color(0xFF17191C),
    raised: Color(0xFF202327),
    border: Color(0xFF272A2F),
    text: Color(0xFFF2F3F5),
    muted: Color(0xFF9BA1A8),
    faint: Color(0xFF4A4F56),
    accent: Color(0xFF2BD47D),
    onAccent: Color(0xFF03150B),
    accentSoft: Color(0x262BD47D),
    negative: Color(0xFFE57B72),
    negativeSoft: Color(0x24E57B72),
    attention: Color(0xFFE3AE57),
    chart: Color(0xFF41464D),
    chrome: Color(0xD91A1C20),
  );

  static const light = AppColors(
    background: Color(0xFFF4F5F7),
    card: Color(0xFFFFFFFF),
    raised: Color(0xFFF4F5F7),
    border: Color(0xFFE3E5E9),
    text: Color(0xFF111315),
    muted: Color(0xFF656B73),
    faint: Color(0xFFC3C7CD),
    accent: Color(0xFF0E9F5A),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0x1F0E9F5A),
    negative: Color(0xFFC4473D),
    negativeSoft: Color(0x1FC4473D),
    attention: Color(0xFFB7791F),
    chart: Color(0xFFD9DCE1),
    chrome: Color(0xE0FFFFFF),
  );

  static AppColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppColors>() ?? (theme.brightness == Brightness.dark ? dark : light);
  }

  /// [color] as a soft tint (behind a category icon).
  Color tint(Color color) => color.withValues(alpha: identical(this, dark) ? 0.18 : 0.14);

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < 0.5 || other == null ? this : other;
}

/// Category colours: a small muted set, readable on both themes. Used for
/// category dots, bar segments and icon tints only.
abstract final class CategoryColors {
  static const food = Color(0xFFD9975B);
  static const groceries = Color(0xFF6FB07A);
  static const transport = Color(0xFF6E95C9);
  static const shopping = Color(0xFFC57F9E);
  static const bills = Color(0xFF5FA4B5);
  static const subscriptions = Color(0xFF9585C6);
  static const investments = Color(0xFF4FAF94);
  static const transfers = Color(0xFF8D949C);
  static const income = Color(0xFF3DBA78);
  static const other = Color(0xFF8D949C);
}

/// Spacing steps (logical px).
abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const section = 28.0;

  /// Side margin of every page.
  static const page = 16.0;
}

/// Corner radii.
abstract final class Radii {
  static const card = 24.0;
  static const tile = 16.0;
  static const sheet = 28.0;
  static const pill = 999.0;
}

/// A page's list padding: the side margin, clear of what floats on top (the
/// status bar, a top bar) and below (the tab bar), as the scaffold reports.
EdgeInsets pagePadding(BuildContext context, {double top = Space.sm}) {
  final insets = MediaQuery.paddingOf(context);
  return EdgeInsets.fromLTRB(Space.page, insets.top + top, Space.page, insets.bottom + Space.xxl);
}

/// Tabular figures so amounts line up.
const tabularFigures = [FontFeature.tabularFigures()];

/// The big number on Overview and in a transaction's sheet.
TextStyle heroAmountStyle(BuildContext context, {double size = 44}) => Theme.of(context).textTheme.displaySmall!
    .copyWith(
      fontSize: size,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.2,
      height: 1.05,
      fontFeatures: tabularFigures,
    );

/// A filter chip's label: selected chips are an inverted pill (the text
/// colour), so the accent stays for the tab bar, buttons and income.
TextStyle chipLabelStyle(BuildContext context, {required bool selected}) {
  final c = AppColors.of(context);
  return Theme.of(context).textTheme.labelLarge!
      .copyWith(color: selected ? c.background : c.text, fontWeight: selected ? FontWeight.w600 : FontWeight.w500);
}

/// A small muted label over a figure ("Spent this month").
TextStyle labelStyle(BuildContext context) =>
    Theme.of(context).textTheme.labelLarge!
        .copyWith(color: AppColors.of(context).muted, fontWeight: FontWeight.w500, letterSpacing: 0.1);

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final c = dark ? AppColors.dark : AppColors.light;
  final scheme = ColorScheme.fromSeed(seedColor: c.accent, brightness: brightness).copyWith(
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.accentSoft,
    onPrimaryContainer: c.accent,
    secondary: c.muted,
    onSecondary: c.background,
    secondaryContainer: c.raised,
    onSecondaryContainer: c.text,
    tertiary: c.attention,
    error: c.negative,
    onError: c.onAccent,
    surface: c.background,
    onSurface: c.text,
    onSurfaceVariant: c.muted,
    surfaceContainerLowest: c.background,
    surfaceContainerLow: c.card,
    surfaceContainer: c.card,
    surfaceContainerHigh: c.raised,
    surfaceContainerHighest: c.raised,
    surfaceTint: Colors.transparent,
    outline: c.faint,
    outlineVariant: c.border,
  );
  final base = Typography.material2021(platform: TargetPlatform.android).englishLike;
  final text = base
      .copyWith(
        headlineMedium: base.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.6),
        headlineSmall: base.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
        titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
        titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        titleSmall: base.titleSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0),
        labelLarge: base.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      )
      .apply(bodyColor: c.text, displayColor: c.text);
  const pill = StadiumBorder();
  final hairline = BorderSide(color: c.border);
  const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    extensions: [c],
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    textTheme: text,
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card), side: hairline),
    ),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: c.background,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: pill,
        padding: buttonPadding,
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        textStyle: text.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pill,
        padding: buttonPadding,
        foregroundColor: c.text,
        side: BorderSide(color: c.faint.withValues(alpha: dark ? 0.9 : 0.8)),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: pill, foregroundColor: c.accent, textStyle: text.labelLarge),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: c.text)),
    chipTheme: ChipThemeData(
      shape: pill,
      // Selected: an inverted pill (text colour), so the accent stays for
      // the tab bar, buttons and income.
      side: WidgetStateBorderSide.resolveWith(
        (s) => s.contains(WidgetState.selected) ? BorderSide(color: c.text) : hairline,
      ),
      backgroundColor: c.card,
      selectedColor: c.text,
      labelStyle: text.labelLarge?.copyWith(color: c.text, fontWeight: FontWeight.w500),
      secondaryLabelStyle: text.labelLarge?.copyWith(color: c.background),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      hintStyle: text.bodyLarge?.copyWith(color: c.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.pill), borderSide: hairline),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.pill), borderSide: hairline),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.pill),
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.muted,
      subtitleTextStyle: text.bodySmall?.copyWith(color: c.muted),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.transparent, elevation: 0),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? c.raised : c.text,
      contentTextStyle: text.bodyMedium?.copyWith(color: dark ? c.text : c.background),
      actionTextColor: c.accent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.tile)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.border),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onAccent : c.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.raised),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.faint),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.muted),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : null),
      checkColor: WidgetStatePropertyAll(c.onAccent),
    ),
    expansionTileTheme: const ExpansionTileThemeData(shape: Border(), collapsedShape: Border()),
  );
}
