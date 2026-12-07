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

  /// Cells a spreadsheet reader dropped past [maxColumns] (a stray value
  /// far to the right), counted so the preview can say so.
  final int droppedCells;

  /// The lines (grid rows) that lost a cell past [maxColumns], ascending.
  /// A line under the header among them is a shape problem: a value of
  /// the table may be gone (F4b re-review Minor 1).
  final List<int> droppedLines;

  /// The sheet row (0-based) of each grid line, when they differ (a long
  /// run of blank rows collapsed to one); null when line = sheet row.
  final List<int>? _sheetRows;

  const Grid(this.kind, this.rows,
      {this.date1904 = false, this.droppedCells = 0, this.droppedLines = const [], List<int>? sheetRows})
      : _sheetRows = sheetRows;

  int get length => rows.length;

  /// The sheet row (0-based) grid [line] came from, for messages such as
  /// "Row 37" (add 1 for the spreadsheet's own numbering).
  int sheetRowOf(int line) {
    final m = _sheetRows;
    return m != null && line >= 0 && line < m.length ? m[line] : line;
  }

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
  /// Over the reader's limits (rows, cells, bytes).
  tooLarge,

  /// The password protection's key stretching is set far past Office's
  /// (a spin count over [maxSpinCount]): opening it would take minutes on
  /// a phone. "Save it again with a password in Excel, or download it as
  /// CSV."
  encryptionTooSlow,

  /// The caller asked for a sheet the workbook does not have.
  noSuchSheet,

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
const maxCells = 600000;

/// Most bytes a reader inflates from a zip (XLSX) in all: a 50k-row
/// statement's XML is perhaps 15–25 MB.
const maxUncompressedBytes = 32 * 1024 * 1024;

/// Most hash iterations accepted when opening a protected workbook
/// (Office uses 100,000; the format allows 10M, which would take minutes
/// on a phone per attempt).
const maxSpinCount = 1000000;

/// The last row index a spreadsheet can have (Excel: 1,048,576 rows).
const _maxSheetRow = 1048576;

/// Collects cells placed by (row, column), as spreadsheet readers find
/// them, into a [Grid]. Caps: [maxRowCount] rows holding something and
/// [maxCellCount] cells (`tooLarge`); a cell past [maxColumnCount] is
/// dropped and counted (a stray value far to the right must not refuse
/// the file; no statement has 200 columns). Runs of more than 100 empty
/// rows are kept as one (a stray value far below does not allocate a
/// million rows; blank rows mean nothing to the readers). Empty text
/// cells are not stored.
final class GridBuilder {
  final Map<int, Map<int, Cell>> _rows = {};
  final Set<int> _droppedRows = {};
  int _cells = 0, _dropped = 0;
  final int maxRowCount, maxColumnCount, maxCellCount;

  GridBuilder({this.maxRowCount = maxRows, this.maxColumnCount = maxColumns, this.maxCellCount = maxCells});

  int get cellCount => _cells;

  void set(int row, int column, Cell cell) {
    if (row < 0 || column < 0 || row >= _maxSheetRow) throw const StatementException(StatementError.corrupt);
    if (cell.isEmpty && cell is TextCell) return;
    final r = _rows[row] ?? (_rows.length >= maxRowCount ? throw const StatementException(StatementError.tooLarge) : (_rows[row] = {}));
    if (column >= maxColumnCount) {
      // Kept as a (possibly empty) row so its line can be reported.
      _dropped++;
      _droppedRows.add(row);
      return;
    }
    if (!r.containsKey(column) && ++_cells > maxCellCount) throw const StatementException(StatementError.tooLarge);
    r[column] = cell;
  }

  /// Cells dropped so far past the column cap.
  int get droppedCount => _dropped;

  /// [n] more cells dropped on sheet [row] (a reader that stops placing a
  /// row's cells at the column cap).
  void dropped(int row, int n) {
    if (n <= 0) return;
    if (!_rows.containsKey(row)) {
      if (_rows.length >= maxRowCount) throw const StatementException(StatementError.tooLarge);
      _rows[row] = {};
    }
    _dropped += n;
    _droppedRows.add(row);
  }

  Grid build(StatementFileKind kind, {bool date1904 = false}) {
    if (_rows.isEmpty) return Grid(kind, const [], date1904: date1904, droppedCells: _dropped);
    final keys = _rows.keys.toList()..sort();
    final out = <List<Cell>>[];
    final sheetRows = <int>[];
    final droppedLines = <int>[];
    var collapsed = false;
    var next = 0;
    for (final r in keys) {
      final gap = r - next;
      // Keep short gaps as they are (line numbers stay the sheet's); a long
      // one collapses to a single blank row, and the line map remembers
      // where each line came from.
      if (gap > 100) {
        collapsed = true;
        out.add(const <Cell>[]);
        sheetRows.add(next);
      } else {
        for (var i = 0; i < gap; i++) {
          out.add(const <Cell>[]);
          sheetRows.add(next + i);
        }
      }
      final cells = _rows[r]!;
      if (_droppedRows.contains(r)) droppedLines.add(out.length);
      final width = cells.isEmpty ? 0 : cells.keys.reduce((a, b) => a > b ? a : b) + 1;
      out.add([for (var c = 0; c < width; c++) cells[c] ?? Cell.empty]);
      sheetRows.add(r);
      next = r + 1;
    }
    return Grid(kind, out,
        date1904: date1904, droppedCells: _dropped, droppedLines: droppedLines, sheetRows: collapsed ? sheetRows : null);
  }
}
