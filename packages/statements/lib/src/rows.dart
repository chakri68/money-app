/// A mapped grid read into statement rows (plan §3.4): direction in its
/// four shapes, multi-line narrations, opening and closing lines, zero
/// rows, and the footer that ends the table.
library;

import 'package:money_ingestion/money_ingestion.dart' show Direction, Region, india;

import 'grid.dart';
import 'header.dart' show isHeaderRow, moneyRolesFromHeaders;
import 'mapping.dart';
import 'values.dart';

/// One payment line of a statement, read by code from mapped cells.
final class StatementRow {
  /// The grid row it starts on (0-based), for messages ("Row 37").
  final int line;
  final Day day;
  final Day? valueDay;
  final Direction direction;

  /// Positive paise.
  final int amountMinor;

  /// The balance after this row (negative when overdrawn), when the file
  /// has a balance column.
  final int? balanceMinor;

  /// The narration, continuation lines joined with a space, whitespace
  /// collapsed.
  final String narration;

  /// The reference column's text, as written (D7 decides if it is one).
  final String? referenceCell;

  const StatementRow({
    required this.line,
    required this.day,
    this.valueDay,
    required this.direction,
    required this.amountMinor,
    this.balanceMinor,
    this.narration = '',
    this.referenceCell,
  });

  /// Money in positive, money out negative.
  int get signedMinor => direction == Direction.credit ? amountMinor : -amountMinor;

  StatementRow withNarration(String n) => StatementRow(
        line: line,
        day: day,
        valueDay: valueDay,
        direction: direction,
        amountMinor: amountMinor,
        balanceMinor: balanceMinor,
        narration: n,
        referenceCell: referenceCell,
      );
}

/// Why a line under the header could not be read as a row.
enum RowProblem {
  /// The date cell is filled but not a date in the column's order.
  badDate,

  /// A line with an amount and no date (an empty date cell, or a label),
  /// where the mapping does not take the date above.
  noDate,

  /// An amount or balance cell is not an exact amount.
  badAmount,

  /// Both money out and money in are filled.
  bothDirections,

  /// No Dr/Cr marker where the shape needs one.
  noDirection,

  /// An opening/closing balance line ("Balance B/F") between rows with its
  /// figure in a money column: neither a payment nor the statement's
  /// opening or closing balance.
  balanceLineMidTable,

  /// A dated, amounted line after the table ended (a footer cut the table
  /// short: likely a broken date above it).
  afterEnd,
}

final class RowIssue {
  final int line;
  final RowProblem problem;
  const RowIssue(this.line, this.problem);
  @override
  bool operator ==(Object o) => o is RowIssue && o.line == line && o.problem == problem;
  @override
  int get hashCode => Object.hash(line, problem);
  @override
  String toString() => 'RowIssue($line, ${problem.name})';
}

/// What the table under the header held.
final class StatementTable {
  final List<StatementRow> rows;

  /// From an "Opening balance" line (not a row), if any.
  final int? printedOpening;

  /// From a "Closing balance" line, if any.
  final int? printedClosing;

  /// An unlabelled dated line with a balance and no amount before the
  /// first row, and one after the last row. Which of them is the opening
  /// depends on the file's order (newest first: the one after), so the
  /// continuity check decides.
  final int? leadingBalance, trailingBalance;

  /// Dated lines with no amount (or zero): skipped, counted.
  final int zeroRows;

  /// Lines that continued a narration.
  final int continuationLines;

  /// Lines that repeated the header (a page break): skipped.
  final int repeatedHeaders;

  /// Lines of the table (under the header, before its end) that lost a
  /// cell past the column cap: a value of the table may be gone.
  final List<int> droppedCellLines;

  /// Rows whose direction came from a bare sign (a signed amount with no
  /// Dr/Cr marker): their direction rests on the balance convention.
  final int bareSignRows;

