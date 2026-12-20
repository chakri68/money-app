import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

/// Design tokens (UI-1, 2026-12-05; `docs/design/philosophy.md` §4–5): Warm
/// Paper (light) and Midnight Forest (dark). Solid surfaces without borders
/// (UI-3a: a card stands off by its fill), one action colour (forest in light, pear in dark), pear as the
/// brand surface, lavender for the model's suggestions, semantic positive /
/// negative / attention, and an organic category set. Type is Manrope
/// (display, headings, titles) over Geist (body, labels), both bundled
/// (SIL OFL). Light and dark follow the system. Feature code takes colours
/// from here ([AppColors.of], the [ColorScheme]), never literals. Every
/// text-on-surface pairing is checked by `test/contrast_test.dart`.

/// Colours that the [ColorScheme] has no good slot for, per brightness.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.brightness,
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
    required this.onAccentSoft,
    required this.negative,
    required this.negativeSoft,
    required this.onNegativeSoft,
    required this.attention,
    required this.positive,
    required this.brand,
    required this.onBrand,
    required this.onBrandMuted,
    required this.brandAlert,
    required this.onBrandAlert,
    required this.intelligence,
    required this.onIntelligence,
    required this.chart,
    required this.markAccent,
    required this.chrome,
    required this.sheet,
    required this.shadow,
    required this.scrim,
    required this.onScrim,
    required this.onScrimMuted,
  });

  final Brightness brightness;

  /// The page behind everything.
  final Color background;

  /// A card, one step off [background].
  final Color card;

  /// A tile inside a card (a message, a candidate) or a sheet's group.
  final Color raised;

  /// The 1 px hairline between rows (cards have no border since UI-3a).
  final Color border;
  final Color text;

  /// Labels and secondary text.
  final Color muted;

  /// Placeholders, future days on a chart.
  final Color faint;

  /// The action colour: selected tab, primary buttons, chart highlight.
  /// Forest in light, pear in dark. Never for money coming in ([positive]).
  final Color accent;
  final Color onAccent;

  /// The accent as a tint behind an icon or a selected pill.
  final Color accentSoft;

  /// Small text and icons on [accentSoft] (the selected tab, a "down" chip):
  /// darker than [accent] in light mode so it stays AA there.
  final Color onAccentSoft;

  /// Over a budget, a negative net, spend up: a muted red.
  final Color negative;
  final Color negativeSoft;

  /// Small text on [negativeSoft].
  final Color onNegativeSoft;

  /// Things to check (amber).
  final Color attention;

  /// Money coming in (a credit, a refund, someone paying you back) and
  /// "done" states. Always with a sign or an icon too, never colour alone.
  final Color positive;

  /// Electric pear in both themes: the brand surface (the budget hero, the
  /// icon). A surface, never text on paper; text on it is [onBrand].
  final Color brand;
  final Color onBrand;

  /// Secondary text on [brand] ("Left to spend", "of ₹X").
  final Color onBrandMuted;

  /// A warning chip on [brand] ("Over budget"): solid, the same in both
  /// themes (the pear is), with [onBrandAlert] text.
  final Color brandAlert;
  final Color onBrandAlert;

  /// Lavender: the model's suggestions, Ask. A surface; text on it is
  /// [onIntelligence].
  final Color intelligence;
  final Color onIntelligence;

  /// Chart bars that are not highlighted.
  final Color chart;

  /// The second shape of the studio's mark (things in theory, `lib/app/studio.dart`),
  /// beside [text]: a sage, the studio's own accent in the app's organic tones.
  /// Decoration and the breathing loader only, never text.
  final Color markAccent;

  /// Fill of frosted chrome (tab bar, scrolled top bar): mostly opaque.
  final Color chrome;

  /// Fill of a bottom sheet: near opaque, so the page does not show through.
  final Color sheet;

  /// The soft shadow under floating chrome (the tab bar).
  final Color shadow;

  /// Behind a full-screen photo (the receipt viewer, T19): near black in
  /// both themes, so a photo reads as it is; [onScrim] for its chrome.
  final Color scrim;
  final Color onScrim;

  /// Secondary text over [scrim].
  final Color onScrimMuted;

  static const dark = AppColors(
    brightness: Brightness.dark,
    background: Color(0xFF151915),
    card: Color(0xFF202720),
    raised: Color(0xFF2A342B),
    border: Color(0xFF465247),
    text: Color(0xFFF6F4EC),
    muted: Color(0xFFAAB5A9),
    faint: Color(0xFF7A8679),
    accent: Color(0xFFDDF58A),
    onAccent: Color(0xFF202A20),
    accentSoft: Color(0x29DDF58A),
    onAccentSoft: Color(0xFFDDF58A),
    negative: Color(0xFFFFADA1),
    negativeSoft: Color(0x29FFADA1),
    onNegativeSoft: Color(0xFFFFADA1),
    attention: Color(0xFFF1C98D),
    positive: Color(0xFFB9D4AD),
    brand: Color(0xFFDDF58A),
    onBrand: Color(0xFF202A20),
    onBrandMuted: Color(0xFF3D4A3B),
    brandAlert: Color(0xFFA23B31),
    onBrandAlert: Color(0xFFFFFFFF),
    intelligence: Color(0xFFBDB1E1),
    onIntelligence: Color(0xFF202A20),
    chart: Color(0xFF364238),
    markAccent: Color(0xFFB5C9AE),
    chrome: Color(0xF5202720),
    sheet: Color(0xFC202720),
    shadow: Color(0x52000000),
    scrim: Color(0xFF0D100D),
    onScrim: Color(0xFFF6F4EC),
    onScrimMuted: Color(0xFFB9BDB3),
  );

  static const light = AppColors(
    brightness: Brightness.light,
    background: Color(0xFFF6F4EC),
    card: Color(0xFFFFFFFF),
    raised: Color(0xFFE9EBDD),
    border: Color(0xFFD5D9CC),
    text: Color(0xFF202A20),
    muted: Color(0xFF586254),
    faint: Color(0xFF7A8475),
    accent: Color(0xFF193C32),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0x1F193C32),
    onAccentSoft: Color(0xFF193C32),
    negative: Color(0xFFA23B31),
    negativeSoft: Color(0x1FA23B31),
    onNegativeSoft: Color(0xFF8A2F27),
    attention: Color(0xFF79501D),
    positive: Color(0xFF366640),
    brand: Color(0xFFDDF58A),
    onBrand: Color(0xFF202A20),
    onBrandMuted: Color(0xFF3D4A3B),
    brandAlert: Color(0xFFA23B31),
    onBrandAlert: Color(0xFFFFFFFF),
    intelligence: Color(0xFFBDB1E1),
    onIntelligence: Color(0xFF202A20),
    chart: Color(0xFFDDE1D0),
    markAccent: Color(0xFF8EA889),
    chrome: Color(0xF5FFFFFF),
    sheet: Color(0xFCFFFFFF),
    shadow: Color(0x24202A20),
    scrim: Color(0xFF0D100D),
    onScrim: Color(0xFFF6F4EC),
    onScrimMuted: Color(0xFFB9BDB3),
  );

  static AppColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppColors>() ?? (theme.brightness == Brightness.dark ? dark : light);
  }

  /// [color] as a soft tint (behind a category icon).
  Color tint(Color color) => color.withValues(alpha: brightness == Brightness.dark ? 0.18 : 0.14);

  /// [color] as a text highlight: stronger than [tint], so the span stands
  /// out on a card. 30% in dark, so light text on a pear highlight stays
  /// 4.5:1 (`test/contrast_test.dart`).
  Color highlight(Color color) => color.withValues(alpha: brightness == Brightness.dark ? 0.3 : 0.26);

  /// A space's cover (UI-3b: a group page's header) in [hue]
  /// ([CategoryColors.cover]): a light, opaque wash of it over [card], so
  /// text and muted text keep 4.5:1 on it and the hue itself 3:1
  /// (`test/contrast_test.dart`).
  Color coverFill(Color hue) => Color.alphaBlend(hue.withValues(alpha: brightness == Brightness.dark ? 0.18 : 0.16), card);

  /// Status and navigation bar icons readable on [background].
  SystemUiOverlayStyle get systemBars => brightness == Brightness.dark
      ? SystemUiOverlayStyle.light.copyWith(
          statusBarColor: const Color(0x00000000),
          systemNavigationBarColor: const Color(0x00000000),
        )
      : SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: const Color(0x00000000),
          systemNavigationBarColor: const Color(0x00000000),
        );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      background: l(background, other.background),
      card: l(card, other.card),
      raised: l(raised, other.raised),
      border: l(border, other.border),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      faint: l(faint, other.faint),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      accentSoft: l(accentSoft, other.accentSoft),
      onAccentSoft: l(onAccentSoft, other.onAccentSoft),
      negative: l(negative, other.negative),
      negativeSoft: l(negativeSoft, other.negativeSoft),
      onNegativeSoft: l(onNegativeSoft, other.onNegativeSoft),
      attention: l(attention, other.attention),
      positive: l(positive, other.positive),
      brand: l(brand, other.brand),
      onBrand: l(onBrand, other.onBrand),
      onBrandMuted: l(onBrandMuted, other.onBrandMuted),
      brandAlert: l(brandAlert, other.brandAlert),
      onBrandAlert: l(onBrandAlert, other.onBrandAlert),
      intelligence: l(intelligence, other.intelligence),
      onIntelligence: l(onIntelligence, other.onIntelligence),
      chart: l(chart, other.chart),
      markAccent: l(markAccent, other.markAccent),
      chrome: l(chrome, other.chrome),
      sheet: l(sheet, other.sheet),
      shadow: l(shadow, other.shadow),
      scrim: l(scrim, other.scrim),
      onScrim: l(onScrim, other.onScrim),
      onScrimMuted: l(onScrimMuted, other.onScrimMuted),
    );
  }
}

