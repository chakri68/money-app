import 'dart:convert';
import 'dart:math';

import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

import 'support/synth.dart';

const today = Day(2026, 12, 7);

/// Runs the whole read path over [bytes]: never throws anything but a
/// [StatementException], never yields a row with a non-positive amount.
void readAll(List<int> bytes) {
  try {
    final grid = readCsv(bytes);
    final header = detectHeaderRow(grid);
    if (header == null) return;
    readPreamble(grid, header);
    final suggestion = suggestMapping(grid, header, convention: BalanceConvention.held);
    if (suggestion == null) return;
    // A suggestion is always a valid mapping (readRows would throw).
    final mapping = suggestion.mapping;
    final table = readRows(grid, header, mapping);
    for (final r in table.rows) {
      expect(r.amountMinor, greaterThan(0));
      expect(r.amountMinor, isA<int>());
    }
    checkStatement(table, mapping: mapping, today: today);
    rowKeys('acct:x:1', table.rows);
    rowReferences(table.rows);
    formatSignature(grid.kind, grid.rows[header]);
  } on StatementException {
    // A refusal is fine.
  }
}

void main() {
  test('random bytes never throw', () {
    final rnd = Random(42);
    for (var i = 0; i < 400; i++) {
      readAll([for (var j = 0; j < rnd.nextInt(3000); j++) rnd.nextInt(256)]);
    }
  });

  test('mutated statements never throw', () {
    final rnd = Random(7);
    final base = utf8.encode(synthCsv(synthMonth()));
    const alphabet = ',;\t|"\r\n0123456789.-/ DrCrRs₹()abcXYZ*';
    for (var i = 0; i < 400; i++) {
      final b = List<int>.of(base);
      for (var k = 0; k < 1 + rnd.nextInt(12); k++) {
        final at = rnd.nextInt(b.length);
        switch (rnd.nextInt(3)) {
          case 0:
            b[at] = alphabet.codeUnitAt(rnd.nextInt(alphabet.length)) & 0xFF;
          case 1:
            b.removeAt(at);
          default:
            b.insert(at, alphabet.codeUnitAt(rnd.nextInt(alphabet.length)) & 0xFF);
        }
      }
      readAll(b);
    }
  });

  test('malformed files: empty, header only, truncated, binary', () {
    readAll(const []);
    readAll(utf8.encode('Date,Narration,Debit,Credit,Balance\n'));
    final full = utf8.encode(synthCsv(synthMonth()));
    readAll(full.sublist(0, full.length ~/ 2));
    readAll(utf8.encode('Date,Narration,Debit,Credit,Balance\n01/11/26,"unterminated,10.00'));
    readAll([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, ...List.filled(500, 0)]);
    expect(detectHeaderRow(readCsv(const [])), isNull);
    final half = readCsv(full.sublist(0, full.length ~/ 2));
    final h = detectHeaderRow(half)!;
    final t = readRows(half, h, suggestMapping(half, h, convention: BalanceConvention.held)!.mapping);
    expect(t.rows, isNotEmpty);
  });
}