  /// The mapping's money columns are the ones the header row's own words
  /// name (`moneyRolesFromHeaders`), worked out here from the file, never
  /// taken from the caller. When false, directions rest on the balance
  /// convention and need the owner's confirmation.
  final bool moneyFromHeaders;
  final List<RowIssue> issues;

  /// The grid row that ended the table (a footer), or the grid's length.
  final int endLine;

  const StatementTable({
    required this.rows,
    this.printedOpening,
    this.printedClosing,
    this.leadingBalance,
    this.trailingBalance,
    this.zeroRows = 0,
    this.continuationLines = 0,
    this.repeatedHeaders = 0,
    this.bareSignRows = 0,
    this.droppedCellLines = const [],
    this.moneyFromHeaders = true,
    this.issues = const [],
    required this.endLine,
  });

  /// First and last day among the rows, or null with no rows.
  (Day, Day)? get period {
    if (rows.isEmpty) return null;
    var lo = rows.first.day, hi = rows.first.day;
    for (final r in rows) {
      if (r.day.compareTo(lo) < 0) lo = r.day;
      if (r.day.isAfter(hi)) hi = r.day;
    }
    return (lo, hi);
  }
}

final _separators = RegExp(r'^[\s*\-=_~.|+]*$');
final _spaces = RegExp(r'\s+');

String collapse(String s) => s.replaceAll(_spaces, ' ').trim();

/// A header or label cell lower-cased with whitespace collapsed.
String normalizeHeader(String s) => collapse(s.toLowerCase());

/// A row's cells normalised, trailing empty cells dropped.
List<String> normalizedCells(List<Cell> row) {
  final cells = [for (final c in row) normalizeHeader(c.text)];
  while (cells.isNotEmpty && cells.last.isEmpty) {
    cells.removeLast();
  }
  return cells;
}

List<RegExp> _compile(List<String> phrases) => [for (final p in phrases) RegExp(p, caseSensitive: false)];

