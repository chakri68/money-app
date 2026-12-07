/// Any statement file's bytes to one [Grid]: the kind is sniffed from the
/// bytes (never the name or MIME type), password-protected workbooks are
/// decrypted in memory, and of a workbook's sheets the one holding the
/// statement's table is chosen (plan §3.1–3.3).
library;

import 'dart:typed_data';

import 'agile.dart';
import 'biff.dart';
import 'cfb.dart';
import 'csv.dart';
import 'grid.dart';
import 'header.dart' show detectHeaderRow, suggestMapping;
import 'mapping.dart' show BalanceConvention;
import 'rows.dart' show readRows;
import 'values.dart' show parseDateText;
import 'html.dart';
import 'xlsx.dart';

/// What the first bytes of a file say it is.
enum SniffedKind {
  /// A compound file: an `.xls` workbook, or a password-protected `.xlsx`.
  compound,
  xlsx,
  html,
  pdf,
  text,
}

/// The kind of [bytes]: `D0 CF 11 E0` compound, `PK\x03\x04` zip,
/// `%PDF`, an HTML table (after a BOM and whitespace), else text.
SniffedKind sniffStatement(List<int> bytes) {
  if (isCfb(bytes)) return SniffedKind.compound;
  if (isZip(bytes)) return SniffedKind.xlsx;
  if (bytes.length >= 4 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46) return SniffedKind.pdf;
  if (looksLikeHtml(bytes)) return SniffedKind.html;
  return SniffedKind.text;
}

/// A read statement file.
final class StatementFile {
  final Grid grid;

  /// Which sheet was read, of the workbook's [sheetNames] (one unnamed
  /// sheet for CSV and HTML).
  final int sheet;
  final List<String> sheetNames;

  /// The workbook was password-protected (and opened with the password).
  final bool wasEncrypted;

  const StatementFile(this.grid, {this.sheet = 0, this.sheetNames = const [''], this.wasEncrypted = false});

  int get sheetCount => sheetNames.length;
  StatementFileKind get kind => grid.kind;
}

/// Whether a compound file needs a password: an encrypted `.xlsx`.
bool needsPassword(List<int> bytes) => isCfb(bytes) && isEncryptedPackage(CompoundFile.parse(bytes));

/// [bytes] read into a grid. [password] opens a protected `.xlsx`; it is
/// used in memory only and never kept, logged or put in an error. Of a
/// workbook, [sheet] (an index into [StatementFile.sheetNames]) is read
/// when given ("Use another sheet" in the mapping screen), else the sheet
/// whose first rows read the most statement rows; only that sheet is read
/// in full.
///
/// Throws [StatementException]: `passwordRequired` / `wrongPassword` /
/// `unsupportedEncryption` / `encryptionTooSlow` for protected files,
/// `unsupportedFormat` for Excel 5/95 or older and for PDF (F4i),
/// `noSuchSheet`, `corrupt`, `tooLarge`.
StatementFile readStatementFile(List<int> bytes, {String? password, int? sheet}) {
  final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  switch (sniffStatement(b)) {
    case SniffedKind.compound:
      final cf = CompoundFile.parse(b);
      if (isEncryptedPackage(cf)) {
        if (password == null || password.isEmpty) throw const StatementException(StatementError.passwordRequired);
        final inner = decryptAgile(cf, password);
        // Inside is an ordinary `.xlsx` (or, rarely, a binary `.xlsb`: unsupported).
        if (!isZip(inner)) throw const StatementException(StatementError.unsupportedFormat);
        final book = XlsxBook(inner);
        return _choose([for (final s in book.sheets) (s.$1, s.$3)], book.preview, book.read, sheet, encrypted: true);
      }
      final book = openXls(cf);
      return _choose([for (final s in book.sheets) (s.$1, s.$3)], (i) => book.read(i, previewRows: previewRows), book.read, sheet);
    case SniffedKind.xlsx:
      final book = XlsxBook(b);
      return _choose([for (final s in book.sheets) (s.$1, s.$3)], book.preview, book.read, sheet);
    case SniffedKind.html:
      if (sheet != null && sheet != 0) throw const StatementException(StatementError.noSuchSheet);
      return StatementFile(readHtml(b));
    case SniffedKind.pdf:
      throw const StatementException(StatementError.unsupportedFormat);
    case SniffedKind.text:
      if (sheet != null && sheet != 0) throw const StatementException(StatementError.noSuchSheet);
      return StatementFile(readCsv(b));
  }
}

/// How many statement rows a sheet's first rows read: the rows a
/// suggested mapping reads under its header, else its dated rows, else 0
/// (F4b review I5: a summary sheet with one dated line loses to the
/// transactions).
int sheetScore(Grid preview) {
  final h = detectHeaderRow(preview);
  if (h == null) return 0;
  final s = suggestMapping(preview, h, convention: BalanceConvention.held);
  if (s != null) {
    final n = readRows(preview, h, s.mapping).rows.length;
    if (n > 0) return n;
  }
  var dated = 0;
  for (var r = h + 1; r < preview.length; r++) {
    if (preview.rows[r].any((c) => c is DateCell || (c is TextCell && parseDateText(c.text) != null))) dated++;
  }
  return dated;
}

/// The sheet to read: [requested], else the best-scoring preview
/// (visible sheets first on ties, then the earlier one); read in full.
StatementFile _choose(
  List<(String name, bool visible)> sheets,
  Grid Function(int) preview,
  Grid Function(int) read,
  int? requested, {
  bool encrypted = false,
}) {
  if (sheets.isEmpty) throw const StatementException(StatementError.corrupt);
  final names = [for (final s in sheets) s.$1];
  if (requested != null) {
    if (requested < 0 || requested >= sheets.length) throw const StatementException(StatementError.noSuchSheet);
    return StatementFile(read(requested), sheet: requested, sheetNames: names, wasEncrypted: encrypted);
  }
  var best = 0;
  (int, int) bestScore = (-1, -1);
  for (var i = 0; i < sheets.length; i++) {
    final score = (sheetScore(preview(i)), sheets[i].$2 ? 1 : 0);
    if (score.$1 > bestScore.$1 || (score.$1 == bestScore.$1 && score.$2 > bestScore.$2)) {
      best = i;
      bestScore = score;
    }
  }
  return StatementFile(read(best), sheet: best, sheetNames: names, wasEncrypted: encrypted);
}
