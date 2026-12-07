/// Bank, card and wallet statements (F4): files read into a [Grid], the
/// header and column mapping, rows read and checked by code, and rows as
/// messages and readings for the ledger. Pure Dart; no IO beyond bytes; no
/// cell, narration or account digit is ever logged.
library;

export 'src/agile.dart' show decryptAgile, isEncryptedPackage;
export 'src/biff.dart' show BiffBook, openXls, readBiffSheets, readXlsSheets;
export 'src/cfb.dart' show CompoundFile, isCfb;
export 'src/checks.dart';
export 'src/csv.dart';
export 'src/grid.dart';
export 'src/header.dart';
export 'src/html.dart' show readHtml, looksLikeHtml;
export 'src/keys.dart';
export 'src/mapping.dart';
export 'src/numfmt.dart';
export 'src/rows.dart';
export 'src/statement_row.dart';
export 'src/values.dart';
export 'src/workbook.dart';
export 'src/xlsx.dart' show readXlsxSheets, ZipReader, XlsxBook, isZip, cellRef, previewRows;