/// The rows of [grid] under [headerRow], read with [mapping]. Never
/// throws for bad cells: they become [RowIssue]s, and a line with an
/// amount is never dropped silently. Throws [StatementException]
/// (`badMapping`) when [mapping] is not valid.
StatementTable readRows(Grid grid, int headerRow, StatementMapping mapping, {Region? region}) {
  if (!mapping.isValid) throw const StatementException(StatementError.badMapping);
  final r = region ?? india;
  final openingWords = _compile(r.statementOpeningPhrases);
  final closingWords = _compile(r.statementClosingPhrases);
  final totalWords = _compile(r.statementTotalPhrases);
  final dateCol = mapping.columnOf(ColumnRole.date)!;
  final valueCol = mapping.columnOf(ColumnRole.valueDate);
  final narrCols = mapping.columnsOf(ColumnRole.narration);
  final refCol = mapping.columnOf(ColumnRole.reference);
  final balCol = mapping.columnOf(ColumnRole.balance);
  final outCol = mapping.columnOf(ColumnRole.moneyOut);
  final inCol = mapping.columnOf(ColumnRole.moneyIn);
  final amtCol = mapping.columnOf(ColumnRole.amount);
  final drCrCol = mapping.columnOf(ColumnRole.drCr);
  final moneyCols = [?outCol, ?inCol, ?amtCol];
  final header = headerRow < grid.length ? normalizedCells(grid.rows[headerRow]) : const <String>[];
  Iterable<Cell> column(int c) sync* {
    for (var i = headerRow + 1; i < grid.length; i++) {
      yield grid.cell(i, c);
    }
  }

  final dateSerials = bareSerialColumn(column(dateCol));
  final valueSerials = valueCol != null && bareSerialColumn(column(valueCol));

  final rows = <StatementRow>[];
  final issues = <RowIssue>[];
  int? opening, closing;
  final balanceOnly = <(int rowsBefore, int value)>[];
  var zero = 0, continuation = 0, repeated = 0;
  var end = grid.length;
  var ended = false;
  var lastWasIssue = false;
  Day? lastDay;
  // The line directly above was a good row (or continued one).
  var prevWasRow = false;
  var bareSigns = 0;
  // Opening/closing lines met after the first row: they count only when no
  // row follows them (D: "before the first row or after the last").
  final pendingPhrases = <({int line, bool opening, int value, bool fromBalance, int rowsBefore})>[];

  String narrationAt(int line) => collapse(narrCols.map((c) => grid.cell(line, c).text).where((t) => t.isNotEmpty).join(' '));

  bool lineBlank(int line) => grid.rows[line].every((c) => _separators.hasMatch(c.text));

  bool hasAmount(int line) {
    for (final c in moneyCols) {
      final a = readAmount(grid.cell(line, c));
      if (a is AmountOk && a.value.minor != 0) return true;
    }
    return false;
  }

  /// Only narration columns (and the reference column) hold text, so the
  /// line continues the previous line's narration.
  bool onlyNarration(int line) {
    final row = grid.rows[line];
    var any = false;
    for (var c = 0; c < row.length; c++) {
      if (row[c].isEmpty) continue;
      if (narrCols.contains(c)) {
        any = true;
      } else if (c != refCol) {
        return false;
      }
    }
    return any;
  }

  /// Whether a cell of [line] starts with one of [words].
  bool startsWithAny(int line, List<RegExp> words) => grid.rows[line].any((c) {
        final t = c.text;
        return t.isNotEmpty && words.any((x) => x.firstMatch(t)?.start == 0);
      });

  /// The value of an opening/closing line, and whether it came from the
  /// balance cell: its balance cell, else (no balance there) its first
  /// amount cell.
  (int, bool)? phraseValue(int line) {
    if (balCol != null) {
      final b = readAmount(grid.cell(line, balCol));
      if (b is AmountOk) return (b.value.signedByMarker, true);
    }
    for (final c in moneyCols) {
      final a = readAmount(grid.cell(line, c));
      if (a is AmountOk) {
        // In a money-out column a bare value is a debit balance only when
        // marked so; the printed figure is taken as written.
        return (a.value.marker == null ? a.value.minor : a.value.signedByMarker, false);
      }
    }
    return null;
  }

  void applyPhrase(bool isOpening, int v) {
    if (isOpening) {
      opening ??= v;
    } else {
      closing = v;
    }
  }

  for (var line = headerRow + 1; line < grid.length; line++) {
    if (lineBlank(line)) {
      prevWasRow = false;
      continue;
    }
    // The header repeated at a page break.
    if (header.isNotEmpty && _listEq(normalizedCells(grid.rows[line]), header)) {
      repeated++;
      prevWasRow = false;
      continue;
    }
    final dateCell = grid.cell(line, dateCol);
    var day = readDate(dateCell, order: mapping.dateOrder, date1904: grid.date1904, region: r, serials: dateSerials);
    final narration = narrationAt(line);
    final amounted = hasAmount(line);

    // An "Opening balance" / "Closing balance" line is never a payment
    // row. With a balance column, a line that also has a balance and an
    // amount is a payment whose narration starts with those words.
    final isOpening = startsWithAny(line, openingWords);
    final isClosing = !isOpening && startsWithAny(line, closingWords);
    if (isOpening || isClosing) {
      final balanceAndAmount = balCol != null && amounted && readAmount(grid.cell(line, balCol)) is AmountOk;
      if (!balanceAndAmount) {
        final v = phraseValue(line);
        if (v != null) {
          if (rows.isEmpty) {
            applyPhrase(isOpening, v.$1);
          } else {
            pendingPhrases.add((line: line, opening: isOpening, value: v.$1, fromBalance: v.$2, rowsBefore: rows.length));
          }
          prevWasRow = false;
          continue;
        }
      }
    }

    if (ended) {
      if (day != null && amounted) issues.add(RowIssue(line, RowProblem.afterEnd));
      continue;
    }

    if (day == null) {
      // A total or summary line ends the table (an undated line only: a
      // dated payment may well be to "Total …").
      if (rows.isNotEmpty && startsWithAny(line, totalWords)) {
        end = line;
        ended = true;
        continue;
      }
      if (!amounted && onlyNarration(line)) {
        if (lastWasIssue) continue; // continues a line that could not be read
        if (rows.isNotEmpty) {
          final prev = rows.removeLast();
          rows.add(prev.withNarration(collapse('${prev.narration} $narration')));
          continuation++;
        }
        continue;
      }
      if (!amounted) {
        if (rows.isEmpty && issues.isEmpty) continue; // a sub-header or note above the data
        end = line;
        ended = true;
        continue;
      }
      // An amount without a date: never dropped. It takes the date above
      // only when the mapping says so, a balance column is mapped (nothing
      // else could tell a row from an unknown footer), and it looks like a
      // row of that day: right under a good row, with a narration and a
      // balance.
      final inherits = dateCell.isEmpty &&
          mapping.inheritDate &&
          balCol != null &&
          lastDay != null &&
          prevWasRow &&
          narration.isNotEmpty &&
          readAmount(grid.cell(line, balCol)) is AmountOk;
      if (inherits) {
        day = lastDay;
      } else if (!dateCell.isEmpty && _looksDateLike(dateCell)) {
        issues.add(RowIssue(line, RowProblem.badDate));
        lastWasIssue = true;
        prevWasRow = false;
        continue;
      } else if (dateCell.isEmpty || rows.isEmpty) {
        issues.add(RowIssue(line, RowProblem.noDate));
        lastWasIssue = true;
        prevWasRow = false;
        continue;
      } else {
        // A label in the date column with amounts ("Total"): the footer.
        end = line;
        ended = true;
        continue;
      }
    }

    // Direction and amount by shape.
    Direction? direction;
    int? amount;
    RowProblem? problem;
    switch (mapping.shape) {
      case DirectionShape.twoColumns:
        final o = _paymentAmount(grid.cell(line, outCol!));
        final i = _paymentAmount(grid.cell(line, inCol!));
        if (o == _bad || i == _bad) {
          problem = RowProblem.badAmount;
        } else if (o != null && i != null) {
          problem = RowProblem.bothDirections;
        } else if (o != null) {
          direction = Direction.debit;
          amount = o.abs();
        } else if (i != null) {
          direction = Direction.credit;
          amount = i.abs();
        }
      case DirectionShape.amountWithDrCrColumn:
        final a = _paymentAmount(grid.cell(line, amtCol!));
        if (a == _bad) {
          problem = RowProblem.badAmount;
        } else if (a != null) {
          final m = parseDrCr(grid.cell(line, drCrCol!).text);
          if (m == null) {
            problem = RowProblem.noDirection;
          } else {
            direction = m == DrCr.dr ? Direction.debit : Direction.credit;
            amount = a.abs();
          }
        }
      case DirectionShape.amountWithSuffix:
      case DirectionShape.signed:
        final read = readAmount(grid.cell(line, amtCol!));
        if (read is AmountBad) {
          problem = RowProblem.badAmount;
        } else if (read is AmountOk && read.value.minor != 0) {
          final m = read.value.marker;
          if (m != null) {
            // An explicit marker wins over any sign convention.
            direction = m == DrCr.dr ? Direction.debit : Direction.credit;
          } else if (mapping.shape == DirectionShape.amountWithSuffix) {
            problem = RowProblem.noDirection;
          } else {
            bareSigns++;
            direction = (read.value.minor < 0) == mapping.negativeIsOut ? Direction.debit : Direction.credit;
          }
          amount = read.value.minor.abs();
        }
    }

    int? balance;
    if (balCol != null && problem == null) {
      final b = readAmount(grid.cell(line, balCol));
      if (b is AmountOk) {
        balance = b.value.signedByMarker;
      } else if (b is AmountBad) {
        problem = RowProblem.badAmount;
      }
    }
    if (problem != null) {
      issues.add(RowIssue(line, problem));
      lastWasIssue = true;
      prevWasRow = false;
      continue;
    }
    if (direction == null || amount == null || amount == 0) {
      // A dated line with no amount: a balance line without the words
      // (kept for the continuity check), or a zero row.
      if (balance != null) {
        balanceOnly.add((rows.length, balance));
      } else {
        zero++;
      }
      lastWasIssue = false;
      prevWasRow = false;
      continue;
    }
    String? ref;
    if (refCol != null) {
      final t = grid.cell(line, refCol).text;
      if (t.isNotEmpty) ref = t;
    }
    Day? valueDay;
    if (valueCol != null) valueDay = readDate(grid.cell(line, valueCol), order: mapping.dateOrder, date1904: grid.date1904, region: r, serials: valueSerials);
    rows.add(StatementRow(
      line: line,
      day: day,
      valueDay: valueDay,
      direction: direction,
      amountMinor: amount,
      balanceMinor: balance,
      narration: narration,
      referenceCell: ref,
    ));
    lastWasIssue = false;
    lastDay = day;
    prevWasRow = true;
  }

  // Opening/closing lines after the first row: after the last row they are
  // the statement's (a newest-first file prints its opening at the end);
  // between rows, a balance-cell figure is harmless (a page's B/F) and a
  // money-column figure is an issue, never a balance or a dropped payment.
  for (final p in pendingPhrases) {
    if (p.rowsBefore == rows.length) {
      applyPhrase(p.opening, p.value);
    } else if (!p.fromBalance) {
      issues.add(RowIssue(p.line, RowProblem.balanceLineMidTable));
    }
  }
  issues.sort((a, b) => a.line.compareTo(b.line));

  // Balance-only lines: the first before any row and the last after the
  // last row bound the table; the rest are zero rows.
  int? leading, trailing;
  for (final (i, e) in balanceOnly.indexed) {
    if (e.$1 == 0 && i == 0) {
      leading = e.$2;
    } else if (e.$1 == rows.length && i == balanceOnly.length - 1) {
      trailing = e.$2;
    } else {
      zero++;
    }
  }
  return StatementTable(
    rows: rows,
    printedOpening: opening,
    printedClosing: closing,
    leadingBalance: leading,
    trailingBalance: trailing,
    zeroRows: zero,
    continuationLines: continuation,
    repeatedHeaders: repeated,
    bareSignRows: bareSigns,
    droppedCellLines: [
      for (final l in grid.droppedLines)
        if (l > headerRow && l < end) l,
    ],
    // Only a real header row counts: one a caller picks that fails the
    // detection rule (a money-word row above the table) never makes the
    // columns "from the headers" (F4a re-review 3).
    moneyFromHeaders:
        headerRow < grid.length && isHeaderRow(grid, headerRow) && moneyRolesFromHeaders(grid.rows[headerRow], mapping, region: r),
    issues: issues,
    endLine: end,
  );
}

bool _listEq(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Marker for a bad amount among `int?` results.
const _bad = -1 << 62;

/// A payment column's cell: null when blank or zero, [_bad] when not an
/// exact amount, else signed paise (a Dr/Cr suffix makes it signed).
int? _paymentAmount(Cell c) {
  final r = readAmount(c);
  return switch (r) {
    AmountBlank() => null,
    AmountBad() => _bad,
    AmountOk(:final value) => value.minor == 0 ? null : (value.marker == null ? value.minor : value.signedByMarker),
  };
}

/// A cell that tried to be a date (digits and separators, or a month
/// name), as opposed to a footer label ("Total").
bool _looksDateLike(Cell c) {
  // A bare number that is no plausible serial is an amount (a footer's),
  // not a broken date.
  if (c is DateCell) return true;
  if (c is NumberCell) return false;
  final t = c.text;
  return RegExp(r'^\d{1,4}[-/. ]').hasMatch(t) || RegExp(r'^\d{1,2}[-/. ]?[A-Za-z]{3}').hasMatch(t);
}
