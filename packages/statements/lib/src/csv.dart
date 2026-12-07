/// CSV and TSV statements: the text's encoding, its delimiter, and RFC 4180
/// fields (quotes, doubled quotes, newlines inside quotes) into a [Grid].
library;

import 'dart:convert';
import 'dart:typed_data';

import 'grid.dart';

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
    return _windows1252(b);
  }
}

String _utf16(Uint8List b, int start, {required bool littleEndian}) {
  final units = <int>[];
  for (var i = start; i + 1 < b.length; i += 2) {
    units.add(littleEndian ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1]);
  }
  // Lone surrogates become U+FFFD rather than throwing.
  final out = StringBuffer();
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF && i + 1 < units.length && units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF) {
      out.writeCharCode(0x10000 + ((u - 0xD800) << 10) + (units[i + 1] - 0xDC00));
      i++;
    } else if (u >= 0xD800 && u <= 0xDFFF) {
      out.writeCharCode(0xFFFD);
    } else {
      out.writeCharCode(u);
    }
  }
  return out.toString();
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

/// The delimiter of [text]: of [csvDelimiters], the one giving the most rows
/// of one equal width (wider than one cell) among the first lines; ties go
/// to the wider table, then to list order. Comma when none splits anything.
String sniffDelimiter(String text) {
  var best = ',';
  var bestCount = 0;
  var bestWidth = 0;
  for (final d in csvDelimiters) {
    final List<List<String>> rows;
    try {
      rows = parseDelimited(text, d, maxRowsToRead: _sniffLines);
    } on StatementException {
      continue; // too wide to be this file's delimiter
    }
    final counts = <int, int>{};
    for (final r in rows) {
      if (r.length > 1) counts[r.length] = (counts[r.length] ?? 0) + 1;
    }
    var count = 0, width = 0;
    counts.forEach((w, c) {
      if (c > count || (c == count && w > width)) {
        count = c;
        width = w;
      }
    });
    if (count > bestCount || (count == bestCount && count > 0 && width > bestWidth)) {
      best = d;
      bestCount = count;
      bestWidth = width;
    }
  }
  return best;
}

/// RFC 4180 fields of [text] split by [delimiter]. A quote opens a quoted
/// field only at a field's start (elsewhere it is a character); `""` inside
/// quotes is one quote; CRLF, LF and CR end rows outside quotes. An
/// unterminated quote runs to the end of the text. Trailing empty fields
/// are trimmed from each row; blank lines stay as empty rows (they matter
/// to "skip a blank row"). Throws [StatementException] (`tooLarge`) past
/// [maxRows] or [maxColumns]; reads only [maxRowsToRead] rows when given.
List<List<String>> parseDelimited(String text, String delimiter, {int? maxRowsToRead}) {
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
    if (row.length > maxColumns) throw const StatementException(StatementError.tooLarge);
  }

  bool endRow() {
    endField();
    while (row.isNotEmpty && row.last.trim().isEmpty) {
      row.removeLast();
    }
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
/// delimiter found as above. Throws only [StatementException] (`tooLarge`).
Grid readCsv(List<int> bytes, {String? delimiter}) {
  final text = decodeStatementText(bytes);
  final d = delimiter ?? sniffDelimiter(text);
  final rows = parseDelimited(text, d);
  return Grid(StatementFileKind.csv, [
    for (final r in rows) [for (final f in r) TextCell(f)],
  ]);
}
