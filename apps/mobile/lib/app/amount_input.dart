import 'package:flutter/services.dart' show TextEditingValue, TextInputFormatter, TextSelection;

/// A typed or pasted rupee amount ("1000", "199.5", "₹1,000.50",
/// "INR500", "₹1,180/-" pasted): "₹", "Rs"/"INR" (glued or not), a
/// trailing "/-", spaces and grouping commas are dropped, "." stays the
/// decimal point, at most two paise digits and nine rupee digits. An edit
/// that would not be such an amount (a second ".", letters, three paise
/// digits) is refused whole, so the field keeps what it had rather than a
/// truncated number.
class RupeesInputFormatter extends TextInputFormatter {
  const RupeesInputFormatter();

  static final _valid = RegExp(r'^\d{0,9}(\.\d{0,2})?$');

  /// [text] without "₹", "Rs", "INR", spaces and commas.
  static String clean(String text) => text
      .replaceAll(RegExp(r'/-\s*$'), '')
      .replaceAll(RegExp(r'(?:₹|Rs\.?|INR|[\s,])', caseSensitive: false), '');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final cleaned = clean(newValue.text);
    if (!_valid.hasMatch(cleaned)) return oldValue;
    if (cleaned == newValue.text) return newValue;
    // The caret keeps its place among the characters kept.
    final end = newValue.selection.end.clamp(0, newValue.text.length);
    final before = clean(newValue.text.substring(0, end)).length;
    return TextEditingValue(text: cleaned, selection: TextSelection.collapsed(offset: before));
  }
}

/// Typed rupees ("199", "199.5", "199.99", "₹1,000") in paise; null when
/// empty or not an amount.
int? paiseOf(String text) {
  final m = RegExp(r'^(\d+)?(?:\.(\d{0,2}))?$').firstMatch(RupeesInputFormatter.clean(text.trim()));
  if (m == null || (m.group(1) == null && (m.group(2) ?? '').isEmpty)) return null;
  final rupees = int.parse(m.group(1) ?? '0');
  final paise = int.parse((m.group(2) ?? '').padRight(2, '0'));
  return rupees * 100 + paise;
}

/// [minor] paise as typed rupees: "200", or "199.99" when there are paise;
/// empty for null.
String rupeesText(int? minor) {
  if (minor == null) return '';
  final paise = minor % 100;
  return paise == 0 ? '${minor ~/ 100}' : '${minor ~/ 100}.${paise.toString().padLeft(2, '0')}';
}