/// Category colours: an organic set (terracotta, khaki-pear, dusty blue,
/// rose, teal, violet, periwinkle, sage, grey-green), one hue per category and
/// stable across screens. Each has a deeper light-mode tone and a softer
/// dark-mode one (muted where a pastel would read as the brand pear or the
/// model's lavender), so its icon reaches 3:1 on its own tint in both themes
/// and categories stay apart (`test/category_colors_test.dart`). Used for
/// category dots, bar segments, icon tints and field highlights only.
abstract final class CategoryColors {
  static const food = Color(0xFFB5602F);
  static const foodDark = Color(0xFFE8A47C);
  static const groceries = Color(0xFF6B7A1E);
  // Groceries and subscriptions in dark: a muted khaki-pear and a dusty
  // violet, so neither reads as the brand/action pear or the model's
  // lavender (AppColors.brand, AppColors.intelligence).
  static const groceriesDark = Color(0xFFCFCB80);
  static const transport = Color(0xFF3F6E94);
  static const transportDark = Color(0xFF84BCDC);
  static const shopping = Color(0xFFA8506A);
  static const shoppingDark = Color(0xFFE3A9B8);
  static const bills = Color(0xFF2F7A6E);
  static const billsDark = Color(0xFF9FCFC4);
  static const subscriptions = Color(0xFF6E5BA8);
  static const subscriptionsDark = Color(0xFFA58FD0);
  static const investments = Color(0xFF4A5BB0);
  static const investmentsDark = Color(0xFF9C9FF0);
  static const transfers = Color(0xFF6B7468);
  static const transfersDark = Color(0xFFA3ABA6);

