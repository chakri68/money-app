/// Finding the header row, suggesting column roles from its words, proving
/// the money columns by balance continuity, and the hints in the lines
/// above the header (plan §3.5). Suggestions never import anything: the
/// owner confirms the mapping.
library;

import 'package:money_ingestion/money_ingestion.dart' show Region, india;

import 'checks.dart';
import 'grid.dart';
import 'mapping.dart';
import 'rows.dart';
import 'values.dart';

/// Rows searched for the header.
const headerSearchRows = 40;

/// A cell that is words, not a number, date or amount.
bool _isTextCell(Cell c) {
  if (c is! TextCell || c.isEmpty) return false;
  final t = c.text;
  if (!RegExp(r'[A-Za-z]').hasMatch(t)) return false;
  if (parseDateText(t) != null) return false;
  return parseAmountText(t) is! AmountOk;
}

bool _isSeparatorRow(List<Cell> row) => row.every((c) => RegExp(r'^[\s*\-=_~.|+]*$').hasMatch(c.text));

/// Whether [c] is a date in either order. A bare spreadsheet number is not
/// taken for a date here (it is as likely an amount); date-styled cells
/// are [DateCell]s.
bool _anyDate(Cell c) =>
    c is DateCell ||
    (c is TextCell && (parseDateText(c.text) != null || parseDateText(c.text, order: DateOrder.monthFirst) != null));

/// The header row: the first of the first [headerSearchRows] rows with at
/// least three text cells whose next non-blank row (separator rows such as
/// `*****` skipped) has a cell that is a date. Null when there is none.
int? detectHeaderRow(Grid grid) {
  final limit = grid.length < headerSearchRows ? grid.length : headerSearchRows;
  for (var r = 0; r < limit; r++) {
    final row = grid.rows[r];
    if (row.where(_isTextCell).length < 3) continue;
    var next = r + 1;
    while (next < grid.length && _isSeparatorRow(grid.rows[next])) {
      next++;
    }
    if (next >= grid.length) continue;
    if (grid.rows[next].any(_anyDate)) return r;
  }
  return null;
}

/// Column roles suggested by [header]'s words ([Region.statementHeaders]):
/// the first date-like header is the date, a second is the value date;
/// each other role goes to its first column; unknown columns are ignored.
List<ColumnRole> suggestRoles(List<Cell> header, {Region? region}) {
  final words = (region ?? india).statementHeaders;
  final compiled = {
    for (final e in words.entries) e.key: [for (final p in e.value) RegExp(p, caseSensitive: false)],
  };
  final roles = <ColumnRole>[];
  final taken = <ColumnRole>{};
  for (final cell in header) {
    final h = normalizeHeader(cell.text);
    ColumnRole role = ColumnRole.ignore;
    if (h.isNotEmpty) {
      for (final e in compiled.entries) {
        if (!e.value.any((x) => x.hasMatch(h))) continue;
        final r = ColumnRole.values.firstWhere((v) => v.name == e.key, orElse: () => ColumnRole.ignore);
        if (r == ColumnRole.date && taken.contains(ColumnRole.date)) {
          role = taken.contains(ColumnRole.valueDate) ? ColumnRole.ignore : ColumnRole.valueDate;
        } else {
          role = taken.contains(r) && r != ColumnRole.narration ? ColumnRole.ignore : r;
        }
        break;
      }
    }
    taken.add(role);
    roles.add(role);
  }
  return roles;
}

