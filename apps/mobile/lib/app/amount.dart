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

/// Credit green used for incoming money; readable on both themes.
Color creditColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFF9FD99A) : const Color(0xFF2E6B33);

/// An amount in paise, with tabular figures. Credits get "+" and green.
class Amount extends StatelessWidget {
  const Amount(this.minor, {super.key, this.credit = false, this.style, this.signed = false, this.compact = false});
  final int minor;
  final bool credit;
  final bool signed;

  /// Drops paise ("₹42,310").
  final bool compact;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final hidden = PrivacyMode.of(context)?.value ?? false;
    var text = formatInr(minor.abs());
    if (compact) text = text.replaceFirst(RegExp(r'\.\d\d$'), '');
    if (signed) text = '${credit ? '+' : '−'}$text';
    final base = style ?? DefaultTextStyle.of(context).style;
    final w = Text(
      text,
      style: base.copyWith(fontFeatures: tabularFigures, color: credit ? creditColor(context) : null),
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
