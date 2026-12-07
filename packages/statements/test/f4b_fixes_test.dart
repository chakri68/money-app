// The F4b review's findings (`f4b-review.md`) and the F4a re-review 3
// Minor, one test or more each. Synthetic data only.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:money_ingestion/money_ingestion.dart' show Direction;
import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

import 'support/agile_writer.dart';
import 'support/xls_writer.dart';
import 'support/xlsx_writer.dart';

const today = Day(2026, 12, 7);
const password = 'synthetic-pass-1';
const held = BalanceConvention.held;

Matcher throwsError(StatementError e) => throwsA(isA<StatementException>().having((x) => x.error, 'error', e));

Uint8List plainXlsx() => File('test/fixtures/month_lo.xlsx').readAsBytesSync();

void main() {
  group('I1: HTML rowspan and colspan reserve the slots they cover', () {
    test('a value date spanning two rows leaves the next row\'s deposit in the deposit column', () {
      const html = '<table>'
          '<tr><td>Date</td><td>Narration</td><td>Value Dt</td><td>Withdrawal</td><td>Deposit</td></tr>'
          '<tr><td>01/11/26</td><td>Shop</td><td rowspan="2">01/11/26</td><td>450.00</td><td></td></tr>'
          '<tr><td>01/11/26</td><td>Refund</td><td></td><td>200.00</td></tr>'
          '</table>';
      final g = readHtml(utf8.encode(html));
      expect(g.cell(2, 2).isEmpty, isTrue); // covered, left empty
      expect(g.cell(2, 4).text, '200.00');
      final m = suggestMapping(g, 0, convention: held)!.mapping;
      final t = readRows(g, 0, m);
      expect([for (final r in t.rows) r.signedMinor], [-45000, 20000]);
      expect(t.rows.last.direction, Direction.credit);
    });

    test('a date spanning two rows, with a balance column and inheritDate', () {
      const html = '<table>'
          '<tr><td>Date</td><td>Narration</td><td>Withdrawal</td><td>Deposit</td><td>Balance</td></tr>'
          '<tr><td rowspan="2">01/11/26</td><td>Shop</td><td>450.00</td><td></td><td>9,550.00</td></tr>'
          '<tr><td>Refund</td><td></td><td>200.00</td><td>9,750.00</td></tr>'
          '<tr><td colspan="1">02/11/26</td><td>Fuel</td><td>50.00</td><td></td><td>9,700.00</td></tr>'
          '</table>';
      final g = readHtml(utf8.encode(html));
      expect(g.cell(2, 1).text, 'Refund');
      expect(g.cell(2, 3).text, '200.00');
      final m = suggestMapping(g, 0, convention: held)!.mapping.copyWith(inheritDate: true);
      final t = readRows(g, 0, m);
      expect(t.issues, isEmpty);
      expect([for (final r in t.rows) (r.day, r.signedMinor)], [
        (const Day(2026, 11, 1), -45000),
        (const Day(2026, 11, 1), 20000),
        (const Day(2026, 11, 2), -5000),
      ]);
      expect(checkContinuity(t.rows, convention: held).passed, isTrue);
    });

    test('a cell spanning rows and columns at once', () {
      const html = '<table><tr><td rowspan="2" colspan="2">A</td><td>B</td></tr><tr><td>C</td></tr><tr><td>D</td><td>E</td><td>F</td></tr></table>';
      final g = readHtml(utf8.encode(html));
      expect([for (final c in g.rows[1]) c.text], ['', '', 'C']);
      expect([for (final c in g.rows[2]) c.text], ['D', 'E', 'F']);
    });
  });

  group('I2: a crafted EncryptionInfo is only ever a StatementException', () {
    String b64(int n) => base64.encode(List.filled(n, 7));
    Uint8List crafted(String Function(String) edit) => agileEncrypt(plainXlsx(), password, spinCount: 1, editXml: edit);
    String setAttr(String xml, String element, String attr, String value) {
      final start = xml.indexOf('<$element ');
      final end = xml.indexOf('>', start);
      final tag = xml.substring(start, end);
      final re = RegExp('$attr="[^"]*"');
      return xml.replaceRange(start, end, tag.replaceFirst(re, '$attr="$value"'));
    }

    final cases = <String, String Function(String)>{
      'password salt of 48 bytes': (x) => setAttr(x, 'p:encryptedKey', 'saltValue', b64(48)),
      'empty verifier input': (x) => setAttr(x, 'p:encryptedKey', 'encryptedVerifierHashInput', ''),
      'verifier input not whole blocks': (x) => setAttr(x, 'p:encryptedKey', 'encryptedVerifierHashInput', b64(20)),
      'short verifier hash': (x) => setAttr(x, 'p:encryptedKey', 'encryptedVerifierHashValue', b64(16)),
      'short encrypted key': (x) => setAttr(x, 'p:encryptedKey', 'encryptedKeyValue', b64(16)),
      'password hashSize 0': (x) => setAttr(x, 'p:encryptedKey', 'hashSize', '0'),
      'key data hashSize 0': (x) => setAttr(x, 'keyData', 'hashSize', '0'),
      'hashSize not the digest': (x) => setAttr(x, 'keyData', 'hashSize', '32'),
      'key salt of 0 bytes': (x) => setAttr(x, 'keyData', 'saltValue', ''),
      'key salt of 100 bytes': (x) => setAttr(x, 'keyData', 'saltValue', b64(100)),
      'short HMAC value': (x) => setAttr(x, 'dataIntegrity', 'encryptedHmacValue', b64(16)),
      'no dataIntegrity': (x) => x.replaceFirst(RegExp('<dataIntegrity[^>]*/>'), ''),
    };
    for (final e in cases.entries) {
      test(e.key, () {
        expect(() => readStatementFile(crafted(e.value), password: password), throwsError(StatementError.corrupt));
      });
    }

    test('fuzz over the XML attributes', () {
      final rnd = Random(5);
      final attrs = RegExp(r'([A-Za-z:]+)="([^"]*)"');
      final values = ['', '0', '-1', '16', '99999999', 'abc', 'SHA1', 'AES', '%%%'];
      for (var n = 0; n < 400; n++) {
        final enc = crafted((x) {
          final all = attrs.allMatches(x).toList();
          var out = x;
          for (var k = 0; k < 1 + rnd.nextInt(3); k++) {
            final m = all[rnd.nextInt(all.length)];
            final v = rnd.nextBool() ? values[rnd.nextInt(values.length)] : b64(rnd.nextInt(130));
            out = out.replaceFirst('${m.group(1)}="${m.group(2)}"', '${m.group(1)}="$v"');
          }
          return out;
        });
        try {
          readStatementFile(enc, password: password);
        } on StatementException {
          // A refusal is fine.
        }
      }
    });
  });

  group('I3: phone-sized limits; only the chosen sheet is read in full', () {
    test('a sheet that is not chosen is only previewed (its damage past the first rows is never read)', () {
      final statement = XSheet('Statement', [
        ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
        for (var i = 0; i < 6; i++) [Day(2026, 11, 1 + i), 'Item $i', 10.0, null, 1000.0 - 10 * (i + 1)],
      ]);
      final old = XSheet('Old', [
        ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
        for (var i = 0; i < 300; i++) [if (i < 2) Day(2026, 10, 1 + i) else 'note $i', 'Old $i', 1.0, null, 1000.0 - i],
      ]);
      // The second sheet's XML is cut short after its 200th row.
      final xlsx = buildXlsx([statement, old],
          editSheetXml: (i, xml) => i == 1 ? '${xml.substring(0, xml.indexOf('<row r="200"'))}<row><c r="A1" t="s"><v>' : xml);
      // Reading every sheet in full meets the damage...
      expect(() => readXlsxSheets(xlsx), throwsError(StatementError.corrupt));
      // ...the chooser only previews the second sheet, picks the first, and
      // reads that one alone.
      final f = readStatementFile(xlsx);
      expect(f.sheet, 0);
      expect(f.grid.cell(1, 1).text, 'Item 0');
      // Asked for the damaged one: corrupt.
      expect(() => readStatementFile(xlsx, sheet: 1), throwsError(StatementError.corrupt));
      expect(XlsxBook(xlsx).preview(1).length, previewRows);
    });

    test('an entry that lies about its size stops one byte past its claim', () {
      final xlsx = buildXlsx([
        const XSheet('S', [
          ['x'],
        ]),
      ], editSheetXml: (i, xml) => xml.replaceFirst('<sheetData>', '<sheetData>${' ' * (4 * 1024 * 1024)}'));
      final lying = Uint8List.fromList(xlsx);
      final d = ByteData.sublistView(lying);
      for (var i = 0; i + 4 <= lying.length; i++) {
        final sig = d.getUint32(i, Endian.little);
        if (sig != 0x02014b50 && sig != 0x04034b50) continue;
        final nameAt = i + (sig == 0x02014b50 ? 46 : 30);
        final nameLen = d.getUint16(i + (sig == 0x02014b50 ? 28 : 26), Endian.little);
        if (latin1.decode(lying.sublist(nameAt, nameAt + nameLen)) == 'xl/worksheets/sheet1.xml') {
          d.setUint32(i + (sig == 0x02014b50 ? 24 : 22), 1000, Endian.little);
        }
      }
      final zip = ZipReader(lying);
      expect(() => zip.read('xl/worksheets/sheet1.xml'), throwsError(StatementError.corrupt));
      expect(zip.inflatedBytes, lessThanOrEqualTo(1001));
    });

    test('the inflate total is about 32 MB, counted at open', () {
      final big = buildXlsx([
        XSheet('S', [
          for (var i = 0; i < 10; i++) ['x' * 10],
        ]),
      ], editSheetXml: (i, xml) => xml.replaceFirst('<sheetData>', '<sheetData>${' ' * (33 * 1024 * 1024)}'));
      final sw = Stopwatch()..start();
      expect(() => readStatementFile(big), throwsError(StatementError.tooLarge));
      expect(sw.elapsed.inSeconds, lessThan(3));
    });
  });

  group('I4: bare numbers are dates only in a column of bare numbers', () {
    test('a footer amount in the date column is not a date', () {
      final xlsx = buildXlsx([
        XSheet('S', [
          ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
          [const Day(2026, 11, 1), 'Shop', 450.0, null, 9550.0],
          [const Day(2026, 11, 2), 'Refund', null, 100.0, 9650.0],
          [45000.5, 'Total', 550.0],
        ]),
      ]);
      final f = readStatementFile(xlsx);
      final m = suggestMapping(f.grid, 0, convention: held)!.mapping;
      final t = readRows(f.grid, 0, m);
      expect([for (final r in t.rows) r.signedMinor], [-45000, 10000]);
      expect(t.issues, isEmpty);
      expect(t.endLine, 3);
      expect(checkStatement(t, mapping: m, today: today).mode, ImportMode.checked);
    });

    test('a column of bare serials is read as dates', () {
      final g = Grid(StatementFileKind.xls, [
        [const TextCell('Date'), const TextCell('Narration'), const TextCell('Debit'), const TextCell('Credit'), const TextCell('Balance')],
        [const NumberCell(46327), const TextCell('Shop'), const NumberCell(450), Cell.empty, const NumberCell(9550)],
        [const NumberCell(46328), const TextCell('Refund'), Cell.empty, const NumberCell(100), const NumberCell(9650)],
        [Cell.empty, const TextCell('Total'), const NumberCell(450), const NumberCell(100)],
      ]);
      expect(bareSerialColumn([for (final r in g.rows.skip(1)) r.isEmpty ? Cell.empty : r.first]), isTrue);
      const m = StatementMapping(
        roles: [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyOut, ColumnRole.moneyIn, ColumnRole.balance],
        shape: DirectionShape.twoColumns,
        balance: held,
      );
      final t = readRows(g, 0, m);
      expect([for (final r in t.rows) r.day], [const Day(2026, 11, 1), const Day(2026, 11, 2)]);
    });
  });

  group('I5: sheets scored by the rows they read; names and an override', () {
    final summary = XSheet('Summary', const [
      ['Account Name', 'Account Number', 'Statement Date'],
      ['Some Name', 'XXXXXXXX2222', Day(2026, 11, 30)],
    ]);
    final transactions = XSheet('Transactions', [
      ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
      for (var i = 0; i < 6; i++) [Day(2026, 11, 1 + i), 'Item $i', 10.0, null, 1000.0 - 10 * (i + 1)],
    ]);

    test('a summary sheet first loses to the transactions', () {
      for (final bytes in [buildXlsx([summary, transactions]), buildXls([summary, transactions])]) {
        final f = readStatementFile(bytes);
        expect(f.sheet, 1);
        expect(f.sheetNames, ['Summary', 'Transactions']);
        expect(sheetScore(readStatementFile(bytes, sheet: 0).grid), lessThan(sheetScore(f.grid)));
      }
    });

    test('the caller can pick another sheet; one that does not exist is refused', () {
      final bytes = buildXlsx([summary, transactions]);
      expect(readStatementFile(bytes, sheet: 0).sheet, 0);
      expect(readStatementFile(bytes, sheet: 0).grid.cell(0, 0).text, 'Account Name');
      expect(() => readStatementFile(bytes, sheet: 2), throwsError(StatementError.noSuchSheet));
      expect(() => readStatementFile(utf8.encode('a,b\n'), sheet: 1), throwsError(StatementError.noSuchSheet));
    });
  });

  test('F4a re-review 3: a header row the caller picks must pass the header rule', () {
    // A money-word row above the real header of a card file with unnamed
    // columns and an owed balance, read as held.
    final g = readCsv(utf8.encode('X,Y,Credit,Debit,Z\n'
        'Date,Description,Col A,Col B,Col C\n'
        '01/11/26,Opening,,,5000.00\n'
        '03/11/26,ACME STORE,450.00,,5450.00\n'
        '09/11/26,ACME FUEL,1200.00,,6650.00\n'
        '15/11/26,PAYMENT RECEIVED,,3000.00,3650.00\n'
        '20/11/26,ACME STREAMING,99.00,,3749.00\n'));
    const m = StatementMapping(
      roles: [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyIn, ColumnRole.moneyOut, ColumnRole.balance],
      shape: DirectionShape.twoColumns,
      balance: held,
    );
    expect(isHeaderRow(g, 0), isFalse);
    expect(isHeaderRow(g, 1), isTrue);
    final t = readRows(g, 0, m);
    expect(t.moneyFromHeaders, isFalse);
    final c = checkStatement(t, mapping: m, today: today);
    expect(c.continuity.passed, isTrue); // the trap: every charge as money in balances
    expect(c.mode, ImportMode.matchOnly);
  });

  group('minor findings', () {
    test('a formula\'s text after SHRFMLA is kept', () {
      final xls = buildXls([
        const XSheet('S', [
          ['Date', 'Narration'],
          [Day(2026, 11, 1), FormulaText('Shared formula text')],
        ]),
      ], sharedFormula: true);
      expect(readStatementFile(xls).grid.cell(1, 1).text, 'Shared formula text');
    });

    test('a stored zip entry with a changed byte fails its CRC', () {
      final xlsx = buildXlsx([
        const XSheet('S', [
          ['Date', 'Narration', 'Debit'],
          [Day(2026, 11, 1), 'Shop', 450.5],
        ]),
      ], stored: true);
      final text = latin1.decode(xlsx);
      final at = text.indexOf('<v>450.5</v>');
      expect(at, greaterThan(0));
      final bad = Uint8List.fromList(xlsx)..[at + 4] = '9'.codeUnitAt(0); // 450.5 -> 490.5
      expect(readStatementFile(xlsx).grid.cell(1, 2), const NumberCell(450.5));
      expect(() => readStatementFile(bad), throwsError(StatementError.corrupt));
    });

    test('time-only formats are not dates', () {
      for (final id in [14, 15, 16, 17, 22]) {
        expect(isDateFormat(id, null), isTrue, reason: '$id');
      }
      for (final id in [18, 19, 20, 21, 45, 46, 47]) {
        expect(isDateFormat(id, null), isFalse, reason: '$id');
      }
      expect(isDateFormat(164, 'h:mm AM/PM'), isFalse);
      expect(isDateFormat(164, 'dd/mm/yyyy h:mm'), isTrue);
    });

    test('many unterminated HTML comments are read in linear time', () {
      final html = '<table><tr><td>Date</td><td>A</td><td>B</td></tr><tr><td>01/11/26</td><td>x</td><td>1</td></tr></table>'
          '${'<!--x' * 40000}${'<a' * 40000}';
      final sw = Stopwatch()..start();
      expect(readHtml(utf8.encode(html)).cell(1, 1).text, 'x');
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });
  });
}
