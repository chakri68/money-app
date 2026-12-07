/// Checks on read rows, by code, before anything is staged (plan §3.6):
/// balance continuity, printed totals, and shape. An import is checked
/// (D3) when the shape has no problem, no check that ran failed, and
/// continuity or the printed totals passed.
library;

import 'package:money_domain/money_domain.dart' show maxAbsMinor;
import 'package:money_ingestion/money_ingestion.dart' show Direction;

import 'grid.dart';
import 'mapping.dart';
import 'rows.dart';
import 'values.dart';

/// The order a file lists its rows in.
enum RowOrder {
  oldestFirst,
  newestFirst,

  /// Days newest first, but each day's rows oldest first (some exports).
  daysNewestFirstRowsOldestFirst,
}

/// Indexes of [rows] oldest first, for a file listed in [order]. Rows of
/// one day keep the in-day order [order] gives them, so the result does
/// not depend on which way the file runs.
List<int> chronologicalOrder(List<StatementRow> rows, RowOrder order) {
  final idx = [for (var i = 0; i < rows.length; i++) i];
  switch (order) {
    case RowOrder.oldestFirst:
      return idx;
    case RowOrder.newestFirst:
      return idx.reversed.toList();
    case RowOrder.daysNewestFirstRowsOldestFirst:
      final blocks = <List<int>>[];
      for (final i in idx) {
        if (blocks.isEmpty || rows[blocks.last.first].day != rows[i].day) blocks.add([]);
        blocks.last.add(i);
      }
      return [for (final b in blocks.reversed) ...b];
  }
}

/// The order the dates alone say: oldest first unless the first row is
/// dated after the last.
RowOrder dateOrderOfRows(List<StatementRow> rows) =>
    rows.length > 1 && rows.first.day.isAfter(rows.last.day) ? RowOrder.newestFirst : RowOrder.oldestFirst;

/// The result of balance continuity.
final class Continuity {
  /// Every balance follows from the one before, and either the oldest row
  /// was checked against an opening balance or there are at least two
  /// rows. One row with no opening balance is not checked (it could be
  /// read under any column assignment).
  final bool passed;

  /// A balance that did not follow, or rows with and without a balance:
  /// continuity ran and failed. A file with no balance at all, or one row
  /// with nothing to check against, is neither passed nor failed.
  final bool failed;

  /// The order under which the balances followed (or, when they did not,
  /// the one the dates say).
  final RowOrder? order;

  /// The first row (grid line) whose balance does not follow, read in the
  /// order the dates run; null when none failed.
  final int? firstBadLine;

  /// Balance before the oldest row and after the newest, when [passed].
  final int? opening, closing;

  /// The oldest row's amount was checked against an opening balance.
  final bool openingChecked;

  /// Rows without a balance cell (continuity needs every row's).
  final int rowsWithoutBalance;

  const Continuity({
    required this.passed,
    this.failed = false,
    this.order,
    this.firstBadLine,
    this.opening,
    this.closing,
    this.openingChecked = false,
    this.rowsWithoutBalance = 0,
  });

  /// The file lists the oldest row first (null when unknown).
  bool? get oldestFirst => order == null ? null : order == RowOrder.oldestFirst;

  @override
  String toString() => 'Continuity(passed: $passed, failed: $failed, order: $order)';
}

