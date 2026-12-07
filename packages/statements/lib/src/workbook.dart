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
import 'header.dart' show detectHeaderRow;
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

  /// Which sheet was chosen, of how many (1 and 1 for CSV and HTML).
  final int sheet, sheetCount;

  /// The workbook was password-protected (and opened with the password).
  final bool wasEncrypted;

  const StatementFile(this.grid, {this.sheet = 0, this.sheetCount = 1, this.wasEncrypted = false});

  StatementFileKind get kind => grid.kind;
}

/// Whether a compound file needs a password: an encrypted `.xlsx`.
bool needsPassword(List<int> bytes) => isCfb(bytes) && isEncryptedPackage(CompoundFile.parse(bytes));

/// [bytes] read into a grid. [password] opens a protected `.xlsx`; it is
/// used in memory only and never kept, logged or put in an error.
///
/// Throws [StatementException]: `passwordRequired` / `wrongPassword` /
/// `unsupportedEncryption` for protected files, `unsupportedFormat` for
/// Excel 5/95 or older and for PDF (F4i), `corrupt`, `tooLarge`.
StatementFile readStatementFile(List<int> bytes, {String? password}) {
  final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  switch (sniffStatement(b)) {
    case SniffedKind.compound:
      final cf = CompoundFile.parse(b);
      if (isEncryptedPackage(cf)) {
        if (password == null || password.isEmpty) throw const StatementException(StatementError.passwordRequired);
        final inner = decryptAgile(cf, password);
        // Inside is an ordinary `.xlsx` (or, rarely, a binary `.xlsb`: unsupported).
        if (!isZip(inner)) throw const StatementException(StatementError.unsupportedFormat);
        final f = _pick(readXlsxSheets(inner));
        return StatementFile(f.grid, sheet: f.sheet, sheetCount: f.sheetCount, wasEncrypted: true);
      }
      return _pick(readXlsSheets(cf));
    case SniffedKind.xlsx:
      return _pick(readXlsxSheets(b));
    case SniffedKind.html:
      return StatementFile(readHtml(b));
    case SniffedKind.pdf:
      throw const StatementException(StatementError.unsupportedFormat);
    case SniffedKind.text:
      return StatementFile(readCsv(b));
  }
}

/// Of a workbook's sheets, the one with the statement's table: the first
/// visible sheet with a header row and dated rows under it, else the
/// first hidden one with them, else the visible sheet with the most cells.
StatementFile _pick(List<(Grid, bool visible)> sheets) {
  if (sheets.isEmpty) throw const StatementException(StatementError.corrupt);
  int? found;
  for (final visible in [true, false]) {
    for (var i = 0; i < sheets.length && found == null; i++) {
      if (sheets[i].$2 == visible && detectHeaderRow(sheets[i].$1) != null) found = i;
    }
  }
  if (found == null) {
    var most = -1;
    for (var i = 0; i < sheets.length; i++) {
      final n = sheets[i].$1.rows.fold(0, (s, r) => s + r.where((c) => !c.isEmpty).length);
      if (sheets[i].$2 && n > most) {
        most = n;
        found = i;
      }
    }
    found ??= 0;
  }
  return StatementFile(sheets[found].$1, sheet: found, sheetCount: sheets.length);
}