  /// Cash withdrawals (F4h): a deep sea-teal, apart from bills' green-teal
  /// and transport's steel blue.
  static const cash = Color(0xFF0F6F86);
  static const cashDark = Color(0xFF6FD6C6);

  /// Loans & EMIs: a deep plum (a dusty rose in dark), apart from
  /// shopping's rose, subscriptions' violet and the model's lavender.
  static const loans = Color(0xFF7A3E7A);
  static const loansDark = Color(0xFFC98AA0);

  /// Gifts: a berry (an orchid pink in dark), apart from shopping's rose,
  /// loans' plum and the negative red.
  static const gifts = Color(0xFFA0358F);
  static const giftsDark = Color(0xFFF0B8E0);

  /// Income: the [AppColors.positive] hues (forest-sage).
  static const income = Color(0xFF366640);
  static const incomeDark = Color(0xFFB9D4AD);
  static const other = Color(0xFF6B7468);
  static const otherDark = Color(0xFFA3ABA6);

  /// The colours an owner's own category can have (light, dark): each
  /// reaches 3:1 on its tint and stays off the action, brand, model and
  /// status colours (`test/category_colors_test.dart`).
  static const own = <(Color, Color)>[
    (Color(0xFF1F6F8B), Color(0xFF8CCBE0)),
    (Color(0xFF4B5563), Color(0xFFCBD5E1)),
    (Color(0xFF5B4BB0), Color(0xFF9C8FE8)),
    (Color(0xFF2E7D5B), Color(0xFF8ED6B3)),
    (Color(0xFFB0306A), Color(0xFFF2A2C6)),
    (Color(0xFF7C2D12), Color(0xFFFB923C)),
    (Color(0xFF7A4FA0), Color(0xFFD8B4FE)),
    (Color(0xFF86198F), Color(0xFFE879F9)),
  ];