/// A mapping suggested for [grid] with its header at [headerRow]: roles
/// from the header words, the shape from the roles (and the amount cells:
/// a Dr/Cr suffix), the date order from the date column's cells. Then, if
/// the file has a balance column, the money columns are proved by
/// continuity ([proveMapping]) and the proved mapping wins. Null when the
/// header has no date column.
StatementMapping? suggestMapping(Grid grid, int headerRow, {Region? region}) {
  final r = region ?? india;
  var roles = suggestRoles(grid.rows[headerRow], region: r);
  final dateCol = roles.indexOf(ColumnRole.date);
  if (dateCol < 0) return null;
  final dataLines = [for (var i = headerRow + 1; i < grid.length; i++) i];
  final order = dateOrderOf(dataLines.map((i) => grid.cell(i, dateCol)),
          fallback: r.datesDayFirst ? DateOrder.dayFirst : DateOrder.monthFirst) ??
      DateOrder.dayFirst;

  bool has(ColumnRole x) => roles.contains(x);
  DirectionShape shape;
  if (has(ColumnRole.moneyOut) && has(ColumnRole.moneyIn)) {
    shape = DirectionShape.twoColumns;
    roles = [for (final x in roles) x == ColumnRole.amount || x == ColumnRole.drCr ? ColumnRole.ignore : x];
  } else if (has(ColumnRole.amount) && has(ColumnRole.drCr)) {
    shape = DirectionShape.amountWithDrCrColumn;
  } else if (has(ColumnRole.amount) || has(ColumnRole.moneyOut) != has(ColumnRole.moneyIn)) {
    // One money column, whatever it is called.
    roles = [
      for (final x in roles) x == ColumnRole.moneyOut || x == ColumnRole.moneyIn ? ColumnRole.amount : x,
    ];
    final amt = roles.indexOf(ColumnRole.amount);
    final suffixed = dataLines.any((i) {
      final a = readAmount(grid.cell(i, amt));
      return a is AmountOk && a.value.marker != null;
    });
    shape = suffixed ? DirectionShape.amountWithSuffix : DirectionShape.signed;
    roles = [for (final x in roles) x == ColumnRole.drCr ? ColumnRole.ignore : x];
  } else {
    shape = DirectionShape.twoColumns;
  }
  final suggested = StatementMapping(roles: roles, dateOrder: order, shape: shape);
  if (suggested.isValid && suggested.columnOf(ColumnRole.balance) != null) {
    final table = readRows(grid, headerRow, suggested, region: r);
    if (_readsClean(table) &&
        checkContinuity(table.rows, printedOpening: table.printedOpening).passed) {
      return suggested;
    }
  }
  return proveMapping(grid, headerRow, suggested, region: r) ?? suggested;
}

/// Rows read, and no line under the header failed (a dated line after the
/// footer is not this mapping's fault).
bool _readsClean(StatementTable t) => t.rows.isNotEmpty && t.issues.every((i) => i.problem == RowProblem.afterEnd);

/// Columns that hold amounts in at least half of their filled cells under
/// the header (date columns excluded).
List<int> numericColumns(Grid grid, int headerRow, {Set<int> exclude = const {}}) {
  final width = grid.width;
  final out = <int>[];
  for (var c = 0; c < width; c++) {
    if (exclude.contains(c)) continue;
    var filled = 0, amounts = 0;
    for (var i = headerRow + 1; i < grid.length; i++) {
      final cell = grid.cell(i, c);
      if (cell.isEmpty) continue;
      filled++;
      if (readAmount(cell) is AmountOk) amounts++;
    }
    if (filled > 0 && amounts * 2 >= filled) out.add(c);
  }
  return out;
}

