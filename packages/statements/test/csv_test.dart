import 'dart:convert';

import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

List<String> texts(List<Cell> row) => [for (final c in row) c.text];

void main() {
  group('encoding', () {
    test('UTF-8 with and without a BOM', () {
      expect(decodeStatementText([0xEF, 0xBB, 0xBF, ...utf8.encode('₹ a')]), '₹ a');
      expect(decodeStatementText(utf8.encode('₹ a')), '₹ a');
    });

    test('UTF-16 LE and BE with a BOM (Excel "Unicode text")', () {
      final le = [0xFF, 0xFE];
      final be = [0xFE, 0xFF];
      for (final u in 'Date\t₹'.codeUnits) {
        le.addAll([u & 0xFF, u >> 8]);
        be.addAll([u >> 8, u & 0xFF]);
      }
      expect(decodeStatementText(le), 'Date\t₹');
      expect(decodeStatementText(be), 'Date\t₹');
    });

    test('invalid UTF-8 is Windows-1252', () {
      // 0x80 is the euro sign, 0xE9 é, 0x93/0x94 curly quotes.
      expect(decodeStatementText([0x80, 0x20, 0xE9, 0x93, 0x61, 0x94]), '€ é“a”');
    });
  });

  group('delimiter', () {
    const rows = ['Date,Narration,Amount', '01/11/26,a,1', '02/11/26,b,2'];
    test('comma, semicolon, tab and pipe are sniffed', () {
      for (final d in [',', ';', '\t', '|']) {
        expect(sniffDelimiter(rows.map((r) => r.replaceAll(',', d)).join('\n')), d, reason: d);
      }
    });

    test('commas inside tab-separated narrations do not win', () {
      const tsv = 'Date\tNarration\tAmount\tBalance\n01/11/26\tTo A, B and C\t1.00\t9.00\n'
          '02/11/26\tX\t2.00\t7.00\n03/11/26\tY, Z\t3.00\t4.00';
      expect(sniffDelimiter(tsv), '\t');
    });

    test('a long preamble of one-cell lines still finds the table', () {
      final text = [for (var i = 0; i < 25; i++) 'Line $i', ...rows].join('\n');
      expect(sniffDelimiter(text.replaceAll(',', ';')), ';');
    });
  });

  group('RFC 4180', () {
    test('quotes, doubled quotes, delimiters and newlines inside quotes', () {
      final g = readCsv(utf8.encode('a,"b, c","say ""hi""","line 1\nline 2"\r\nx,y\n'));
      expect(texts(g.rows[0]), ['a', 'b, c', 'say "hi"', 'line 1\nline 2']);
      expect(texts(g.rows[1]), ['x', 'y']);
      expect(g.length, 2);
    });

    test('trailing empty columns are trimmed; blank lines stay', () {
      final g = readCsv(utf8.encode('a,b,,,\n\nc,,d,,\n'));
      expect(texts(g.rows[0]), ['a', 'b']);
      expect(g.rows[1], isEmpty);
      expect(texts(g.rows[2]), ['c', '', 'd']);
    });

    test('CR-only line ends and an unterminated quote do not throw', () {
      final g = readCsv(utf8.encode('a,b\rc,"d\n'));
      expect(texts(g.rows[0]), ['a', 'b']);
      expect(texts(g.rows[1]), ['c', 'd']);
    });

    test('a quote in the middle of a field is a character', () {
      final g = readCsv(utf8.encode('5" pipe,b,c'));
      expect(texts(g.rows[0]), ['5" pipe', 'b', 'c']);
    });

    test('too many columns is refused as too large', () {
      final wide = List.filled(maxColumns + 5, 'x').join(',');
      expect(() => readCsv(utf8.encode('$wide\n'), delimiter: ','),
          throwsA(isA<StatementException>().having((e) => e.error, 'error', StatementError.tooLarge)));
    });
  });
}