  /// Cover hues for spaces (a group or trip, UI-3b): the category set
  /// without income (it reads as money coming in) and the greys, ordered so
  /// neighbouring ids get far-apart hues. Light tones, then dark tones.
  static const covers = [transport, food, bills, shopping, investments, groceries, subscriptions];
  static const coversDark = [
    transportDark,
    foodDark,
    billsDark,
    shoppingDark,
    investmentsDark,
    groceriesDark,
    subscriptionsDark,
  ];

  /// The cover hue of the space with [id] in [brightness]: the same for an
  /// id on every screen and every run (a plain modulo of the id, which is
  /// stable where a `hashCode` might not be).
  static Color cover(int id, Brightness brightness) {
    final hues = brightness == Brightness.dark ? coversDark : covers;
    return hues[id.abs() % hues.length];
  }
}

/// Spacing steps (logical px).
abstract final class Space {
  /// A hairline step: a label tight over its figure.
  static const xxs = 2.0;
  static const xs = 4.0;

  /// Between a small icon and its text, or a chip's vertical padding.
  static const tight = 6.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const section = 28.0;

  /// Side margin of every page.
  static const page = 16.0;
}

/// Fixed sizes of controls and marks (logical px).
abstract final class Sizes {
  /// A round icon action, drawn (its tap target is [target]).
  static const control = 44.0;

  /// The least tap target (guide §5).
  static const target = 48.0;

  /// A list row's avatar / category badge.
  static const avatar = 44.0;

  /// A small avatar in a row of people (a space's members).
  static const avatarSmall = 26.0;

  /// An avatar in a chip (a group's members).
  static const avatarTiny = 24.0;

  /// An avatar beside a two-line row (a group's balances).
  static const avatarMedium = 32.0;

  /// A round icon disc leading a card's row (a review item) and a smaller
  /// one (a payback row).
  static const disc = 40.0;
  static const discSmall = 36.0;

  /// Icons: beside a heading or in a row, and small (in a button, a meta row).
  static const icon = 20.0;
  static const iconSmall = 18.0;

  /// The least width of a pill button.
  static const minButtonWidth = 64.0;

  /// A small mark beside text (Ask's lavender disc) and the icon in it.
  static const mark = 26.0;
  static const markIcon = 14.0;

  /// Overview's daily bars.
  static const chart = 96.0;

  /// A sheet's drag handle.
  static const handleWidth = 36.0;
  static const handleHeight = 4.0;

  /// The category badge heading a sheet (a payment's).
  static const sheetBadge = 52.0;

  /// A receipt's thumbnail on a payment's sheet (T19): a portrait tile.
  static const receiptThumbWidth = 84.0;
  static const receiptThumbHeight = 108.0;

  /// A document page's shape (A4: 1 ∶ √2), before its picture is drawn.
  static const pageAspect = 1 / 1.414;

  /// How far a photo or page in a full-screen viewer zooms.
  static const maxZoom = 6.0;
}

/// Corner radii.
abstract final class Radii {
  static const card = 24.0;

  /// The Overview hero cards' sibling rows (the review nudge).
  static const row = 20.0;
  static const tile = 16.0;

  /// A 44 px row avatar (rounded square); scale with its size.
  static const avatar = 14.0;

  /// A daily spend bar's top corners.
  static const bar = 6.0;
  static const sheet = 28.0;
  static const pill = 999.0;
}

