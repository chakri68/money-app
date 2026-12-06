import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';

import 'theme.dart';

/// Privacy mode (spec §7): when on, every [Amount] is blurred.
class PrivacyMode extends InheritedNotifier<ValueNotifier<bool>> {
  const PrivacyMode({super.key, required ValueNotifier<bool> super.notifier, required super.child});

  static ValueNotifier<bool>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PrivacyMode>()?.notifier;
}

/// An amount inside a sentence ("₹200 of ₹660 paid back", "of ₹3,906"):
/// whole rupees unless there are paise, as reminders write it. In privacy
/// mode it is masked ("₹•••"): an [Amount] blurs, words around it stay.
String inlineAmount(BuildContext context, int minor) => (PrivacyMode.of(context)?.value ?? false)
    ? '₹•••'
    : formatInr(minor.abs()).replaceFirst(RegExp(r'\.00$'), '');

/// Incoming money: [AppColors.positive], never the accent.
Color creditColor(BuildContext context) => AppColors.of(context).positive;

/// An amount in paise, with tabular figures unless [style] sets its own
/// `fontFeatures` ([heroAmountStyle]). Credits get "+" and
/// [creditColor].
class Amount extends StatelessWidget {
  const Amount(
    this.minor, {
    super.key,
    this.credit = false,
    this.style,
    this.signed = false,
    this.compact = false,
    this.paiseIfAny = false,
  });
  final int minor;
  final bool credit;
  final bool signed;

  /// Drops paise ("₹42,310").
  final bool compact;

  /// Paise only when there are any ("₹649", "₹124.92"): an exact figure
  /// that is usually whole (a subscription's price, its monthly cost).
  final bool paiseIfAny;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final hidden = PrivacyMode.of(context)?.value ?? false;
    var text = formatInr(minor.abs());
    if (compact) text = text.replaceFirst(RegExp(r'\.\d\d$'), '');
    if (paiseIfAny) text = text.replaceFirst(RegExp(r'\.00$'), '');
    if (signed) text = '${credit ? '+' : '−'}$text';
    final base = style ?? DefaultTextStyle.of(context).style;
    final w = Text(
      text,
      // Tabular figures unless the style chose its own (the hero's
      // proportional figures).
      style: base.copyWith(
        fontFeatures: (base.fontFeatures?.isNotEmpty ?? false) ? base.fontFeatures : tabularFigures,
        color: credit ? creditColor(context) : null,
      ),
    );
    if (!hidden) return w;
    return Semantics(
      label: 'Amount hidden',
      child: ExcludeSemantics(
        child: ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7), child: w),
      ),
    );
  }
}
