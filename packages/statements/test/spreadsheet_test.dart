// F4b: XLSX, XLS (BIFF8), HTML-as-XLS and password-protected XLSX read
// into the same grid as CSV. Synthetic data only: fixtures in
// test/fixtures/ are written by tool/make_spreadsheet_fixtures.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

import 'support/agile_writer.dart';
import 'support/synth.dart';
import 'support/xls_writer.dart';
import 'support/xlsx_writer.dart';

const today = Day(2026, 12, 7);
const password = 'synthetic-pass-1';

Uint8List fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

/// The whole path from bytes to keys; the import must be checked.
List<String> keysOf(List<int> bytes, {String? password}) {
  final g = readStatementFile(bytes, password: password).grid;
  final h = detectHeaderRow(g)!;
  final s = suggestMapping(g, h, convention: BalanceConvention.held)!;
  final t = readRows(g, h, s.mapping);
  final c = checkStatement(t, mapping: s.mapping, today: today);
  expect(t.issues, isEmpty);
  expect(c.mode, ImportMode.checked);
  return statementRows(rows: t.rows, formatId: 'f', formatName: 'F', institutionId: 'acme', accountLast4: '2222', mode: c.mode, order: c.continuity.order)
      .map((e) => e.$1.id)
      .toList();
}

/// The synthetic month as spreadsheet rows (dates as date cells).
List<List<Object?>> monthRows({bool textDates = false}) {
  var bal = 1000000;
  return [
    ['Acme Bank Ltd'],
    ['Account No :', 'XXXXXXXX2222'],
    [],
    ['Date', 'Narration', 'Chq./Ref.No.', 'Value Dt', 'Withdrawal Amt.', 'Deposit Amt.', 'Closing Balance'],
    for (final l in synthMonth())
      () {
        bal += l.signed;
        final date = textDates ? writeDate(l.day, 'dd/mm/yy') : l.day;
        return <Object?>[
          date,
          l.narration,
          l.ref.isEmpty ? null : l.ref,
          date,
          l.signed < 0 ? -l.signed / 100 : null,
          l.signed > 0 ? l.signed / 100 : null,
          bal / 100,
        ];
      }(),
  ];
}

Matcher throwsError(StatementError e) => throwsA(isA<StatementException>().having((x) => x.error, 'error', e));