/// A page's list padding: the side margin, clear of what floats on top (the
/// status bar, a top bar) and below (the tab bar), as the scaffold reports,
/// and of the system bars and cutouts at the sides (landscape).
EdgeInsets pagePadding(BuildContext context, {double top = Space.sm}) {
  final insets = MediaQuery.paddingOf(context);
  return EdgeInsets.fromLTRB(
    insets.left + Space.page,
    insets.top + top,
    insets.right + Space.page,
    insets.bottom + Space.xxl,
  );
}

/// A list row's amount (Activity, Review): one size everywhere.
TextStyle rowAmountStyle(BuildContext context) => Theme.of(context).textTheme.titleSmall!.copyWith(fontSize: 16);

/// Tabular figures so amounts line up (both bundled fonts have `tnum`).
const tabularFigures = [FontFeature.tabularFigures()];

/// Proportional figures for a lone big figure (the hero): at display size a
/// tabular "1" leaves a visible hole ("₹23, 104"). Tabular figures are for
/// amounts that align in a column or tick while animating.
const proportionalFigures = [FontFeature.proportionalFigures()];

/// The big number on Overview and in a transaction's sheet: one figure on
/// its own, never in a column, so [proportionalFigures] (decisions.md, UI-1
/// fix wave). A count-up animation, if one comes, would use tabular figures
/// while it runs.
TextStyle heroAmountStyle(BuildContext context, {double size = 44}) => Theme.of(context).textTheme.displaySmall!
    .copyWith(
      fontSize: size,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.2,
      height: 1.05,
      fontFeatures: proportionalFigures,
    );

/// A section heading on a page ("Recent", "Upcoming"): Manrope 20/600.
TextStyle sectionHeadingStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge!.copyWith(fontSize: 20, height: 28 / 20, fontWeight: FontWeight.w600);

/// A sheet's title: Manrope 22/700.
TextStyle sheetTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge!.copyWith(fontSize: 22, height: 28 / 22, fontWeight: FontWeight.w700);

/// The `money.` wordmark: Manrope 800, lowercase with its period.
TextStyle wordmarkStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleLarge!.copyWith(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.5);

/// A small muted label over a figure ("Spent this month").
TextStyle labelStyle(BuildContext context) =>
    Theme.of(context).textTheme.labelLarge!
        .copyWith(color: AppColors.of(context).muted, fontWeight: FontWeight.w500, letterSpacing: 0.1);

/// The bundled font families (`pubspec.yaml`, `assets/fonts/`, SIL OFL).
abstract final class AppFonts {
  /// Display, headings, titles and the big figures.
  static const display = 'Manrope';

  /// Body text, labels, lists, forms.
  static const body = 'Geist';

  /// The studio's wordmark only ("things in theory", `lib/app/studio.dart`),
  /// 600 upright and italic. Never app text.
  static const studio = 'Cormorant Garamond';
}

