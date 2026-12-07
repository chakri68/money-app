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

  /// The file is damaged or not what its first bytes say (a broken zip,
  /// compound file, workbook or XML).
  corrupt,

  /// A kind of file this build does not read: Excel 5/95 or older
  /// workbooks (BIFF5 and below), PDF until F4i.
  unsupportedFormat,

  /// The workbook is password-protected and no password was given.
  passwordRequired,

  /// The password does not open the workbook.
  wrongPassword,

  /// Password protection this build cannot open: standard (CryptoAPI)
  /// encryption of an older Excel, or an RC4/XOR-protected `.xls`. "Save an
  /// unprotected copy, or download it as CSV."
  unsupportedEncryption,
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

/// Most non-empty cells a spreadsheet reader takes (a cell cap besides
/// the row and column caps).
const maxCells = 2000000;

/// Most bytes a reader inflates from a zip (XLSX) in all.
const maxUncompressedBytes = 100 * 1024 * 1024;

/// Collects cells placed by (row, column), as spreadsheet readers find
/// them, into a [Grid]; enforces [maxRows], [maxColumns] and [maxCells]
/// (`tooLarge`). Empty cells are not stored.
final class GridBuilder {
  final Map<int, Map<int, Cell>> _rows = {};
  int _cells = 0;
  final int maxRowCount, maxColumnCount, maxCellCount;

  GridBuilder({this.maxRowCount = maxRows, this.maxColumnCount = maxColumns, this.maxCellCount = maxCells});

  int get cellCount => _cells;

  void set(int row, int column, Cell cell) {
    if (row < 0 || column < 0) throw const StatementException(StatementError.corrupt);
    if (cell.isEmpty && cell is TextCell) return;
    if (row >= maxRowCount || column >= maxColumnCount) throw const StatementException(StatementError.tooLarge);
    final r = _rows.putIfAbsent(row, () => {});
    if (!r.containsKey(column) && ++_cells > maxCellCount) throw const StatementException(StatementError.tooLarge);
    r[column] = cell;
  }

  Grid build(StatementFileKind kind, {bool date1904 = false}) {
    if (_rows.isEmpty) return Grid(kind, const [], date1904: date1904);
    final last = _rows.keys.reduce((a, b) => a > b ? a : b);
    return Grid(kind, [
      for (var r = 0; r <= last; r++)
        () {
          final cells = _rows[r];
          if (cells == null || cells.isEmpty) return const <Cell>[];
          final width = cells.keys.reduce((a, b) => a > b ? a : b) + 1;
          return [for (var c = 0; c < width; c++) cells[c] ?? Cell.empty];
        }(),
    ], date1904: date1904);
  }
}