/// Balance continuity over [rows] in file order: `balance[i] =
/// balance[i-1] + in[i] - out[i]` exactly, in paise, for a [held] balance,
/// and `balance[i-1] - in[i] + out[i]` for an [owed] one (the convention
/// comes from the mapping, never from this check). Tried with the file
/// oldest first, newest first, and (dates running backwards) days newest
/// first with rows oldest first. The opening balance — [printedOpening],
/// else the unlabelled balance line before the oldest row
/// ([leadingBalance] in an oldest-first file, [trailingBalance] in a
/// newest-first one) — must lead into the oldest row.
Continuity checkContinuity(
  List<StatementRow> rows, {
  int? printedOpening,
  int? leadingBalance,
  int? trailingBalance,
  required BalanceConvention convention,
}) {
  if (rows.isEmpty) return const Continuity(passed: false);
  final missing = rows.where((r) => r.balanceMinor == null).length;
  if (missing == rows.length) return Continuity(passed: false, rowsWithoutBalance: missing);
  if (missing > 0) return Continuity(passed: false, failed: true, rowsWithoutBalance: missing);
  final owed = convention == BalanceConvention.owed;
  // The balance as money held.
  int held(int b) => owed ? -b : b;

  /// The first failing position in [seq] (oldest first), or -1; -2 when
  /// the opening does not lead in.
  (int, int?) run(RowOrder order) {
    final seq = chronologicalOrder(rows, order);
    final opening = printedOpening ?? (order == RowOrder.oldestFirst ? leadingBalance : trailingBalance);
    final first = rows[seq.first];
    if (opening != null && held(opening) + first.signedMinor != held(first.balanceMinor!)) return (0, opening);
    for (var k = 1; k < seq.length; k++) {
      final prev = rows[seq[k - 1]], cur = rows[seq[k]];
      if (held(prev.balanceMinor!) + cur.signedMinor != held(cur.balanceMinor!)) return (k, opening);
    }
    return (-1, opening);
  }

  final byDates = dateOrderOfRows(rows);
  final orders = byDates == RowOrder.newestFirst
      ? [RowOrder.newestFirst, RowOrder.daysNewestFirstRowsOldestFirst, RowOrder.oldestFirst]
      : [RowOrder.oldestFirst, RowOrder.newestFirst];
  for (final order in orders) {
    final (fail, opening) = run(order);
    if (fail >= 0) continue;
    final seq = chronologicalOrder(rows, order);
    final oldest = rows[seq.first];
    final openingChecked = opening != null;
    if (!openingChecked && rows.length < 2) return Continuity(passed: false, order: order);
    final before = owed ? oldest.balanceMinor! + oldest.signedMinor : oldest.balanceMinor! - oldest.signedMinor;
    return Continuity(
      passed: true,
      order: order,
      opening: before,
      closing: rows[seq.last].balanceMinor,
      openingChecked: openingChecked,
    );
  }
  final (fail, _) = run(byDates);
  final seq = chronologicalOrder(rows, byDates);
  return Continuity(passed: false, failed: true, order: byDates, firstBadLine: rows[seq[fail]].line);
}

/// Totals the statement prints, picked by the owner (or read from its
/// opening/closing lines).
final class PrintedTotals {
  final int? opening, closing, totalOut, totalIn;
  const PrintedTotals({this.opening, this.closing, this.totalOut, this.totalIn});
}

final class TotalsCheck {
  /// Both directions were covered (opening and closing, or both sums),
  /// and every equation that was checked agrees.
  final bool passed;

  /// At least one equation was checked and disagrees: blocks "checked".
  final bool failed;

  /// Which equations were checked and which failed.
  final bool balanceChecked, sumsChecked, balanceFailed, outFailed, inFailed;

  /// The sums would not fit (a damaged file): failed.
  final bool overflow;

  final int sumOut, sumIn;

  const TotalsCheck({
    required this.passed,
    required this.failed,
    required this.balanceChecked,
    required this.sumsChecked,
    this.balanceFailed = false,
    this.outFailed = false,
    this.inFailed = false,
    this.overflow = false,
    required this.sumOut,
    required this.sumIn,
  });
}

/// Sums far past any real statement, and still inside an int.
final _sumLimit = BigInt.from(maxAbsMinor) * BigInt.from(1000);