/// The type scale (guide §5): Manrope for display / headline / title, Geist
/// for body and labels. Sizes / line heights from the guide where it names a
/// role: body 16/24 (bodyLarge, bodyMedium: the default text), list primary
/// 15/22 (titleSmall), secondary labels 13/18 (bodySmall, labelMedium),
/// caption 12/16 (labelSmall); headings stay on the Material 3 scale, which
/// already matches it. Both fonts are variable: the engine sets their `wght` axis from
/// [FontWeight], so a `copyWith(fontWeight: …)` renders that weight
/// (`test/fonts_test.dart`).
TextTheme appTextTheme(AppColors c) {
  final base = Typography.material2021(platform: TargetPlatform.android).englishLike;
  TextStyle? d(TextStyle? s, FontWeight w, [double? spacing]) =>
      s?.copyWith(fontFamily: AppFonts.display, fontWeight: w, letterSpacing: spacing ?? s.letterSpacing);
  TextStyle? b(TextStyle? s, FontWeight w, [double? spacing]) =>
      s?.copyWith(fontFamily: AppFonts.body, fontWeight: w, letterSpacing: spacing ?? s.letterSpacing);
  // A size and line height (logical px), as the guide's table gives them.
  TextStyle? sized(TextStyle? s, double size, double line) => s?.copyWith(fontSize: size, height: line / size);
  return base
      .copyWith(
        displayLarge: d(base.displayLarge, FontWeight.w700, -1.2),
        displayMedium: d(base.displayMedium, FontWeight.w700, -1),
        displaySmall: d(base.displaySmall, FontWeight.w700, -0.8),
        headlineLarge: d(base.headlineLarge, FontWeight.w700, -0.8),
        headlineMedium: d(base.headlineMedium, FontWeight.w700, -0.6),
        headlineSmall: d(base.headlineSmall, FontWeight.w700, -0.4),
        titleLarge: d(base.titleLarge, FontWeight.w700, -0.2),
        titleMedium: d(base.titleMedium, FontWeight.w600, 0),
        titleSmall: sized(d(base.titleSmall, FontWeight.w600, 0), 15, 22),
        bodyLarge: sized(b(base.bodyLarge, FontWeight.w400, 0), 16, 24),
        bodyMedium: sized(b(base.bodyMedium, FontWeight.w400, 0), 16, 24),
        bodySmall: sized(b(base.bodySmall, FontWeight.w400, 0), 13, 18),
        labelLarge: sized(b(base.labelLarge, FontWeight.w600, 0), 14, 20),
        labelMedium: sized(b(base.labelMedium, FontWeight.w500, 0), 13, 18),
        labelSmall: sized(b(base.labelSmall, FontWeight.w500, 0.1), 12, 16),
      )
      .apply(bodyColor: c.text, displayColor: c.text);
}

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
    // Text and icons use outline (Settings badges): readable, not faint.
    outline: c.muted,
    outlineVariant: c.border,
  );
  final text = appTextTheme(c);
  const pill = StadiumBorder();
  final hairline = BorderSide(color: c.border);
  const buttonPadding = EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md);
  // Every button is at least a tap target tall (guide §5).
  const buttonMinimum = Size(64, Sizes.target);
  final buttonText = text.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600);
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
      // No border (UI-3a): a card stands off the page by its fill alone.
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card)),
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
        minimumSize: buttonMinimum,
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        disabledBackgroundColor: c.raised,
        disabledForegroundColor: c.faint,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: pill,
        padding: buttonPadding,
        minimumSize: buttonMinimum,
        foregroundColor: c.text,
        side: BorderSide(color: c.faint.withValues(alpha: dark ? 0.9 : 0.8)),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: pill,
        foregroundColor: c.accent,
        textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: c.text)),
    chipTheme: ChipThemeData(
      shape: pill,
      // Selected: the action colour (forest in light, pear in dark), as in
      // the approved mockup's filters.
      // No outline (UI-3a): a chip stands off by its fill (card on the page,
      // raised in a card or on a sheet: `fillOn` in surfaces.dart).
      side: WidgetStateBorderSide.resolveWith(
        (s) => s.contains(WidgetState.selected) ? BorderSide(color: c.accent) : BorderSide.none,
      ),
      backgroundColor: c.card,
      selectedColor: c.accent,
      // Material 3 chips resolve the label colour by state.
      labelStyle: text.labelLarge?.copyWith(
        color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? c.onAccent : c.text),
        fontWeight: FontWeight.w500,
      ),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    ),
    // Like the chips: the selected segment is an action-colour pill
    // (Material's default, secondaryContainer = raised, is invisible on a
    // sheet).
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(pill),
        side: WidgetStateBorderSide.resolveWith(
          (s) => s.contains(WidgetState.selected) ? BorderSide(color: c.accent) : hairline,
        ),
        backgroundColor: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent,
        ),
        foregroundColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? c.onAccent : c.text),
        iconColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? c.onAccent : c.text),
        // Selected a step bolder, like the chips (dark text on a light pill
        // reads thinner).
        textStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelLarge?.copyWith(fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500),
        ),
      ),
    ),
    // Text fields (UI-3a): filled (card on the page, raised in a card or on
    // a sheet: `fillOn` in surfaces.dart), radius 16, no outline; an accent ring on focus.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      hintStyle: text.bodyLarge?.copyWith(color: c.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.tile), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.tile), borderSide: BorderSide.none),
      disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.tile), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.tile),
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.tile),
        borderSide: BorderSide(color: c.negative),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.tile),
        borderSide: BorderSide(color: c.negative, width: 1.5),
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
      // Pear on the ink snackbar in light (forest would vanish there).
      actionTextColor: dark ? c.accent : c.brand,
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
