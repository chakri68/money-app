import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

int? paise(String s) => switch (parseAmountText(s)) {
      AmountOk(:final value) => value.minor,
      _ => null,
    };

DrCr? marker(String s) => switch (parseAmountText(s)) {
      AmountOk(:final value) => value.marker,
      _ => null,
    };

void main() {
  group('amounts', () {
    test('Indian and western digit grouping', () {
      expect(paise('1,23,456.78'), 12345678);
      expect(paise('12,34,56,789.00'), 123456789 * 100);
      expect(paise('123,456.78'), 12345678);
      expect(paise('1,234'), 123400);
      expect(paise('999.5'), 99950);
      expect(paise('250'), 25000);
    });

    test('bad grouping is not an amount (a European decimal comma is not guessed)', () {
      for (final s in ['1,2', '1,50', '12,3456.00', '1,,000', ',100']) {
        expect(parseAmountText(s), isA<AmountBad>(), reason: s);
      }
    });

    test('currency prefixes', () {
      for (final s in ['Rs 1,200.50', 'Rs.1,200.50', 'rs. 1200.50', 'INR 1,200.50', '₹1,200.50', '₹ 1,200.50']) {
        expect(paise(s), 120050, reason: s);
      }
    });

    test('Dr/Cr suffix, separate or attached, and a Dr/Cr prefix', () {
      expect(paise('1,200.00 Dr'), 120000);
      expect(marker('1,200.00 Dr'), DrCr.dr);
      expect(marker('1,200.00Cr'), DrCr.cr);
      expect(marker('1,200.00 CR.'), DrCr.cr);
      expect(marker('1,200.00 (Dr)'), DrCr.dr);
      expect(marker('Dr 1,200.00'), DrCr.dr);
      expect(marker('1,200.00'), isNull);
      final dr = (parseAmountText('500.00 Dr') as AmountOk).value;
      expect(dr.signedByMarker, -50000);
    });

    test('negatives: parentheses, leading and trailing minus', () {
      expect(paise('(1,200.00)'), -120000);
      expect(paise('-1,200.00'), -120000);
      expect(paise('1,200.00-'), -120000);
      expect(paise('-Rs. 50'), -5000);
      expect(paise('Rs. -50'), -5000);
    });

    test('blank, dash and zero', () {
      expect(parseAmountText(''), isA<AmountBlank>());
      expect(parseAmountText('  '), isA<AmountBlank>());
      expect(parseAmountText('-'), isA<AmountBlank>());
      expect(parseAmountText('--'), isA<AmountBlank>());
      expect(paise('0.00'), 0);
    });

    test('more than two decimals: zeros dropped, otherwise bad (never rounded)', () {
      expect(paise('12.500'), 1250);
      expect(parseAmountText('12.505'), isA<AmountBad>());
      expect(parseAmountText('abc'), isA<AmountBad>());
      expect(parseAmountText('12 34'), isA<AmountBad>());
    });

    test('out of range is bad', () {
      expect(parseAmountText('99999999999999999.00'), isA<AmountBad>());
    });

    test('spreadsheet numbers: exact in paise or an error', () {
      expect(amountFromNumber(1234.5), 123450);
      expect(amountFromNumber(0.1 + 0.2), 30); // 0.30000000000000004
      expect(amountFromNumber(1999.99), 199999);
      expect(amountFromNumber(12), 1200);
      expect(amountFromNumber(12.345), isNull);
      expect(amountFromNumber(double.nan), isNull);
      expect(amountFromNumber(double.infinity), isNull);
      expect(amountFromNumber(1e20), isNull);
      expect(readAmount(const NumberCell(-45.5)), isA<AmountOk>());
      expect(readAmount(const NumberCell(1.001)), isA<AmountBad>());
    });

    test('Dr/Cr column words', () {
      for (final s in ['Dr', 'DR.', 'debit', 'D', 'W', 'Withdrawal']) {
        expect(parseDrCr(s), DrCr.dr, reason: s);
      }
      for (final s in ['Cr', 'CR.', 'Credit', 'C', 'Deposit']) {
        expect(parseDrCr(s), DrCr.cr, reason: s);
      }
      expect(parseDrCr('x'), isNull);
      expect(parseDrCr(''), isNull);
    });
  });

  group('dates', () {
    const d = Day(2026, 11, 5);
    test('every written shape, with and without a time', () {
      for (final s in [
        '05/11/26',
        '05/11/2026',
        '05-11-2026',
        '05.11.2026',
        '5/11/2026',
        '05-Nov-2026',
        '05 Nov 26',
        '05-NOV-26',
        '5 November 2026',
        '05/Nov/2026',
        'Nov 05, 2026',
        '2026-11-05',
        '2026/11/05',
        '05/11/2026 10:15',
        '05/11/2026 10:15:30',
        '05/11/2026 10:15 AM',
        '05-Nov-2026 09:00 pm',
        '2026-11-05T10:15:30',
      ]) {
        expect(parseDateText(s), d, reason: s);
      }
    });

    test('month first when asked', () {
      expect(parseDateText('11/05/2026', order: DateOrder.monthFirst), d);
      // Month names and ISO dates read the same in either order.
      expect(parseDateText('05-Nov-2026', order: DateOrder.monthFirst), d);
      expect(parseDateText('2026-11-05', order: DateOrder.monthFirst), d);
    });

    test('not dates', () {
      for (final s in ['31/02/2026', '00/11/2026', '05/13/2026', '05-Foo-2026', 'Total', '', '123456', '05/11', '1/1/1']) {
        expect(parseDateText(s), isNull, reason: s);
      }
    });

    test('two-digit years are 2000 + YY', () {
      expect(parseDateText('01/01/99'), const Day(2099, 1, 1));
      expect(parseDateText('01 Jan 00'), const Day(2000, 1, 1));
    });

    test('column order from all cells: day over 12 first, month over 12 second, else the default', () {
      List<Cell> cells(List<String> s) => [for (final x in s) TextCell(x)];
      expect(dateOrderOf(cells(['01/02/2026', '13/02/2026'])), DateOrder.dayFirst);
      expect(dateOrderOf(cells(['01/02/2026', '02/13/2026'])), DateOrder.monthFirst);
      expect(dateOrderOf(cells(['01/02/2026', '02/03/2026'])), DateOrder.dayFirst);
      expect(dateOrderOf(cells(['01/02/2026', '02/03/2026']), fallback: DateOrder.monthFirst), DateOrder.monthFirst);
      expect(dateOrderOf(cells(['13/02/2026', '02/13/2026'])), isNull);
      expect(dateOrderOf(cells(['Total', '', '05-Nov-2026'])), DateOrder.dayFirst);
    });

    test('Excel serials, 1900 system with its leap-year bug', () {
      expect(dayFromSerial(1), const Day(1900, 1, 1));
      expect(dayFromSerial(59), const Day(1900, 2, 28));
      expect(dayFromSerial(60), isNull); // 29 Feb 1900 never was
      expect(dayFromSerial(61), const Day(1900, 3, 1));
      expect(dayFromSerial(45658), const Day(2025, 1, 1));
      expect(dayFromSerial(46331.75), const Day(2026, 11, 5)); // a time of day is dropped
      expect(dayFromSerial(0), isNull);
      expect(dayFromSerial(-3), isNull);
      expect(dayFromSerial(double.nan), isNull);
    });

    test('Excel serials, 1904 system', () {
      expect(dayFromSerial(1, date1904: true), const Day(1904, 1, 2));
      expect(dayFromSerial(44869, date1904: true), const Day(2026, 11, 5));
      expect(readDate(const NumberCell(44869), date1904: true, serials: true), const Day(2026, 11, 5));
      expect(readDate(const NumberCell(44869), date1904: true), isNull); // only for a bare-serial column
    });

    test('a date cell is read as is', () {
      expect(readDate(const DateCell(2026, 11, 5)), d);
      expect(readDate(const DateCell(2026, 2, 30)), isNull);
    });

    test('local noon', () {
      expect(d.noon, DateTime(2026, 11, 5, 12));
      expect(d.iso, '2026-11-05');
    });
  });
}
