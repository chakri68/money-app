/// Statement files into what the ledger stages (F4e, plan §3–4): pure Dart
/// over bytes, run on a worker isolate (`runOffUi`) by
/// `StatementImportService`. No platform, no ledger, no logging: a file's
/// cells, narrations, account digits and its password never leave memory
/// here. Every value crossing the isolate is a plain, sendable object.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:money_ingestion/money_ingestion.dart' show Region, accountIdFor;
import 'package:money_statements/money_statements.dart';
import 'package:money_storage/money_storage.dart' show StatementImportMode, StatementRowInput, StatementDateColumn;

/// How many lines a preview shows (the mapping screen's table, F4f).
const statementPreviewLines = 30;

/// Why a statement could not be read: the reader's error class only
/// ([StatementError] name), never a cell, a password or a file name.
final class StatementReadFailed implements Exception {
  const StatementReadFailed(this.error);
  final String error;

  @override
  String toString() => 'StatementReadFailed($error)';
}

/// What a picked file looks like, for the mapping screen (F4f): its kind,
/// sheets, the header row found and the mapping suggested, and the first
/// lines as text (in memory only: shown, never stored or logged).
final class StatementPreview {
  const StatementPreview({
    required this.kind,
    required this.sheetNames,
    required this.sheet,
    required this.wasEncrypted,
    this.headerRow,
    this.mappingJson,
    this.proved = false,
    this.dateOrderAmbiguous = false,
    this.directionNeedsConfirm = false,
    this.suggestedLast4,
    this.lines = const [],
  });

  /// `StatementFileKind.name`.
  final String kind;
  final List<String> sheetNames;
  final int sheet;
  final bool wasEncrypted;

  /// The header row found, or null (the owner picks it).
  final int? headerRow;

  /// The suggested mapping (`StatementMapping.toJson()` encoded), or null.
  final String? mappingJson;
  final bool proved;
  final bool dateOrderAmbiguous;
  final bool directionNeedsConfirm;

  /// The account's last 4 the lines above the header suggest.
  final String? suggestedLast4;

  /// The first [statementPreviewLines] lines, each cell as text.
  final List<List<String>> lines;

  @override
  String toString() => 'StatementPreview($kind, ${lines.length} lines)';
}

/// Reads [bytes] for the mapping screen. [password] opens a protected
/// workbook (memory only); [convention] is the balance convention the
/// suggestion assumes (from the account's type, or the owner).
/// Throws [StatementReadFailed] with the reader's error class.
StatementPreview previewStatement(
  Uint8List bytes, {
  String? password,
  int? sheet,
  required BalanceConvention convention,
}) {
  final file = _read(bytes, password: password, sheet: sheet);
  final grid = file.grid;
  final header = detectHeaderRow(grid);
  MappingSuggestion? suggestion;
  String? last4;
  if (header != null) {
    suggestion = suggestMapping(grid, header, convention: convention);
    last4 = readPreamble(grid, header).last4;
  }
  return StatementPreview(
    kind: file.kind.name,
    sheetNames: file.sheetNames,
    sheet: file.sheet,
    wasEncrypted: file.wasEncrypted,
    headerRow: header,
    mappingJson: suggestion == null ? null : jsonEncode(suggestion.mapping.toJson()),
    proved: suggestion?.proved ?? false,
    dateOrderAmbiguous: suggestion?.dateOrderAmbiguous ?? false,
    directionNeedsConfirm: suggestion?.directionNeedsConfirm ?? false,
    suggestedLast4: last4,
    lines: [
      for (var r = 0; r < grid.length && r < statementPreviewLines; r++) [for (final c in grid.rows[r]) c.text],
    ],
  );
}

/// What the owner confirmed for one import (F4f's confirm card): the file
/// (with its password, if any: memory only), the sheet and header row, the
/// mapping (with its balance convention and direction confirmation), and
/// the account: institution (required: F4c R1) and last 4, its type, and
/// which date column dates the rows (R4).
final class StatementImportRequest {
  const StatementImportRequest({
    required this.bytes,
    this.password,
    this.sheet,
    required this.headerRow,
    required this.mappingJson,
    required this.institutionId,
    required this.accountMask,
    required this.accountType,
    required this.formatName,
    this.dateColumn = StatementDateColumn.transaction,
    this.importAnyway = false,
  });

  final Uint8List bytes;
  final String? password;
  final int? sheet;
  final int headerRow;
  final String mappingJson;
  final String institutionId;
  final String accountMask;

  /// `AccountType.name`: bank, card or wallet.
  final String accountType;
  final String formatName;
  final StatementDateColumn dateColumn;

  /// The owner saw the overlap with earlier imports and imports anyway.
  final bool importAnyway;

  /// Never prints the password, the bytes or the account.
  @override
  String toString() => 'StatementImportRequest(${bytes.length} bytes)';
}

