/// Checks on read rows, by code, before anything is staged (plan §3.6):
/// balance continuity, printed totals, and shape. An import is checked
/// (D3) when every row passes continuity or the printed totals agree, and
/// the shape has no problem.
library;

import 'package:money_ingestion/money_ingestion.dart' show Direction;

import 'grid.dart';
import 'rows.dart';
import 'values.dart';

/// The result of balance continuity.
final class Continuity {
  /// Every row's balance follows from the one before (and the printed
  /// opening, when there is one).
  final bool passed;

  /// The file lists the oldest row first; null when it could not be told
  /// (no rows, or continuity failed both ways with equal dates).
  final bool? oldestFirst;

  /// The first row (grid line) whose balance does not follow, in the order
  /// the dates run; null when [passed] or there is no balance at all.
  final int? firstBadLine;

  /// Balance before the oldest row and after the newest, when [passed].
  final int? opening, closing;

  /// Rows without a balance cell (continuity needs every row's).
  final int rowsWithoutBalance;

  const Continuity({
    required this.passed,
    this.oldestFirst,
    this.firstBadLine,
    this.opening,
    this.closing,
    this.rowsWithoutBalance = 0,
  });

  @override
  String toString() => 'Continuity(passed: $passed, oldestFirst: $oldestFirst, firstBadLine: $firstBadLine)';
}

/// Balance continuity over [rows] in file order, tried oldest first and
/// newest first: `balance[i] = balance[i-1] + in[i] - out[i]` exactly, in
/// paise, for every row; [printedOpening] (an "Opening balance" line), when
/// given, must lead into the oldest row. A Dr balance is negative
/// (overdraft), read so by the row reader.
Continuity checkContinuity(List<StatementRow> rows, {int? printedOpening}) {
  final missing = rows.where((r) => r.balanceMinor == null).length;
  if (rows.isEmpty) return const Continuity(passed: false);
  if (missing > 0) return Continuity(passed: false, rowsWithoutBalance: missing);

  /// Index of the first failing row in [order] (oldest first), or -1.
  int firstFail(List<StatementRow> order) {
    if (printedOpening != null && printedOpening + order.first.signedMinor != order.first.balanceMinor) return 0;
    for (var i = 1; i < order.length; i++) {
      if (order[i - 1].balanceMinor! + order[i].signedMinor != order[i].balanceMinor) return i;
    }
    return -1;
  }

  final forward = firstFail(rows);
  final reversed = rows.reversed.toList();
  final backward = firstFail(reversed);
  if (forward < 0 || backward < 0) {
    final oldestFirst = forward < 0 && (backward >= 0 || !rows.first.day.isAfter(rows.last.day));
    final order = oldestFirst ? rows : reversed;
    return Continuity(
      passed: true,
      oldestFirst: oldestFirst,
      opening: order.first.balanceMinor! - order.first.signedMinor,
      closing: order.last.balanceMinor,
    );
  }
  // Report in the order the dates run (file order when they do not say).
  final datesBackward = rows.first.day.isAfter(rows.last.day);
  return Continuity(
    passed: false,
    oldestFirst: datesBackward ? false : (rows.first.day == rows.last.day ? null : true),
    firstBadLine: datesBackward ? reversed[backward].line : rows[forward].line,
  );
}

/// Totals the statement prints, picked by the owner (or read from its
/// opening/closing lines).
final class PrintedTotals {
  final int? opening, closing, totalOut, totalIn;
  const PrintedTotals({this.opening, this.closing, this.totalOut, this.totalIn});
}

final class TotalsCheck {
  /// At least one equation could be checked, and every checked one agrees.
  final bool passed;

  /// Which equations were checked and failed.
  final bool balanceChecked, sumsChecked, balanceFailed, outFailed, inFailed;

  final int sumOut, sumIn;

  const TotalsCheck({
    required this.passed,
    required this.balanceChecked,
    required this.sumsChecked,
    this.balanceFailed = false,
    this.outFailed = false,
    this.inFailed = false,
    required this.sumOut,
    required this.sumIn,
  });
}

/// The printed totals against [rows]: `opening + in - out = closing` when
/// both balances are given, and each printed sum equals the rows' sum.
TotalsCheck checkTotals(List<StatementRow> rows, PrintedTotals t) {
  var sumOut = 0, sumIn = 0;
  for (final r in rows) {
    if (r.direction == Direction.debit) {
      sumOut += r.amountMinor;
    } else {
      sumIn += r.amountMinor;
    }
  }
  final balanceChecked = t.opening != null && t.closing != null;
  final balanceFailed = balanceChecked && t.opening! + sumIn - sumOut != t.closing;
  final outFailed = t.totalOut != null && t.totalOut != sumOut;
  final inFailed = t.totalIn != null && t.totalIn != sumIn;
  final sumsChecked = t.totalOut != null || t.totalIn != null;
  return TotalsCheck(
    passed: (balanceChecked || sumsChecked) && !balanceFailed && !outFailed && !inFailed,
    balanceChecked: balanceChecked,
    sumsChecked: sumsChecked,
    balanceFailed: balanceFailed,
    outFailed: outFailed,
    inFailed: inFailed,
    sumOut: sumOut,
    sumIn: sumIn,
  );
}