/// The one assignment of money columns under which every balance follows
/// (plan §3.5 "proved by continuity"): among numeric columns, every
/// balance column with every money-out/money-in pair, and every single
/// signed column with both signs. Keeps [base]'s date, narration and
/// reference roles. Null when no assignment, or more than one, passes.
StatementMapping? proveMapping(Grid grid, int headerRow, StatementMapping base, {Region? region, int maxColumns = 8}) {
  final keep = {
    for (var i = 0; i < base.roles.length; i++)
      if (const {ColumnRole.date, ColumnRole.valueDate, ColumnRole.narration, ColumnRole.reference}.contains(base.roles[i])) i,
  };
  final numeric = numericColumns(grid, headerRow, exclude: keep);
  if (numeric.length < 2 || numeric.length > maxColumns) return null;
  final width = grid.width > base.roles.length ? grid.width : base.roles.length;
  List<ColumnRole> rolesWith(Map<int, ColumnRole> money) => [
        for (var i = 0; i < width; i++)
          if (keep.contains(i)) base.roles[i] else money[i] ?? ColumnRole.ignore,
      ];

  // Screened on the first lines (a prefix of a continuous table is
  // continuous), then the survivors on the whole file.
  final screen = grid.length > headerRow + 81 ? Grid(grid.kind, grid.rows.sublist(0, headerRow + 81), date1904: grid.date1904) : null;
  bool passes(Grid g, StatementMapping m) {
    final table = readRows(g, headerRow, m, region: region);
    if (!_readsClean(table)) return false;
    return checkContinuity(table.rows, printedOpening: table.printedOpening).passed;
  }

  final passing = <StatementMapping>[];
  void tryMapping(StatementMapping m) {
    if (screen != null && !passes(screen, m)) return;
    if (passes(grid, m)) passing.add(m);
  }

  for (final bal in numeric) {
    for (final o in numeric) {
      if (o == bal) continue;
      for (final i in numeric) {
        if (i == bal || i == o) continue;
        tryMapping(StatementMapping(
          roles: rolesWith({bal: ColumnRole.balance, o: ColumnRole.moneyOut, i: ColumnRole.moneyIn}),
          dateOrder: base.dateOrder,
          shape: DirectionShape.twoColumns,
        ));
      }
      for (final neg in [true, false]) {
        tryMapping(StatementMapping(
          roles: rolesWith({bal: ColumnRole.balance, o: ColumnRole.amount}),
          dateOrder: base.dateOrder,
          shape: DirectionShape.signed,
          negativeIsOut: neg,
        ));
      }
    }
  }
  // Two assignments that read the same rows are one answer (a column that
  // is always blank can sit anywhere): compare what they read.
  if (passing.isEmpty) return null;
  if (passing.length == 1) return passing.single;
  final keys = {
    for (final m in passing) readRows(grid, headerRow, m, region: region).rows.map((r) => '${r.line}:${r.signedMinor}:${r.balanceMinor}').join(','),
  };
  return keys.length == 1 ? passing.first : null;
}

/// What the lines above the header suggest. Read only to suggest; never
/// stored or logged.
final class PreambleHints {
  /// An account's last 4 digits (`XX1234` or 8+ digits).
  final String? last4;

  /// The period printed above the table ("From 01/11/2026 To 30/11/2026").
  final (Day, Day)? period;
  const PreambleHints({this.last4, this.period});
}

/// Hints from rows above [headerRow]: the first masked or long account
/// number's last 4 digits, and the first line with two dates.
PreambleHints readPreamble(Grid grid, int headerRow, {DateOrder order = DateOrder.dayFirst}) {
  String? last4;
  (Day, Day)? period;
  final masked = RegExp(r'[Xx*]{2,}(\d{4})(?!\d)');
  final long = RegExp(r'(?<!\d)\d{8,18}(?!\d)');
  final date = RegExp(r'\d{1,4}[-/. ][\dA-Za-z]{1,9}[-/. ]\d{2,4}');
  String? firstLong;
  for (var r = 0; r < headerRow && r < grid.length; r++) {
    final line = grid.rows[r].map((c) => c.text).join(' ');
    last4 ??= masked.firstMatch(line)?.group(1);
    if (firstLong == null) {
      final l = long.firstMatch(line)?.group(0);
      if (l != null) firstLong = l.substring(l.length - 4);
    }
    if (period == null) {
      final days = [
        for (final m in date.allMatches(line)) ?parseDateText(m.group(0)!, order: order),
      ];
      if (days.length >= 2) {
        final a = days[0], b = days[1];
        period = a.isAfter(b) ? (b, a) : (a, b);
      }
    }
  }
  return PreambleHints(last4: last4 ?? firstLong, period: period);
}
