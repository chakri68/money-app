/// CSV and TSV statements: the text's encoding, its delimiter, and RFC 4180
/// fields (quotes, doubled quotes, newlines inside quotes) into a [Grid].
library;

import 'dart:convert';
import 'dart:typed_data';

import 'grid.dart';
import 'values.dart' show parseDateText, DateOrder;

/// Delimiters a statement's text may use, in tie-break order.
const csvDelimiters = [',', '\t', ';', '|'];

/// Lines read to choose the delimiter. More than the 20 the plan names:
/// bank exports often put 20+ lines of account details above the table.
const _sniffLines = 60;

/// [bytes] as text: UTF-8 (with or without a BOM), UTF-16 LE or BE (with a
/// BOM: Excel's "Unicode text"), else Windows-1252. Never throws.
String decodeStatementText(List<int> bytes) {
  final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
    return utf8.decode(b.sublist(3), allowMalformed: true);
  }
  if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) return _utf16(b, 2, littleEndian: true);
  if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) return _utf16(b, 2, littleEndian: false);
  try {
    return utf8.decode(b);
  } on FormatException {
    // A stray byte in an otherwise UTF-8 file (₹ written as UTF-8) must
    // not turn every ₹ into mojibake: UTF-8 wins when its valid multi-byte
    // sequences are at least as many as the bytes that fit none.
    final (valid, invalid) = _utf8Sequences(b);
    return valid > 0 && valid >= invalid ? utf8.decode(b, allowMalformed: true) : _windows1252(b);
  }
}

/// Valid UTF-8 multi-byte sequences in [b], and high bytes in none.
(int, int) _utf8Sequences(Uint8List b) {
  var valid = 0, invalid = 0;
  var i = 0;
  while (i < b.length) {
    final c = b[i];
    if (c < 0x80) {
      i++;
      continue;
    }
    final need = c >= 0xC2 && c <= 0xDF ? 1 : (c >= 0xE0 && c <= 0xEF ? 2 : (c >= 0xF0 && c <= 0xF4 ? 3 : 0));
    var ok = need > 0;
    for (var k = 1; ok && k <= need; k++) {
      if (i + k >= b.length || (b[i + k] & 0xC0) != 0x80) ok = false;
    }
    if (ok) {
      valid++;
      i += need + 1;
    } else {
      invalid++;
      i++;
    }
  }
  return (valid, invalid);
}

String _utf16(Uint8List b, int start, {required bool littleEndian}) {
  final units = Uint16List((b.length - start) ~/ 2);
  for (var i = 0; i < units.length; i++) {
    final at = start + 2 * i;
    units[i] = littleEndian ? b[at] | (b[at + 1] << 8) : (b[at] << 8) | b[at + 1];
  }
  // Code units as they are: a lone surrogate stays one (never throws).
  return String.fromCharCodes(units);
}

/// Windows-1252's 0x80–0x9F (the rest is Latin-1). Undefined bytes map to
/// U+FFFD.
const _cp1252High = [
  0x20AC, 0xFFFD, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0xFFFD, 0x017D, 0xFFFD,
  0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0xFFFD, 0x017E, 0x0178,
];

String _windows1252(Uint8List b) {
  final out = StringBuffer();
  for (final c in b) {
    out.writeCharCode(c >= 0x80 && c <= 0x9F ? _cp1252High[c - 0x80] : c);
  }
  return out.toString();
}

/// The delimiter of [text]: of [csvDelimiters], the one that splits the
/// most dated rows (a row of two or more fields with a date in one) among
/// the first lines, then the one with the longest run of consecutive rows
/// of one width, then the widest, then list order; comma when none splits
/// anything. Widths count fields before trailing empty ones are trimmed,
/// so a table whose debit and credit rows end in different empty cells
/// is still one width. Dated rows come first so a preamble of addresses
/// full of commas cannot beat the table's tabs.
String sniffDelimiter(String text) {
  var best = ',';
  (int, int, int) bestScore = (0, 0, 0);
  bool dated(List<String> r) =>
      r.length > 1 && r.any((f) => f.length <= 40 && (parseDateText(f) ?? parseDateText(f, order: DateOrder.monthFirst)) != null);
  for (final d in csvDelimiters) {
    final List<List<String>> rows;
    try {
      rows = parseDelimited(text, d, maxRowsToRead: _sniffLines, trimTrailing: false);
    } on StatementException {
      continue; // too wide to be this file's delimiter
    }
    final datedRows = rows.where(dated).length;
    var longest = 0, width = 0;
    var runStart = 0;
    for (var i = 1; i <= rows.length; i++) {
      if (i < rows.length && rows[i].length == rows[runStart].length) continue;
      if (rows[runStart].length > 1 && i - runStart > longest) {
        longest = i - runStart;
        width = rows[runStart].length;
      }
      runStart = i;
    }
    final score = (datedRows, longest, width);
    if (_better(score, bestScore)) {
      best = d;
      bestScore = score;
    }
  }
  return best;
}

