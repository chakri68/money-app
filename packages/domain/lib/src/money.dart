/// Integer minor-unit money. Never uses floating point.
library;

/// Upper bound on any single amount: ₹10 lakh crore in paise. Well inside
/// int64 and inside JS safe-integer range, so sums of many amounts stay safe.
const int maxAbsMinor = 1000000000000000; // 1e15

class CurrencyMismatch implements Exception {
  final String a, b;
  const CurrencyMismatch(this.a, this.b);
  @override
  String toString() => 'CurrencyMismatch($a, $b)';
}

class AmountOutOfRange implements Exception {
  final int minor;
  const AmountOutOfRange(this.minor);
  @override
  String toString() => 'AmountOutOfRange($minor)';
}

int checkedMinor(int minor) {
  if (minor > maxAbsMinor || minor < -maxAbsMinor) {
    throw AmountOutOfRange(minor);
  }
  return minor;
}

final class Money implements Comparable<Money> {
  final int minor;
  final String currency;

  Money(int minor, this.currency) : minor = checkedMinor(minor) {
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw ArgumentError.value(currency, 'currency', 'ISO 4217 code expected');
    }
  }

  factory Money.inr(int paise) => Money(paise, 'INR');

  /// Parses a decimal string like "1,23,456.7" or "250" into minor units
  /// (2 decimals). Rejects more than 2 fractional digits rather than rounding.
  /// Longest whole part [Money.parse] reads; longer is [AmountOutOfRange]
  /// (any 13-digit amount is within [maxAbsMinor]).
  static const maxWholeDigits = 13;

  factory Money.parse(String text, String currency) {
    final cleaned = text.replaceAll(',', '').trim();
    final m = RegExp(r'^(-)?(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
    if (m == null) throw FormatException('Not a money amount', text);
    // More digits than any amount allowed (and than paise fit in an int
    // without wrapping): out of range, like [maxAbsMinor].
    if (m.group(2)!.replaceFirst(RegExp('^0+(?=.)'), '').length > maxWholeDigits) {
      throw const AmountOutOfRange(maxAbsMinor + 1);
    }
    final whole = int.parse(m.group(2)!);
    final frac = (m.group(3) ?? '').padRight(2, '0');
    final minor = whole * 100 + int.parse(frac);
    return Money(m.group(1) == null ? minor : -minor, currency);
  }

  static Money zero(String currency) => Money(0, currency);

  void _same(Money o) {
    if (o.currency != currency) throw CurrencyMismatch(currency, o.currency);
  }

  Money operator +(Money o) {
    _same(o);
    return Money(minor + o.minor, currency);
  }

  Money operator -(Money o) {
    _same(o);
    return Money(minor - o.minor, currency);
  }

  Money operator -() => Money(-minor, currency);

  bool get isZero => minor == 0;
  bool get isNegative => minor < 0;

  @override
  int compareTo(Money o) {
    _same(o);
    return minor.compareTo(o.minor);
  }

  @override
  bool operator ==(Object o) =>
      o is Money && o.minor == minor && o.currency == currency;

  @override
  int get hashCode => Object.hash(minor, currency);

  @override
  String toString() => '$currency ${formatPlain(minor)}';
}

/// "-1234567.80" style, no grouping.
String formatPlain(int minor) {
  final neg = minor < 0;
  final abs = minor.abs();
  final s = '${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  return neg ? '-$s' : s;
}

/// Indian grouping: ₹12,34,567.80
String formatInr(int paise, {bool symbol = true}) {
  final neg = paise < 0;
  final abs = paise.abs();
  final rupees = (abs ~/ 100).toString();
  final paiseStr = (abs % 100).toString().padLeft(2, '0');
  String grouped;
  if (rupees.length <= 3) {
    grouped = rupees;
  } else {
    final last3 = rupees.substring(rupees.length - 3);
    var rest = rupees.substring(0, rupees.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  }
  return '${neg ? '-' : ''}${symbol ? '₹' : ''}$grouped.$paiseStr';
}