void main() {
  late final csvKeys = keysOf(utf8.encode(synthCsv(synthMonth())));

  group('the same statement in every kind gives the same keys', () {
    test('LibreOffice-written XLS, XLSX and HTML, dates as date cells and as text', () {
      for (final name in ['month_lo.xls', 'month_lo.xlsx', 'month_lo.html', 'month_lo_textdates.xls', 'month_lo_textdates.xlsx']) {
        expect(keysOf(fixture(name)), csvKeys, reason: name);
      }
    });

    test('our own XLS and XLSX writers, date cells and text dates, shared and inline strings', () {
      for (final textDates in [false, true]) {
        final sheet = XSheet('Statement', monthRows(textDates: textDates));
        expect(keysOf(buildXlsx([sheet])), csvKeys, reason: 'xlsx textDates $textDates');
        expect(keysOf(buildXlsx([sheet], inlineStrings: true)), csvKeys, reason: 'xlsx inline');
        expect(keysOf(buildXls([sheet])), csvKeys, reason: 'xls textDates $textDates');
      }
    });

    test('an agile-encrypted XLSX (LibreOffice opens it too) with the password', () {
      expect(keysOf(fixture('month_agile.xlsx'), password: password), csvKeys);
      final f = readStatementFile(fixture('month_agile.xlsx'), password: password);
      expect(f.wasEncrypted, isTrue);
      expect(f.kind, StatementFileKind.xlsx);
    });

    test('the 1904 date system', () {
      final sheet = XSheet('Statement', monthRows());
      expect(keysOf(buildXlsx([sheet], date1904: true)), csvKeys);
      expect(keysOf(buildXls([sheet], date1904: true)), csvKeys);
    });
  });

  group('cells', () {
    final rows = <List<Object?>>[
      ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
      [const Day(2026, 11, 1), 'UPI-ACME-acme@okbank', 450.5, null, 9549.5],
      [const CustomDate(Day(2026, 11, 2)), 'Ünïcödé ₹ shop', null, 100, 9649.5],
      [const Day(2026, 11, 3), const FormulaText('Formula text'), 12345678.91, null, -12336029.41],
      [const Day(2026, 11, 4), 'Big', 123456789012.34, null, 7],
    ];

    void expectCells(Grid g, String kind) {
      expect(g.cell(1, 0), const DateCell(2026, 11, 1), reason: kind);
      expect(g.cell(2, 0), const DateCell(2026, 11, 2), reason: '$kind custom date format');
      expect(g.cell(1, 1).text, 'UPI-ACME-acme@okbank', reason: '$kind rich text runs, phonetic hint dropped');
      expect(g.cell(2, 1).text, 'Ünïcödé ₹ shop', reason: kind);
      expect(g.cell(3, 1).text, 'Formula text', reason: '$kind formula string');
      expect(readAmount(g.cell(1, 2)), isA<AmountOk>().having((a) => a.value.minor, 'paise', 45050));
      expect(readAmount(g.cell(2, 3)), isA<AmountOk>().having((a) => a.value.minor, 'paise', 10000));
      expect(readAmount(g.cell(3, 2)), isA<AmountOk>().having((a) => a.value.minor, 'paise', 1234567891));
      expect(readAmount(g.cell(3, 4)), isA<AmountOk>().having((a) => a.value.minor, 'paise', -1233602941));
      expect(readAmount(g.cell(4, 2)), isA<AmountOk>().having((a) => a.value.minor, 'paise', 12345678901234));
      expect(g.cell(1, 3).isEmpty, isTrue);
    }

    test('XLSX: shared strings, inline strings, styles, formulas', () {
      expectCells(readStatementFile(buildXlsx([XSheet('S', rows)])).grid, 'xlsx');
      expectCells(readStatementFile(buildXlsx([XSheet('S', rows)], inlineStrings: true)).grid, 'xlsx inline');
      expectCells(readStatementFile(buildXlsx([XSheet('S', rows)], prefixed: true)).grid, 'xlsx prefixed');
    });

    test('XLS: SST, RK, MULRK, NUMBER, FORMULA + STRING, formats', () {
      expectCells(readStatementFile(buildXls([XSheet('S', rows)])).grid, 'xls');
    });

    test('XLS: shared strings split across CONTINUE records, switching 8- and 16-bit characters', () {
      final long = [
        ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
        for (var i = 0; i < 30; i++) [Day(2026, 11, 1 + i % 28), 'Payment number $i to ACME STORE SOMECITY ₹', 1.0 + i, null, 100.0 - i],
      ];
      final g = readStatementFile(buildXls([XSheet('S', long)], sstMaxPayload: 37, sstSwitchWidth: true)).grid;
      for (var i = 0; i < 30; i++) {
        expect(g.cell(i + 1, 1).text, 'Payment number $i to ACME STORE SOMECITY ₹');
      }
      final plain = readStatementFile(buildXls([XSheet('S', long)], sstMaxPayload: 41)).grid;
      expect(plain.cell(30, 1).text, 'Payment number 29 to ACME STORE SOMECITY ₹');
    });

    test('merged cells keep their value in the top-left cell only (never copied)', () {
      final merged = [
        ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
        [const Day(2026, 11, 1), 'a', 10.0, null, 90.0],
        [null, 'b', 10.0, null, 80.0],
        [const Day(2026, 11, 2), 'c', 10.0, null, 70.0],
      ];
      for (final bytes in [
        buildXlsx([XSheet('S', merged, merges: const ['A2:A3', 'C4:D4'])]),
        buildXls([XSheet('S', merged, merges: const ['A2:A3', 'C4:D4'])]),
      ]) {
        final g = readStatementFile(bytes).grid;
        expect(g.cell(2, 0).isEmpty, isTrue);
        expect(g.cell(3, 3).isEmpty, isTrue);
        // The merged date is what inheritDate (with a balance column) is for.
        final m = suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping;
        expect(readRows(g, 0, m).issues.map((i) => i.problem), [RowProblem.noDate]);
        final t = readRows(g, 0, m.copyWith(inheritDate: true));
        expect(t.issues, isEmpty);
        expect([for (final r in t.rows) r.day], [const Day(2026, 11, 1), const Day(2026, 11, 1), const Day(2026, 11, 2)]);
      }
    });
  });

  group('which sheet', () {
    final table = XSheet('Statement', monthRows());
    const cover = XSheet('Summary', [
      ['Your statement'],
      ['Customer', 'Some Name', 'Some City', 'Some State'],
    ]);
    const notes = XSheet('Notes', [
      ['Terms', 'and', 'conditions', 'apply'],
    ]);

    test('the sheet with the table, not the first', () {
      for (final bytes in [buildXlsx([cover, table, notes]), buildXls([cover, table, notes])]) {
        final f = readStatementFile(bytes);
        expect(f.sheet, 1);
        expect(f.sheetCount, 3);
        expect(keysOf(bytes), csvKeys);
      }
    });

    test('a visible table before a hidden one; a hidden one when no visible sheet has a table', () {
      final hidden = XSheet('Old', monthRows(), hidden: true);
      expect(readStatementFile(buildXlsx([hidden, table])).sheet, 1);
      expect(readStatementFile(buildXls([hidden, table])).sheet, 1);
      expect(readStatementFile(buildXlsx([cover, hidden])).sheet, 1);
    });
  });

  group('passwords', () {
    final plain = fixture('month_lo.xlsx');

    test('no password: asked for; a wrong one: said so; neither is in the error', () {
      final agile = fixture('month_agile.xlsx');
      expect(needsPassword(agile), isTrue);
      expect(needsPassword(plain), isFalse);
      expect(() => readStatementFile(agile), throwsError(StatementError.passwordRequired));
      expect(() => readStatementFile(agile, password: ''), throwsError(StatementError.passwordRequired));
      try {
        readStatementFile(agile, password: 'not-the-password');
        fail('opened');
      } on StatementException catch (e) {
        expect(e.error, StatementError.wrongPassword);
        expect('$e', isNot(contains('not-the-password')));
      }
    });

    test('a damaged package fails its integrity check', () {
      final bad = agileEncrypt(plain, password, tamper: true);
      expect(() => readStatementFile(bad, password: password), throwsError(StatementError.corrupt));
    });

    test('SHA-1 and SHA-256, AES-128', () {
      for (final (hash, bits) in [('SHA1', 128), ('SHA256', 256)]) {
        final enc = agileEncrypt(plain, password, hashName: hash, keyBits: bits);
        expect(keysOf(enc, password: password), csvKeys, reason: hash);
      }
    });

    test('standard (CryptoAPI) encryption, as LibreOffice saves it, and RC4 in an .xls: unsupported', () {
      expect(() => readStatementFile(fixture('month_standard_encrypted.xlsx'), password: password),
          throwsError(StatementError.unsupportedEncryption));
      expect(() => readStatementFile(buildXls([XSheet('S', monthRows())], filePass: true)),
          throwsError(StatementError.unsupportedEncryption));
    });

    test('the agile spin count is bounded, with its own error past the cap', () {
      final enc = agileEncrypt(plain, password, spinCount: 10);
      expect(keysOf(enc, password: password), csvKeys);
      expect(maxSpinCount, 1000000);
      final slow = agileEncrypt(plain, password, spinCount: maxSpinCount + 1, fakeSpin: true);
      expect(() => readStatementFile(slow, password: password), throwsError(StatementError.encryptionTooSlow));
    });
  });

  group('refusals and limits', () {
    test('Excel 5/95 (BIFF5) and PDF: unsupported format', () {
      expect(() => readStatementFile(buildXls([XSheet('S', monthRows())], biff5: true)), throwsError(StatementError.unsupportedFormat));
      expect(() => readStatementFile(utf8.encode('%PDF-1.7\n...')), throwsError(StatementError.unsupportedFormat));
    });

    test('a corrupt zip and a truncated compound file', () {
      final xlsx = buildXlsx([XSheet('S', monthRows())]);
      expect(() => readStatementFile(xlsx.sublist(0, xlsx.length ~/ 2)), throwsError(StatementError.corrupt));
      final garbled = Uint8List.fromList(xlsx);
      for (var i = 200; i < garbled.length - 200; i += 7) {
        garbled[i] ^= 0x5A;
      }
      expect(() => readStatementFile(garbled), throwsA(isA<StatementException>()));
      final xls = buildXls([XSheet('S', monthRows())]);
      expect(() => readStatementFile(xls.sublist(0, 700)), throwsError(StatementError.corrupt));
    });

    test('a zip bomb stops at the cap, whatever its headers say', () {
      final a = Archive()..addFile(ArchiveFile.bytes('xl/worksheets/sheet1.xml', Uint8List(4 * 1024 * 1024)));
      final bomb = ZipEncoder().encodeBytes(a);
      expect(bomb.length, lessThan(64 * 1024));
      expect(() => ZipReader(bomb, budget: 1024 * 1024), throwsError(StatementError.tooLarge));
      // Headers that understate the size: the inflater stops at the cap.
      final lying = Uint8List.fromList(bomb);
      final d = ByteData.sublistView(lying);
      for (var i = 0; i + 4 <= lying.length; i++) {
        final sig = d.getUint32(i, Endian.little);
        if (sig == 0x02014b50) d.setUint32(i + 24, 10, Endian.little);
        if (sig == 0x04034b50) d.setUint32(i + 22, 10, Endian.little);
      }
      // Inflating stops one byte past the declared size: a lie is corrupt
      // at once, never inflated in full (F4b review I3).
      final z = ZipReader(lying, budget: 1024 * 1024);
      expect(() => z.read('xl/worksheets/sheet1.xml'), throwsError(StatementError.corrupt));
      expect(() => ZipReader(lying).read('xl/worksheets/sheet1.xml'), throwsError(StatementError.corrupt));
    });

    test('a DOCTYPE is refused (no entity expansion)', () {
      expect(() => readStatementFile(buildXlsx([XSheet('S', monthRows())], doctype: true)), throwsError(StatementError.corrupt));
    });

    test('row, column and cell caps; a stray far cell does not refuse the file', () {
      // A stray value far below: kept, the empty run between collapsed.
      final far = readStatementFile(buildXlsx([
        XSheet('S', [
          ...monthRows(),
          ...List.filled(maxRows + 1, const <Object?>[]),
          ['stray'],
        ]),
      ])).grid;
      expect(far.length, lessThan(100));
      expect(far.rows.last.single.text, 'stray');
      // A stray value far to the right: dropped and counted.
      final wide = readStatementFile(buildXlsx([
        XSheet('S', [
          ...monthRows(),
          List<Object?>.generate(maxColumns + 2, (i) => i == maxColumns + 1 ? 'x' : null),
        ]),
      ])).grid;
      expect(wide.droppedCells, 1);
      // Under the header, a dropped cell means a value may be gone: the
      // file reads, but it is never checked (F4b re-review Minor 1).
      final h = detectHeaderRow(wide)!;
      final m = suggestMapping(wide, h, convention: BalanceConvention.held)!.mapping;
      final t = readRows(wide, h, m);
      expect(t.droppedCellLines, [wide.length - 1]);
      final c = checkStatement(t, mapping: m, today: today);
      expect(c.shape.problems.map((p) => p.$2), [ShapeProblem.cellsDropped]);
      expect(c.mode, ImportMode.matchOnly);
      // Too many rows holding something, too many cells.
      final rows = GridBuilder(maxRowCount: 2);
      rows
        ..set(0, 0, const TextCell('a'))
        ..set(5, 0, const TextCell('b'));
      expect(() => rows.set(9, 0, const TextCell('c')), throwsError(StatementError.tooLarge));
      final b = GridBuilder(maxCellCount: 3);
      b
        ..set(0, 0, const TextCell('a'))
        ..set(0, 1, const TextCell('b'))
        ..set(1, 0, const TextCell('c'));
      expect(() => b.set(1, 1, const TextCell('d')), throwsError(StatementError.tooLarge));
      expect(maxCells, 600000);
      expect(maxUncompressedBytes, 32 * 1024 * 1024);
    });
  });

  group('HTML saved as .xls', () {
    test('the table with the most rows; entities, colspan, line breaks; scripts skipped', () {
      const html = '﻿  <html><head><script>var t = "<table><tr><td>no</td></tr></table>";</script>'
          '<style>td { x: 1 }</style></head><body>'
          '<table><tr><td>Acme Bank &amp; Co</td></tr></table>'
          '<table border=1>'
          '<tr><th>Date</th><th>Narration</th><th>Withdrawal</th><th>Deposit</th><th>Balance</th></tr>'
          '<tr><td>01/11/26</td><td>UPI&#45;ACME<br>STORE &lt;x&gt; &#x20B9;&nbsp;1</td><td>450.00</td><td></td><td>9,550.00</td></tr>'
          '<tr><td colspan="2">02/11/26</td><td></td><td>100.00</td><td>9,650.00</td></tr>'
          '<tr><td>03/11/26</td><td><table><tr><td>inner</td></tr></table>Shop</td><td>50.00</td><td></td><td>9,600.00</td></tr>'
          '</table></body></html>';
      final bytes = utf8.encode(html);
      expect(sniffStatement(bytes), SniffedKind.html);
      final g = readStatementFile(bytes).grid;
      expect(g.kind, StatementFileKind.html);
      expect(g.cell(0, 0).text, 'Date');
      expect(g.cell(1, 1).text, 'UPI-ACME STORE <x> ₹ 1');
      expect(g.cell(2, 0).text, '02/11/26');
      expect(g.cell(2, 1).isEmpty, isTrue); // the colspan's second cell
      expect(g.cell(2, 3).text, '100.00');
      final t = readRows(g, 0, suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping);
      expect([for (final r in t.rows) r.signedMinor], [-45000, 10000, -5000]);
    });

    test('UTF-16 HTML and Windows-1252 HTML', () {
      const html = '<table><tr><td>Date</td><td>Narration</td><td>Amount</td></tr><tr><td>01/11/26</td><td>Café ₹</td><td>1.00</td></tr></table>';
      final le = [0xFF, 0xFE, for (final u in html.codeUnits) ...[u & 0xFF, u >> 8]];
      expect(readStatementFile(le).grid.cell(1, 1).text, 'Café ₹');
      final cp1252 = latin1.encode(html.replaceAll('₹', 'Rs'));
      expect(readStatementFile(cp1252).grid.cell(1, 1).text, 'Café Rs');
    });

    test('no table is corrupt', () {
      expect(() => readHtml(utf8.encode('<html><body>nothing</body></html>')), throwsError(StatementError.corrupt));
    });
  });

  test('sniffing goes by the bytes', () {
    expect(sniffStatement(buildXls([XSheet('S', monthRows())])), SniffedKind.compound);
    expect(sniffStatement(buildXlsx([XSheet('S', monthRows())])), SniffedKind.xlsx);
    expect(sniffStatement(utf8.encode('Date,Narration\n')), SniffedKind.text);
    expect(sniffStatement(utf8.encode('  \n <HTML><table>')), SniffedKind.html);
    expect(sniffStatement(utf8.encode('<note>no table</note>')), SniffedKind.text);
  });

  test('fuzz: damaged spreadsheets never throw anything but StatementException', () {
    final rnd = Random(11);
    final seeds = [
      buildXls([XSheet('S', monthRows())]),
      buildXlsx([XSheet('S', monthRows())]),
      fixture('month_lo.xls'),
      fixture('month_agile.xlsx'),
    ];
    for (var n = 0; n < 300; n++) {
      final b = Uint8List.fromList(seeds[n % seeds.length]);
      switch (n % 3) {
        case 0:
          for (var k = 0; k < 1 + rnd.nextInt(20); k++) {
            b[rnd.nextInt(b.length)] = rnd.nextInt(256);
          }
        case 1:
          final cut = rnd.nextInt(b.length);
          for (var i = cut; i < b.length; i++) {
            b[i] = 0;
          }
        default:
          final at = 8 + rnd.nextInt(b.length - 8);
          b.setRange(at, min(at + 64, b.length), List.generate(64, (_) => rnd.nextInt(256)));
      }
      try {
        final f = readStatementFile(b, password: n.isEven ? password : null);
        final h = detectHeaderRow(f.grid);
        if (h != null) {
          final s = suggestMapping(f.grid, h, convention: BalanceConvention.held);
          if (s != null) readRows(f.grid, h, s.mapping);
        }
      } on StatementException {
        // A refusal is fine.
      }
    }
  });
}