bool _better((int, int, int) a, (int, int, int) b) =>
    a.$1 != b.$1 ? a.$1 > b.$1 : (a.$2 != b.$2 ? a.$2 > b.$2 : a.$3 > b.$3);

/// RFC 4180 fields of [text] split by [delimiter]. A quote opens a quoted
/// field only at a field's start (elsewhere it is a character); `""` inside
/// quotes is one quote; CRLF, LF and CR end rows outside quotes. An
/// unterminated quote runs to the end of the text. Trailing empty fields
/// are trimmed from each row (unless [trimTrailing] is false; the column
/// limit counts filled fields either way); blank lines stay as empty rows (they matter
/// to "skip a blank row"). Throws [StatementException] (`tooLarge`) past
/// [maxRows] or [maxColumns]; reads only [maxRowsToRead] rows when given.
List<List<String>> parseDelimited(String text, String delimiter, {int? maxRowsToRead, bool trimTrailing = true}) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false; // inside a quoted field
  var fieldStart = true;
  final d = delimiter.codeUnitAt(0);
  const quote = 0x22, cr = 0x0D, lf = 0x0A;

  void endField() {
    row.add(field.toString());
    field.clear();
    fieldStart = true;
    // A memory guard only; the limit is checked after trailing empty
    // fields are trimmed (Excel pads rows with commas).
    if (row.length > maxColumns * 50) throw const StatementException(StatementError.tooLarge);
  }

  bool endRow() {
    endField();
    var filled = row.length;
    while (filled > 0 && row[filled - 1].trim().isEmpty) {
      filled--;
    }
    if (filled > maxColumns) throw const StatementException(StatementError.tooLarge);
    if (trimTrailing) row.removeRange(filled, row.length);
    rows.add(row);
    row = <String>[];
    if (rows.length > maxRows) throw const StatementException(StatementError.tooLarge);
    return maxRowsToRead != null && rows.length >= maxRowsToRead;
  }

  var i = 0;
  final n = text.length;
  // A leading BOM left in decoded text is not part of the first cell.
  if (n > 0 && text.codeUnitAt(0) == 0xFEFF) i = 1;
  while (i < n) {
    final c = text.codeUnitAt(i);
    if (quoted) {
      if (c == quote) {
        if (i + 1 < n && text.codeUnitAt(i + 1) == quote) {
          field.writeCharCode(quote);
          i += 2;
          continue;
        }
        quoted = false;
        i++;
        continue;
      }
      field.writeCharCode(c);
      i++;
      continue;
    }
    if (c == quote && fieldStart) {
      quoted = true;
      fieldStart = false;
      i++;
      continue;
    }
    if (c == d) {
      endField();
      i++;
      continue;
    }
    if (c == cr || c == lf) {
      if (c == cr && i + 1 < n && text.codeUnitAt(i + 1) == lf) i++;
      i++;
      if (endRow()) return rows;
      continue;
    }
    // Spaces before an opening quote (`a, "b"`) keep it a quoted field.
    if (!(fieldStart && (c == 0x20) && i + 1 < n && text.codeUnitAt(i + 1) == quote)) {
      field.writeCharCode(c);
      fieldStart = false;
    }
    i++;
  }
  if (field.isNotEmpty || row.isNotEmpty || !fieldStart || quoted) endRow();
  return rows;
}

/// A CSV or TSV statement's bytes as a [Grid] of text cells: encoding and
/// delimiter found as above. Throws only [StatementException] (`tooLarge`:
/// past the row, column or [maxCells] caps).
Grid readCsv(List<int> bytes, {String? delimiter}) {
  final text = decodeStatementText(bytes);
  final d = delimiter ?? sniffDelimiter(text);
  final rows = parseDelimited(text, d);
  var cells = 0;
  for (final r in rows) {
    for (final f in r) {
      if (f.isNotEmpty && ++cells > maxCells) throw const StatementException(StatementError.tooLarge);
    }
  }
  return Grid(StatementFileKind.csv, [
    for (final r in rows) [for (final f in r) TextCell(f)],
  ]);
}
