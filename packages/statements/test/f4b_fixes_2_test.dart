// The F4b re-review's findings ("Re-review: fix wave 55d374f" in
// `f4b-review.md`). Synthetic data only.
import 'dart:convert';
import 'dart:typed_data';

import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

import 'support/xlsx_writer.dart';

const today = Day(2026, 12, 7);

Matcher throwsError(StatementError e) => throwsA(isA<StatementException>().having((x) => x.error, 'error', e));

List<List<Object?>> statementRows({int n = 6, int day = 1}) => [
      ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
      for (var i = 0; i < n; i++) [Day(2026, 11, day + i % 20), 'Item $i', 10.0, null, 1000.0 - 10 * (i + 1)],
    ];

/// Flips bytes in the middle of entry [name]'s compressed data.
Uint8List damageEntry(Uint8List zip, String name) {
  final out = Uint8List.fromList(zip);
  final d = ByteData.sublistView(out);
  for (var i = 0; i + 30 <= out.length; i++) {
    if (d.getUint32(i, Endian.little) != 0x04034b50) continue;
    final nameLen = d.getUint16(i + 26, Endian.little), extra = d.getUint16(i + 28, Endian.little);
    if (latin1.decode(out.sublist(i + 30, i + 30 + nameLen)) != name) continue;
    final size = d.getUint32(i + 18, Endian.little);
    final start = i + 30 + nameLen + extra;
    for (var k = start + 2; k < start + size - 2; k++) {
      out[k] ^= 0xA5;
    }
    return out;
  }
  throw StateError('no entry $name');
}

void main() {
  test('R1: span coverage is bounded (the 99 KB case reads well under a second)', () {
    final b = StringBuffer('<table><tr>');
    for (var i = 0; i < 2000; i++) {
      b.write('<td colspan="200" rowspan="50000">x</td>');
    }
    b.write('</tr>');
    for (var i = 0; i < 1000; i++) {
      b.write('<tr><td>a</td></tr>');
    }
    b.write('</table>');
    final bytes = utf8.encode(b.toString());
    expect(bytes.length, greaterThan(90 * 1024));
    final sw = Stopwatch()..start();
    final g = readHtml(bytes);
    expect(sw.elapsedMilliseconds, lessThan(1000));
    expect(g.cell(0, 0).text, 'x');
    // Every later cell falls past the cap: dropped and counted.
    expect(g.droppedCells, 1999 + 1000);
  });

  test('Minor 1: a table at columns 195–200 loses its Deposit column: a shape problem, never checked', () {
    List<Object?> at195(List<Object?> cells) => [...List<Object?>.filled(195, null), ...cells];
    final xlsx = buildXlsx([
      XSheet('S', [
        at195(['Date', 'Narration', 'Ref', 'Withdrawal', 'Balance', 'Deposit']),
        at195([const Day(2026, 11, 1), 'Salary', 'R1', null, 10100.0, 10000.0]),
        at195([const Day(2026, 11, 2), 'Shop', 'R2', 100.0, 10000.0, null]),
      ]),
    ]);
    final g = readStatementFile(xlsx).grid;
    expect(g.droppedCells, 2); // the Deposit header and the salary
    final h = detectHeaderRow(g)!;
    final m = suggestMapping(g, h, convention: BalanceConvention.held)!.mapping;
    final t = readRows(g, h, m);
    expect(t.droppedCellLines, [1]);
    final c = checkStatement(t, mapping: m, today: today);
    expect(c.shape.problems.map((p) => p.$2), contains(ShapeProblem.cellsDropped));
    expect(c.mode, ImportMode.matchOnly);
  });

  test('Minor 2: stray "<" in text before a distant ">" is scanned in linear time', () {
    final html = '<table><tr><td>Date</td><td>A</td><td>B</td></tr><tr><td>01/11/26</td><td>x</td><td>1</td></tr></table>'
        '${'<5 ' * 200000}>';
    final sw = Stopwatch()..start();
    expect(readHtml(utf8.encode(html)).cell(1, 1).text, 'x');
    expect(sw.elapsedMilliseconds, lessThan(1000));
  });

  test('Minor 3: a deflate error in an unchosen sheet\'s preview skips it, not the file', () {
    final xlsx = buildXlsx([
      XSheet('Statement', statementRows()),
      XSheet('Old', [
        for (var i = 0; i < 3000; i++) ['Old row $i with some text to compress', i * 1.5],
      ]),
    ]);
    final bad = damageEntry(xlsx, 'xl/worksheets/sheet2.xml');
    final f = readStatementFile(bad);
    expect(f.sheet, 0);
    expect(f.grid.cell(1, 1).text, 'Item 0');
    // Asked for the damaged sheet: corrupt.
    expect(() => readStatementFile(bad, sheet: 1), throwsError(StatementError.corrupt));
  });

  test('Minor 4: previews have their own budget; many sheets open when each fits', () {
    final sheets = [for (var s = 0; s < 10; s++) XSheet('S$s', statementRows(n: 2500))];
    final xlsx = buildXlsx(sheets);
    // Each sheet is about 200 KB of XML; together far over a 1 MB budget.
    final book = XlsxBook(xlsx, budget: 1024 * 1024);
    for (var i = 0; i < 10; i++) {
      expect(book.preview(i).length, previewRows);
    }
    expect(book.read(3).length, 2501);
  });

  test('re-review Minor: once the preview budget is spent, previews inflate nothing more', () {
    final xlsx = buildXlsx([XSheet('S', statementRows(n: 2500))]);
    final zip = ZipReader(xlsx);
    var spentAt = -1;
    for (var i = 0; i < 200; i++) {
      final before = zip.inflatedBytes;
      final p = zip.readPrefix('xl/worksheets/sheet1.xml', 128 * 1024)!;
      if (p.isEmpty && spentAt < 0) spentAt = i;
      if (spentAt >= 0 && i > spentAt) expect(zip.inflatedBytes, before, reason: 'preview $i');
    }
    expect(spentAt, greaterThan(0), reason: 'the 8 MB preview budget runs out');
  });

  test('Minor 5: grid lines map back to sheet rows when blank runs collapse', () {
    final xlsx = buildXlsx([
      XSheet('S', [
        ...statementRows(n: 2),
        ...List.filled(300, const <Object?>[]),
        ['after the gap'],
      ]),
    ]);
    final g = readStatementFile(xlsx).grid;
    final last = g.length - 1;
    expect(g.cell(last, 0).text, 'after the gap');
    expect(g.sheetRowOf(last), 303);
    expect(g.sheetRowOf(1), 1);
    // No collapse: lines are sheet rows.
    final plain = readStatementFile(buildXlsx([XSheet('S', statementRows())])).grid;
    expect(plain.sheetRowOf(4), 4);
  });
}
