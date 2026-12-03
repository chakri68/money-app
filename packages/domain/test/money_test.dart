import 'package:money_domain/money_domain.dart';
import 'package:test/test.dart';

void main() {
  group('Money', () {
    test('parses Indian-grouped decimals exactly', () {
      expect(Money.parse('1,23,456.7', 'INR').minor, 12345670);
      expect(Money.parse('250', 'INR').minor, 25000);
      expect(Money.parse('0.05', 'INR').minor, 5);
      expect(Money.parse('-10.50', 'INR').minor, -1050);
    });

    test('rejects more than two decimals and junk', () {
      expect(() => Money.parse('1.234', 'INR'), throwsFormatException);
      expect(() => Money.parse('1e3', 'INR'), throwsFormatException);
      expect(() => Money.parse('', 'INR'), throwsFormatException);
    });

    test('rejects amounts too long to be real (never wraps around)', () {
      expect(Money.parse('9999999999999.99', 'INR').minor, 999999999999999);
      expect(Money.parse('0009,999,999,999,999', 'INR').minor, 999999999999900);
      final outOfRange = throwsA(isA<AmountOutOfRange>());
      expect(() => Money.parse('99999999999999', 'INR'), outOfRange);
      expect(() => Money.parse('99999999999999999', 'INR'), outOfRange, reason: 'would wrap');
      expect(() => Money.parse('99999999999999999999', 'INR'), outOfRange);
      expect(() => Money.parse('100000000000000000000.0', 'INR'), outOfRange);
    });

    test('never mixes currencies', () {
      expect(() => Money.inr(100) + Money(100, 'USD'),
          throwsA(isA<CurrencyMismatch>()));
    });

    test('rejects out-of-range amounts', () {
      expect(() => Money.inr(maxAbsMinor + 1),
          throwsA(isA<AmountOutOfRange>()));
    });
  });

  group('formatInr', () {
    test('uses lakh/crore grouping', () {
      expect(formatInr(99), '₹0.99');
      expect(formatInr(100000), '₹1,000.00');
      expect(formatInr(12345678), '₹1,23,456.78');
      expect(formatInr(1234567890), '₹1,23,45,678.90');
      expect(formatInr(-12345678), '-₹1,23,456.78');
    });
  });
}
