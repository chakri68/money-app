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

/// Whether [row] passes the header rule: at least three word cells, and
/// the next non-blank row (separator rows such as `*****` skipped) has a
/// cell that is a date.
bool isHeaderRow(Grid grid, int row) {
  if (row < 0 || row >= grid.length) return false;
  if (grid.rows[row].where(_isTextCell).length < 3) return false;
  var next = row + 1;
  while (next < grid.length && _isSeparatorRow(grid.rows[next])) {
    next++;
  }
  if (next >= grid.length) return false;
  return grid.rows[next].any(_anyDate);
}

/// The header row: the first of the first [headerSearchRows] rows that
/// passes [isHeaderRow]. Null when there is none.
int? detectHeaderRow(Grid grid) {
  final limit = grid.length < headerSearchRows ? grid.length : headerSearchRows;
  for (var r = 0; r < limit; r++) {
    if (isHeaderRow(grid, r)) return r;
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

/// Whether [m]'s money columns are the ones [header]'s own words name
/// (F4a fix wave 3, N3): money out and money in under headers that say so,
/// or the amount under a money header (and a Dr/Cr column under a Dr/Cr
/// header). Derived from the file every time, never declared by a caller,
/// so a mapping rebuilt from a proved one, or columns picked by hand that
/// the headers do not name, still count as resting on the convention.
bool moneyRolesFromHeaders(List<Cell> header, StatementMapping m, {Region? region}) {
  final named = suggestRoles(header, region: region);
  ColumnRole at(int? c) => c != null && c < named.length ? named[c] : ColumnRole.ignore;
  bool money(int? c) => const {ColumnRole.amount, ColumnRole.moneyOut, ColumnRole.moneyIn}.contains(at(c));
  return switch (m.shape) {
    DirectionShape.twoColumns =>
      at(m.columnOf(ColumnRole.moneyOut)) == ColumnRole.moneyOut && at(m.columnOf(ColumnRole.moneyIn)) == ColumnRole.moneyIn,
    DirectionShape.amountWithDrCrColumn =>
      money(m.columnOf(ColumnRole.amount)) && at(m.columnOf(ColumnRole.drCr)) == ColumnRole.drCr,
    DirectionShape.amountWithSuffix || DirectionShape.signed => money(m.columnOf(ColumnRole.amount)),
  };
}

/// A suggested mapping and what the owner must look at before confirming.
final class MappingSuggestion {
  final StatementMapping mapping;

  /// Continuity picked the money columns or the sign (header words alone
  /// did not give a mapping that balances).
  final bool proved;

  /// Every numeric date in the date column reads as a valid date either
  /// way (all parts 12 or less) and the two readings differ: the order is
  /// a guess (from the printed period, else the smaller span, else the
  /// region's default) and the owner must choose it, shown with month
  /// names. Continuity cannot catch a swapped date.
  final bool dateOrderAmbiguous;

  /// The directions rest on the balance convention alone (bare signed
  /// amounts, or money columns the proof filled): a wrong convention reads
  /// every direction inverted and still balances. The import is checked
  /// only after the owner confirms one row's direction in the preview
  /// ([StatementMapping.confirmDirection], saved with the format).
  final bool directionNeedsConfirm;

  const MappingSuggestion(
    this.mapping, {
    this.proved = false,
    this.dateOrderAmbiguous = false,
    this.directionNeedsConfirm = false,
  });
}

/// A mapping suggested for [grid] with its header at [headerRow]: roles
/// from the header words, the shape from the roles (and the amount cells:
/// a Dr/Cr suffix), the date order from the date column's cells. A Dr/Cr
/// column whose cells are mostly not Dr/Cr words (a rail "Type" column) is
/// ignored. If the result does not balance, continuity fills the columns
/// the header did not name ([proveMapping]). [convention] (held for a
/// bank account, owed for a card) comes from the account's type or the
/// owner; it is never inferred. [period] (the preamble's) breaks a date
/// order tie. Null when there is no date column or no valid mapping: the
/// owner maps the columns by hand.
MappingSuggestion? suggestMapping(
  Grid grid,
  int headerRow, {
  Region? region,
  required BalanceConvention convention,
  (Day, Day)? period,
}) {
  final r = region ?? india;
  var ambiguousOrder = false;
  MappingSuggestion result(StatementMapping m, {bool proved = false}) => MappingSuggestion(
        m,
        proved: proved,
        dateOrderAmbiguous: ambiguousOrder,
        directionNeedsConfirm: () {
          final t = readRows(grid, headerRow, m, region: r);
          return m.needsDirectionConfirm(bareSigns: t.bareSignRows > 0, moneyFromHeaders: t.moneyFromHeaders);
        }(),
      );

  var roles = suggestRoles(grid.rows[headerRow], region: r);
  final dateCol = roles.indexOf(ColumnRole.date);
  if (dateCol < 0) return null;
  final dataLines = [for (var i = headerRow + 1; i < grid.length; i++) i];
  final (order, ambiguous) = _dateOrder(
    [for (final i in dataLines) grid.cell(i, dateCol)],
    fallback: r.datesDayFirst ? DateOrder.dayFirst : DateOrder.monthFirst,
    period: period,
  );
  ambiguousOrder = ambiguous;

  // A Dr/Cr column must hold Dr/Cr words.
  final drCr = roles.indexOf(ColumnRole.drCr);
  if (drCr >= 0) {
    var filled = 0, words = 0;
    for (final i in dataLines.take(_sampleLines)) {
      final t = grid.cell(i, drCr).text;
      if (t.isEmpty) continue;
      filled++;
      if (parseDrCr(t) != null) words++;
    }
    if (filled == 0 || words * 2 < filled) roles = [for (final x in roles) x == ColumnRole.drCr ? ColumnRole.ignore : x];
  }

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
    shape = _hasMarkers(grid, dataLines, roles.indexOf(ColumnRole.amount))
        ? DirectionShape.amountWithSuffix
        : DirectionShape.signed;
    roles = [for (final x in roles) x == ColumnRole.drCr ? ColumnRole.ignore : x];
  } else {
    shape = DirectionShape.twoColumns;
  }
  final suggested = StatementMapping(roles: roles, dateOrder: order, shape: shape, balance: convention);
  if (suggested.isValid && _balances(grid, headerRow, suggested, r)) return result(suggested);
  final proved = proveMapping(grid, headerRow, suggested, region: r);
  if (proved != null) return result(proved, proved: true);
  return suggested.isValid ? result(suggested) : null;
}

/// Lines sampled to judge a column (numeric, Dr/Cr words).
const _sampleLines = 200;

bool _hasMarkers(Grid grid, List<int> lines, int column) => lines.any((i) {
      final a = readAmount(grid.cell(i, column));
      return a is AmountOk && a.value.marker != null;
    });

/// The date order of a column, and whether it is a guess. With evidence
/// (a part over 12) it is not; otherwise the order putting every day in
/// [period], else the one with the smaller span, else [fallback].
(DateOrder, bool) _dateOrder(List<Cell> cells, {required DateOrder fallback, (Day, Day)? period}) {
  final known = dateOrderOf(cells, fallback: fallback);
  var evidence = false, differ = false;
  for (final c in cells) {
    if (c is! TextCell) continue;
    final p = numericDateParts(c.text);
    if (p == null) continue;
    if (p.$1 > 12 || p.$2 > 12) evidence = true;
    if (p.$1 != p.$2) differ = true;
  }
  if (known == null) return (fallback, true);
  if (evidence || !differ) return (known, false);
  List<Day> days(DateOrder o) => [
        for (final c in cells)
          if (c is TextCell && numericDateParts(c.text) != null) ?parseDateText(c.text, order: o),
      ];
  final a = days(DateOrder.dayFirst), b = days(DateOrder.monthFirst);
  bool inside(List<Day> ds) => period != null && ds.every((d) => d.compareTo(period.$1) >= 0 && !d.isAfter(period.$2));
  final inA = inside(a), inB = inside(b);
  if (inA != inB) return (inA ? DateOrder.dayFirst : DateOrder.monthFirst, true);
  int span(List<Day> ds) {
    if (ds.isEmpty) return 0;
    var lo = ds.first, hi = ds.first;
    for (final d in ds) {
      if (d.compareTo(lo) < 0) lo = d;
      if (d.isAfter(hi)) hi = d;
    }
    return DateTime.utc(hi.year, hi.month, hi.day).difference(DateTime.utc(lo.year, lo.month, lo.day)).inDays;
  }

  final sa = span(a), sb = span(b);
  if (sa != sb) return (sa < sb ? DateOrder.dayFirst : DateOrder.monthFirst, true);
  return (fallback, true);
}

/// Rows read, and no line under the header failed (a dated line after the
/// footer is not this mapping's fault).
bool _readsClean(StatementTable t) => t.rows.isNotEmpty && t.issues.every((i) => i.problem == RowProblem.afterEnd);

bool _balances(Grid g, int headerRow, StatementMapping m, Region? region) {
  final table = readRows(g, headerRow, m, region: region);
  if (!_readsClean(table)) return false;
  return checkContinuity(
    table.rows,
    printedOpening: table.printedOpening,
    leadingBalance: table.leadingBalance,
    trailingBalance: table.trailingBalance,
    convention: m.balance,
  ).passed;
}

/// Columns that hold amounts in at least half of their filled cells in the
/// first [_sampleLines] lines under the header ([exclude]d columns
/// skipped). Stops after [limit] columns: a caller that cannot use more
/// need not scan the rest.
List<int> numericColumns(Grid grid, int headerRow, {Set<int> exclude = const {}, int? limit}) {
  final width = grid.width;
  final last = headerRow + 1 + _sampleLines < grid.length ? headerRow + 1 + _sampleLines : grid.length;
  final out = <int>[];
  for (var c = 0; c < width; c++) {
    if (exclude.contains(c)) continue;
    var filled = 0, amounts = 0;
    for (var i = headerRow + 1; i < last; i++) {
      final cell = grid.cell(i, c);
      if (cell.isEmpty) continue;
      filled++;
      if (readAmount(cell) is AmountOk) amounts++;
    }
    if (filled > 0 && amounts * 2 >= filled) {
      out.add(c);
      if (limit != null && out.length >= limit) break;
    }
  }
  return out;
}

/// The one way to fill what [base]'s header words left open so that every
/// balance follows (plan §3.5 "proved by continuity"). Columns the header
/// named keep their roles, and explicit Dr/Cr markers are never
/// overridden: only unnamed numeric columns are tried as the balance and
/// as the money columns (a pair, or one amount: with markers read as a
/// suffix, else signed both ways), and a named bare signed amount may
/// have its sign flipped. The balance convention is [base]'s, never
/// chosen here. Null when nothing, or more than one reading, balances.
StatementMapping? proveMapping(Grid grid, int headerRow, StatementMapping base, {Region? region, int maxColumns = 8}) {
  final named = {
    for (var i = 0; i < base.roles.length; i++)
      if (base.roles[i] != ColumnRole.ignore) i,
  };
  final free = numericColumns(grid, headerRow, exclude: named, limit: maxColumns + 1);
  if (free.length > maxColumns) return null;
  final width = grid.width > base.roles.length ? grid.width : base.roles.length;
  final dataLines = [for (var i = headerRow + 1; i < grid.length; i++) i];
  final namedBalance = base.columnOf(ColumnRole.balance);
  final namedOut = base.columnOf(ColumnRole.moneyOut), namedIn = base.columnOf(ColumnRole.moneyIn);
  final namedAmount = base.columnOf(ColumnRole.amount);
  final namedMoney = (namedOut != null && namedIn != null) || namedAmount != null;

  List<ColumnRole> rolesWith(Map<int, ColumnRole> extra) => [
        for (var i = 0; i < width; i++) extra[i] ?? base.roleOf(i),
      ];

  // Screened on the first lines (a prefix of a continuous table is
  // continuous), then the survivors on the whole file.
  final screen = grid.length > headerRow + 81 ? Grid(grid.kind, grid.rows.sublist(0, headerRow + 81), date1904: grid.date1904) : null;
  final passing = <StatementMapping>[];
  void tryMapping(StatementMapping m) {
    if (!m.isValid) return;
    if (screen != null && !_balances(screen, headerRow, m, region)) return;
    if (_balances(grid, headerRow, m, region)) passing.add(m);
  }

  final balances = namedBalance != null ? [namedBalance] : free;
  for (final bal in balances) {
    final balRole = namedBalance != null ? <int, ColumnRole>{} : {bal: ColumnRole.balance};
    if (namedMoney) {
      // Only the sign of a named bare signed amount is open.
      if (base.shape == DirectionShape.signed) {
        for (final neg in [true, false]) {
          tryMapping(base.copyWith(roles: rolesWith(balRole), negativeIsOut: neg));
        }
      } else if (namedBalance == null) {
        tryMapping(base.copyWith(roles: rolesWith(balRole)));
      }
      continue;
    }
    final money = [for (final c in free) if (c != bal) c];
    for (final o in money) {
      for (final i in money) {
        if (i == o) continue;
        tryMapping(base.copyWith(
          roles: rolesWith({...balRole, o: ColumnRole.moneyOut, i: ColumnRole.moneyIn}),
          shape: DirectionShape.twoColumns,
        ));
      }
      final amountRoles = rolesWith({...balRole, o: ColumnRole.amount});
      if (_hasMarkers(grid, dataLines.take(_sampleLines).toList(), o)) {
        // Markers set the directions: the column came from the proof, but
        // a wrong convention fails rather than inverting them.
        tryMapping(base.copyWith(roles: amountRoles, shape: DirectionShape.amountWithSuffix));
      } else {
        for (final neg in [true, false]) {
          tryMapping(base.copyWith(roles: amountRoles, shape: DirectionShape.signed, negativeIsOut: neg));
        }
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