/// The printed totals against [rows]: `opening + in - out = closing` (for
/// an owed balance, `opening - in + out`) when both balances are given,
/// and each printed sum equals the rows' sum. One printed sum alone runs
/// (and can fail) but does not pass: the other direction is unchecked.
TotalsCheck checkTotals(List<StatementRow> rows, PrintedTotals t, {required BalanceConvention convention}) {
  var out = BigInt.zero, inn = BigInt.zero;
  for (final r in rows) {
    if (r.direction == Direction.debit) {
      out += BigInt.from(r.amountMinor);
    } else {
      inn += BigInt.from(r.amountMinor);
    }
  }
  final overflow = out > _sumLimit || inn > _sumLimit;
  final sumOut = overflow ? 0 : out.toInt(), sumIn = overflow ? 0 : inn.toInt();
  final balanceChecked = t.opening != null && t.closing != null;
  final net = convention == BalanceConvention.owed ? sumOut - sumIn : sumIn - sumOut;
  final balanceFailed = balanceChecked && (overflow || t.opening! + net != t.closing);
  final outFailed = t.totalOut != null && (overflow || t.totalOut != sumOut);
  final inFailed = t.totalIn != null && (overflow || t.totalIn != sumIn);
  final sumsChecked = t.totalOut != null || t.totalIn != null;
  final failed = balanceFailed || outFailed || inFailed;
  final covered = balanceChecked || (t.totalOut != null && t.totalIn != null);
  return TotalsCheck(
    passed: covered && !failed,
    failed: failed,
    balanceChecked: balanceChecked,
    sumsChecked: sumsChecked,
    balanceFailed: balanceFailed,
    outFailed: outFailed,
    inFailed: inFailed,
    overflow: overflow,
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

  /// Cells of the table past the column cap were ignored ("N cells beyond
  /// column 200 were ignored"): a value may be missing, so the import is
  /// never checked.
  cellsDropped,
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
    for (final l in table.droppedCellLines) (l, ShapeProblem.cellsDropped),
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
  /// Continuity or printed totals passed, and nothing failed: rows are
  /// trusted evidence.
  checked,

  /// Nothing could be checked, or a check failed: matched rows attach,
  /// unmatched rows wait in Review.
  matchOnly,
}

/// All checks on one table, and the mode they allow.
final class StatementChecks {
  final Continuity continuity;
  final TotalsCheck? totals;
  final ShapeCheck shape;

  /// The directions rest on the balance convention alone (bare signs, or
  /// money columns the proof filled) and the owner has not confirmed one
  /// row's direction for this mapping: never checked (N1).
  final bool directionUnconfirmed;

  const StatementChecks({required this.continuity, this.totals, required this.shape, this.directionUnconfirmed = false});

  /// Checked only when the shape passes, the direction is confirmed where
  /// it needs to be, no check that ran failed, and continuity or the
  /// totals passed.
  ImportMode get mode {
    if (!shape.passed || directionUnconfirmed || continuity.failed || (totals?.failed ?? false)) return ImportMode.matchOnly;
    return continuity.passed || (totals?.passed ?? false) ? ImportMode.checked : ImportMode.matchOnly;
  }
}

/// Runs every check on [table], read with [mapping] (whose balance
/// convention the checks use: one value, so they cannot disagree).
/// [printed] adds the totals check; the table's own opening/closing lines
/// are used where [printed] gives none, and the opening also leads
/// continuity in.
StatementChecks checkStatement(
  StatementTable table, {
  required StatementMapping mapping,
  required Day today,
  PrintedTotals? printed,
  (Day, Day)? period,
}) {
  final convention = mapping.balance;
  final opening = printed?.opening ?? table.printedOpening;
  final closing = printed?.closing ?? table.printedClosing;
  final totals = PrintedTotals(opening: opening, closing: closing, totalOut: printed?.totalOut, totalIn: printed?.totalIn);
  final hasTotals = (opening != null && closing != null) || totals.totalOut != null || totals.totalIn != null;
  return StatementChecks(
    continuity: checkContinuity(
      table.rows,
      printedOpening: opening,
      leadingBalance: table.leadingBalance,
      trailingBalance: table.trailingBalance,
      convention: convention,
    ),
    totals: hasTotals ? checkTotals(table.rows, totals, convention: convention) : null,
    shape: checkShape(table, today: today, period: period),
    directionUnconfirmed: mapping.needsDirectionConfirm(bareSigns: table.bareSignRows > 0, moneyFromHeaders: table.moneyFromHeaders),
  );
}