/// Printed totals found in [grid] by their labels (lower-cased, whitespace
/// collapsed, equal to the cell's): the value is the next amount to the
/// right on the same row, else the cell below.
PrintedTotals findPrintedTotals(Grid grid, {String? opening, String? closing, String? totalOut, String? totalIn}) {
  int? find(String? label) {
    if (label == null) return null;
    final want = normalizeHeader(label);
    for (var r = 0; r < grid.length; r++) {
      final row = grid.rows[r];
      for (var c = 0; c < row.length; c++) {
        if (normalizeHeader(row[c].text) != want) continue;
        for (var k = c + 1; k < row.length; k++) {
          final v = readAmount(row[k]);
          if (v is AmountOk) return v.value.signedByMarker;
          if (!row[k].isEmpty) break;
        }
        final below = readAmount(grid.cell(r + 1, c));
        if (below is AmountOk) return below.value.signedByMarker;
      }
    }
    return null;
  }

  return PrintedTotals(opening: find(opening), closing: find(closing), totalOut: find(totalOut), totalIn: find(totalIn));
}

/// A header or label cell lower-cased with whitespace collapsed.
String normalizeHeader(String s) => collapse(s.toLowerCase());

/// A problem with the table's shape.
enum ShapeProblem {
  /// A line under the header could not be read ([StatementTable.issues]).
  unreadRow,

  /// The dates go both up and down.
  datesOutOfOrder,

  /// A row is dated after today.
  futureDate,

  /// A row is dated outside the statement's printed period.
  outsidePeriod,

  /// No rows at all.
  noRows,
}

final class ShapeCheck {
  final List<(int line, ShapeProblem problem)> problems;
  const ShapeCheck(this.problems);
  bool get passed => problems.isEmpty;
}

/// The table's shape (plan §3.6.3): every line read, dates in one
/// direction, none after [today], none outside [period] when known.
ShapeCheck checkShape(StatementTable table, {required Day today, (Day, Day)? period}) {
  final out = <(int, ShapeProblem)>[
    for (final i in table.issues) (i.line, ShapeProblem.unreadRow),
  ];
  final rows = table.rows;
  if (rows.isEmpty) out.add((table.endLine, ShapeProblem.noRows));
  var up = false, down = false;
  for (var i = 1; i < rows.length; i++) {
    final c = rows[i].day.compareTo(rows[i - 1].day);
    if (c > 0) up = true;
    if (c < 0) down = true;
    if (up && down) {
      out.add((rows[i].line, ShapeProblem.datesOutOfOrder));
      break;
    }
  }
  for (final r in rows) {
    if (r.day.isAfter(today)) {
      out.add((r.line, ShapeProblem.futureDate));
    } else if (period != null && (r.day.compareTo(period.$1) < 0 || r.day.isAfter(period.$2))) {
      out.add((r.line, ShapeProblem.outsidePeriod));
    }
  }
  return ShapeCheck(out);
}

/// How an import's rows are trusted (D3).
enum ImportMode {
  /// Continuity or printed totals passed: rows are trusted evidence.
  checked,

  /// Neither could be checked or one failed: matched rows attach,
  /// unmatched rows wait in Review.
  matchOnly,
}

/// All checks on one table, and the mode they allow.
final class StatementChecks {
  final Continuity continuity;
  final TotalsCheck? totals;
  final ShapeCheck shape;
  const StatementChecks({required this.continuity, this.totals, required this.shape});

  ImportMode get mode =>
      shape.passed && (continuity.passed || (totals?.passed ?? false)) ? ImportMode.checked : ImportMode.matchOnly;
}

/// Runs every check on [table]. [printed] adds the totals check; the
/// table's own opening/closing lines are used when [printed] gives none.
StatementChecks checkStatement(StatementTable table, {required Day today, PrintedTotals? printed, (Day, Day)? period}) {
  final opening = printed?.opening ?? table.printedOpening;
  final closing = printed?.closing ?? table.printedClosing;
  final totals = PrintedTotals(opening: opening, closing: closing, totalOut: printed?.totalOut, totalIn: printed?.totalIn);
  final hasTotals = (opening != null && closing != null) || totals.totalOut != null || totals.totalIn != null;
  return StatementChecks(
    continuity: checkContinuity(table.rows, printedOpening: table.printedOpening),
    totals: hasTotals ? checkTotals(table.rows, totals) : null,
    shape: checkShape(table, today: today, period: period),
  );
}
