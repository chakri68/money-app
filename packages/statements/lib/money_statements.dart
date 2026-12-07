/// Bank, card and wallet statements (F4): files read into a [Grid], the
/// header and column mapping, rows read and checked by code, and rows as
/// messages and readings for the ledger. Pure Dart; no IO beyond bytes; no
/// cell, narration or account digit is ever logged.
library;

export 'src/checks.dart';
export 'src/csv.dart';
export 'src/grid.dart';
export 'src/header.dart';
export 'src/keys.dart';
export 'src/mapping.dart';
export 'src/rows.dart';
export 'src/statement_row.dart';
export 'src/values.dart';
