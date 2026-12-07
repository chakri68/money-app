/// A mapped grid read into statement rows (plan §3.4): direction in its
/// four shapes, multi-line narrations, opening and closing lines, zero
/// rows, and the footer that ends the table.
library;

import 'package:money_ingestion/money_ingestion.dart' show Direction, Region, india;

import 'grid.dart';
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

  /// An amount or balance cell is not an exact amount.
  badAmount,

  /// Both money out and money in are filled.
  bothDirections,

  /// No Dr/Cr marker where the shape needs one.
  noDirection,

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

  /// Dated lines with no amount (or zero): skipped, counted.
  final int zeroRows;

  /// Lines that continued a narration.
  final int continuationLines;
  final List<RowIssue> issues;

  /// The grid row that ended the table (a footer), or the grid's length.
  final int endLine;

  const StatementTable({
    required this.rows,
    this.printedOpening,
    this.printedClosing,
    this.zeroRows = 0,
    this.continuationLines = 0,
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

List<RegExp> _compile(List<String> phrases) => [for (final p in phrases) RegExp(p, caseSensitive: false)];

/// The rows of [grid] under [headerRow], read with [mapping]. Never
/// throws for bad cells: they become [RowIssue]s. Throws
/// [StatementException] (`badMapping`) when [mapping] is not valid.
StatementTable readRows(Grid grid, int headerRow, StatementMapping mapping, {Region? region}) {
  if (!mapping.isValid) throw const StatementException(StatementError.badMapping);
  final r = region ?? india;
  final openingWords = _compile(r.statementOpeningPhrases);
  final closingWords = _compile(r.statementClosingPhrases);
  final dateCol = mapping.columnOf(ColumnRole.date)!;
  final valueCol = mapping.columnOf(ColumnRole.valueDate);
  final narrCols = mapping.columnsOf(ColumnRole.narration);
  final refCol = mapping.columnOf(ColumnRole.reference);
  final balCol = mapping.columnOf(ColumnRole.balance);
  final outCol = mapping.columnOf(ColumnRole.moneyOut);
  final inCol = mapping.columnOf(ColumnRole.moneyIn);
  final amtCol = mapping.columnOf(ColumnRole.amount);
  final drCrCol = mapping.columnOf(ColumnRole.drCr);

  final rows = <StatementRow>[];
  final issues = <RowIssue>[];
  int? opening, closing;
  var zero = 0, continuation = 0;
  var end = grid.length;
  var ended = false;

  String narrationAt(int line) => collapse(narrCols.map((c) => grid.cell(line, c).text).where((t) => t.isNotEmpty).join(' '));

  bool lineBlank(int line) {
    final row = line < grid.length ? grid.rows[line] : const <Cell>[];
    return row.every((c) => _separators.hasMatch(c.text));
  }

  /// Only narration columns (or the other text columns: reference) hold
  /// text, so the line continues the previous row's narration.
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

  for (var line = headerRow + 1; line < grid.length; line++) {
    if (lineBlank(line)) continue;
    final dateCell = grid.cell(line, dateCol);
    final day = readDate(dateCell, order: mapping.dateOrder, date1904: grid.date1904);
    final narration = narrationAt(line);
    final rowText = grid.rows[line].map((c) => c.text).join(' ');

    // An "Opening balance" / "Closing balance" line: a balance, no amount.
    final isOpening = openingWords.any((x) => x.hasMatch(rowText));
    final isClosing = !isOpening && closingWords.any((x) => x.hasMatch(rowText));
    if ((isOpening || isClosing) && balCol != null && !_hasAmount(grid, line, mapping)) {
      final b = readAmount(grid.cell(line, balCol));
      if (b is AmountOk) {
        if (isOpening) {
          opening ??= b.value.signedByMarker;
        } else {
          closing = b.value.signedByMarker;
        }
        continue;
      }
    }

    if (ended) {
      if (day != null && _hasAmount(grid, line, mapping)) issues.add(RowIssue(line, RowProblem.afterEnd));
      continue;
    }

    if (day == null) {
      if (rows.isNotEmpty && onlyNarration(line)) {
        final prev = rows.removeLast();
        rows.add(prev.withNarration(collapse('${prev.narration} $narration')));
        continuation++;
        continue;
      }
      if (rows.isEmpty && issues.isEmpty) continue; // above the data: a sub-header or note
      // A filled date cell that is not a date, with amounts: a broken row.
      if (!dateCell.isEmpty && _hasAmount(grid, line, mapping) && _looksDateLike(dateCell)) {
        issues.add(RowIssue(line, RowProblem.badDate));
        continue;
      }
      end = line;
      ended = true;
      continue;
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
        final read = readAmount(grid.cell(line, amtCol!));
        if (read is AmountBad) {
          problem = RowProblem.badAmount;
        } else if (read is AmountOk && read.value.minor != 0) {
          final m = read.value.marker;
          if (m == null) {
            problem = RowProblem.noDirection;
          } else {
            direction = m == DrCr.dr ? Direction.debit : Direction.credit;
            amount = read.value.minor.abs();
          }
        }
      case DirectionShape.signed:
        final a = _paymentAmount(grid.cell(line, amtCol!));
        if (a == _bad) {
          problem = RowProblem.badAmount;
        } else if (a != null) {
          final negative = a < 0;
          direction = negative == mapping.negativeIsOut ? Direction.debit : Direction.credit;
          amount = a.abs();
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
      continue;
    }
    if (direction == null || amount == null || amount == 0) {
      // A dated line with no amount: an opening line without the words,
      // or a zero row. Before any row, its balance is the opening balance.
      if (rows.isEmpty && balance != null) {
        opening ??= balance;
      } else {
        zero++;
      }
      continue;
    }
    String? ref;
    if (refCol != null) {
      final t = grid.cell(line, refCol).text;
      if (t.isNotEmpty) ref = t;
    }
    Day? valueDay;
    if (valueCol != null) valueDay = readDate(grid.cell(line, valueCol), order: mapping.dateOrder, date1904: grid.date1904);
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
  }
  return StatementTable(
    rows: rows,
    printedOpening: opening,
    printedClosing: closing,
    zeroRows: zero,
    continuationLines: continuation,
    issues: issues,
    endLine: end,
  );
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

bool _hasAmount(Grid grid, int line, StatementMapping m) {
  for (final role in [ColumnRole.moneyOut, ColumnRole.moneyIn, ColumnRole.amount]) {
    final c = m.columnOf(role);
    if (c == null) continue;
    final r = readAmount(grid.cell(line, c));
    if (r is AmountOk && r.value.minor != 0) return true;
  }
  return false;
}

/// A cell that tried to be a date (digits and separators, or a month
/// name), as opposed to a footer label ("Total").
bool _looksDateLike(Cell c) {
  if (c is NumberCell || c is DateCell) return true;
  final t = c.text;
  return RegExp(r'^\d{1,4}[-/. ]').hasMatch(t) || RegExp(r'^\d{1,2}[-/. ]?[A-Za-z]{3}').hasMatch(t);
}
