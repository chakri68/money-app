/// A statement file read into rows of cells, whatever its kind (CSV, XLS,
/// XLSX, HTML table, later PDF). Every reader produces a [Grid]; everything
/// after reading (header detection, mapping, checks, rows) works on grids.
library;

/// What kind of file a grid was read from. Part of the format signature.
enum StatementFileKind { csv, xls, xlsx, html, pdf }

/// One cell. A reader gives text, a spreadsheet number, or a date it knows
/// is a date (a date-styled spreadsheet cell).
sealed class Cell {
  const Cell();

  /// The cell as text, trimmed: what header detection and narrations see.
  String get text;

  bool get isEmpty => text.isEmpty;

  static const empty = TextCell('');
}

final class TextCell extends Cell {
  final String value;
  const TextCell(this.value);

  @override
  String get text => value.trim();

  @override
  bool operator ==(Object o) => o is TextCell && o.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'TextCell(${value.length} chars)';
}

/// A spreadsheet number (a double in the file). Money read from it must be
/// exact in paise (`amountFromNumber`); a date column's number is a
/// spreadsheet serial.
final class NumberCell extends Cell {
  final num value;
  const NumberCell(this.value);

  @override
  String get text {
    final v = value;
    if (v is int) return '$v';
    if (v.isFinite && v == v.truncateToDouble() && v.abs() < 1e15) return '${v.toInt()}';
    return '$v';
  }

  @override
  bool operator ==(Object o) => o is NumberCell && o.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'NumberCell';
}

/// A cell the reader knows is a date: a local calendar date (the time of
/// day is dropped). [format] is the source's number format, if any.
final class DateCell extends Cell {
  final int year, month, day;
  final String? format;
  const DateCell(this.year, this.month, this.day, {this.format});

  @override
  String get text =>
      '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object o) => o is DateCell && o.year == year && o.month == month && o.day == day;
  @override
  int get hashCode => Object.hash(year, month, day);
  @override
  String toString() => 'DateCell';
}

/// Rows of cells. Rows may differ in length; [cell] is [Cell.empty] past a
/// row's end. [date1904]: the workbook's date system for serials.
final class Grid {
  final StatementFileKind kind;
  final List<List<Cell>> rows;
  final bool date1904;

  const Grid(this.kind, this.rows, {this.date1904 = false});

  int get length => rows.length;

  Cell cell(int row, int column) {
    if (row < 0 || row >= rows.length) return Cell.empty;
    final r = rows[row];
    return column >= 0 && column < r.length ? r[column] : Cell.empty;
  }

  /// The widest row's length.
  int get width => rows.fold(0, (w, r) => r.length > w ? r.length : w);
}

/// Why a file or a mapping cannot be read. Carries a class and counts only:
/// never a cell's text (statements are never logged).
enum StatementError {
  /// Over the reader's limits (rows, columns, bytes).
  tooLarge,

  /// No header row with dated rows under it.
  noHeader,

  /// The mapping does not fit this file (a role is missing or repeated).
  badMapping,

  /// A saved mapping written by a newer build, or damaged.
  unknownMappingVersion,
}

final class StatementException implements Exception {
  final StatementError error;
  const StatementException(this.error);
  @override
  String toString() => 'StatementException(${error.name})';
}

/// Reader limits (plan §3.3).
const maxRows = 50000;
const maxColumns = 200;
