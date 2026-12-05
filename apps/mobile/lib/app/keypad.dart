import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart' show formatInr;

import 'theme.dart';

/// An amount typed on [AmountKeypad]: rupees, then at most two decimals
/// ("1250", "12.5"). Immutable; [key] gives the next one. Shared by the
/// add sheet and the budget sheet.
@immutable
class TypedAmount {
  const TypedAmount([this.text = '']);

  /// What [minor] paise looks like typed ("1250", "12.5"); empty for 0.
  factory TypedAmount.of(int minor) {
    if (minor <= 0) return const TypedAmount();
    final rupees = '${minor ~/ 100}';
    final paise = minor % 100;
    if (paise == 0) return TypedAmount(rupees);
    final p = paise.toString().padLeft(2, '0');
    return TypedAmount('$rupees.${p.endsWith('0') ? p[0] : p}');
  }

  /// The most digits before the decimal point (₹99,99,99,999).
  static const maxRupeeDigits = 9;

  final String text;

  bool get isEmpty => text.isEmpty;

  /// In paise (0 when nothing is typed).
  int get minor {
    if (text.isEmpty) return 0;
    final [whole, ...rest] = text.split('.');
    final frac = rest.isEmpty ? '' : rest.single;
    return (int.tryParse(whole.isEmpty ? '0' : whole) ?? 0) * 100 + int.parse(frac.padRight(2, '0'));
  }

  /// After the keypad key [k] (a digit, `.` or `back`).
  TypedAmount key(String k) {
    final dot = text.indexOf('.');
    switch (k) {
      case 'back':
        return text.isEmpty ? this : TypedAmount(text.substring(0, text.length - 1));
      case '.':
        return dot >= 0 ? this : TypedAmount(text.isEmpty ? '0.' : '$text.');
      default:
        if (dot >= 0 && text.length - dot > 2) return this;
        if (dot < 0 && text.length >= maxRupeeDigits) return this;
        return TypedAmount(text == '0' ? k : '$text$k');
    }
  }

  /// "₹1,250", "₹12.5" as typed ("₹0" when empty).
  String get shown {
    final dot = text.indexOf('.');
    final whole = dot < 0 ? text : text.substring(0, dot);
    final grouped = formatInr((int.tryParse(whole.isEmpty ? '0' : whole) ?? 0) * 100)
        .replaceFirst(RegExp(r'\.00$'), '');
    return dot < 0 ? grouped : '$grouped${text.substring(dot)}';
  }
}

/// Digits, a decimal point and backspace (keys `key-<k>`).
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({super.key, required this.onKey, this.decimals = true});
  final ValueChanged<String> onKey;

  /// Offer the decimal point (a budget is whole rupees: no point).
  final bool decimals;

  static const _keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', 'back'];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 2.4,
      mainAxisSpacing: Space.xs,
      crossAxisSpacing: Space.xs,
      children: [
        for (final k in _keys)
          if (k == '.' && !decimals)
            const SizedBox.shrink()
          else
            // No fill (UI-3a): big quiet keys, pressed ink only.
            Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(Radii.tile),
              child: InkWell(
                key: ValueKey('key-$k'),
                borderRadius: BorderRadius.circular(Radii.tile),
                onTap: () => onKey(k),
                child: Center(
                  child: k == 'back'
                      ? Icon(Icons.backspace_outlined, color: c.muted, semanticLabel: 'Delete digit')
                      : Text(
                          k,
                          style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600, fontFeatures: tabularFigures),
                        ),
                ),
              ),
            ),
      ],
    );
  }
}