/// A file read and checked with a confirmed mapping, before its rows are
/// keyed for a saved format ([rowsFor]).
final class ReadStatement {
  const ReadStatement({
    required this.signature,
    required this.kind,
    required this.mode,
    required this.table,
    required this.checks,
    required this.order,
    required this.period,
  });

  /// The file shape's signature (`formatSignature`): header cells and kind.
  final String signature;
  final StatementFileKind kind;
  final ImportMode mode;
  final StatementTable table;
  final StatementChecks checks;
  final RowOrder? order;

  /// The first and last day of the rows.
  final (Day, Day)? period;

  StatementImportMode get importMode =>
      mode == ImportMode.checked ? StatementImportMode.checked : StatementImportMode.matchOnly;

  /// The checks as saved on the import: counts and flags only (storage
  /// refuses anything else, F4d review M5).
  String get checksJson => jsonEncode({
    'v': 1,
    'rows': table.rows.length,
    'issues': table.issues.length,
    'zeroRows': table.zeroRows,
    'continuity': checks.continuity.passed ? 1 : (checks.continuity.failed ? -1 : 0),
    'totals': checks.totals == null ? 0 : (checks.totals!.passed ? 1 : (checks.totals!.failed ? -1 : 0)),
    'shapeProblems': checks.shape.problems.length,
    'directionUnconfirmed': checks.directionUnconfirmed,
  });
}

/// Reads and checks [r]'s file with its confirmed mapping. [today] bounds
/// the dates (none after it). Throws [StatementReadFailed] for a file the
/// readers refuse or a mapping that is not one.
ReadStatement readForImport(StatementImportRequest r, {required DateTime today, Region? region}) {
  if (r.institutionId.trim().isEmpty) throw const StatementReadFailed('institutionRequired');
  if (r.accountMask.trim().isEmpty) throw const StatementReadFailed('accountRequired');
  final file = _read(r.bytes, password: r.password, sheet: r.sheet);
  final grid = file.grid;
  if (r.headerRow < 0 || r.headerRow >= grid.length) throw const StatementReadFailed('badHeaderRow');
  final StatementMapping mapping;
  try {
    mapping = StatementMapping.fromJson(jsonDecode(r.mappingJson) as Map<String, Object?>);
  } on Object {
    throw const StatementReadFailed('badMapping');
  }
  final StatementTable table;
  try {
    table = readRows(grid, r.headerRow, mapping, region: region);
  } on StatementException catch (e) {
    throw StatementReadFailed(e.error.name);
  }
  final checks = checkStatement(table, mapping: mapping, today: Day(today.year, today.month, today.day));
  final days = [for (final x in table.rows) x.day]..sort();
  return ReadStatement(
    signature: formatSignature(grid.kind, grid.rows[r.headerRow]),
    kind: grid.kind,
    mode: checks.mode,
    table: table,
    checks: checks,
    order: checks.continuity.order,
    period: days.isEmpty ? null : (days.first, days.last),
  );
}

/// [read]'s rows as the ledger stages them, for saved format [formatId]
/// (its reader) of the account [institutionId] / [accountMask] (fixed per
/// format, F4c R1), oldest first. Each row's key is checked (M5): a
/// `stmt:` id of 32 lowercase hex characters, made from this account, and
/// unique in the file; otherwise [StatementReadFailed] (`badKeys`).
List<StatementRowInput> rowsFor(
  ReadStatement read, {
  required int formatId,
  required String formatName,
  required String institutionId,
  required String accountMask,
  Region? region,
}) {
  final rows = read.table.rows;
  final built = statementRows(
    rows: rows,
    formatId: '$formatId',
    formatName: formatName,
    institutionId: institutionId,
    accountLast4: accountMask,
    mode: read.mode,
    order: read.order,
    region: region,
  );
  final expected = rowKeys(accountIdFor(institutionId, accountMask), rows, order: read.order);
  final seen = <String>{};
  for (var i = 0; i < built.length; i++) {
    final id = built[i].$1.id;
    if (!_key.hasMatch(id) || id != statementMessageId(expected[i]) || !seen.add(id)) {
      throw const StatementReadFailed('badKeys');
    }
  }
  final out = [
    for (var i = 0; i < rows.length; i++)
      StatementRowInput(
        message: built[i].$1,
        reading: built[i].$2,
        balanceMinor: rows[i].balanceMinor,
        valueDay: rows[i].valueDay?.noon,
      ),
  ];
  // Oldest first (storage keeps the order within a day, D6d).
  final order = chronologicalOrder(rows, read.order ?? dateOrderOfRows(rows));
  return [for (final i in order) out[i]];
}

final _key = RegExp(r'^stmt:[0-9a-f]{32}$');

StatementFile _read(Uint8List bytes, {String? password, int? sheet}) {
  try {
    return readStatementFile(bytes, password: password, sheet: sheet);
  } on StatementException catch (e) {
    throw StatementReadFailed(e.error.name);
  } on Object catch (e) {
    // A reader's bug must not surface as an unexpected error (F4b review):
    // its class only.
    throw StatementReadFailed('corrupt:${e.runtimeType}');
  }
}
