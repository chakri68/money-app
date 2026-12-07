/// HTML statements (net banking's "Excel" download is often an HTML table
/// saved as `.xls`): the table with the most rows, cells with tags
/// stripped and entities decoded, `colspan` expanded with empty cells.
/// `rowspan` is not copied down (copying would duplicate amounts; a
/// merged date is what `inheritDate` is for). Scripts and styles skipped.
library;

import 'csv.dart' show decodeStatementText;
import 'grid.dart';

/// Whether [bytes] look like HTML: after a BOM and whitespace, `<`, and a
/// `<table` or `<html` tag near the start.
bool looksLikeHtml(List<int> bytes) {
  final head = decodeStatementText(bytes.length > 65536 ? bytes.sublist(0, 65536) : bytes);
  final t = head.trimLeft();
  if (!t.startsWith('<')) return false;
  final lower = t.toLowerCase();
  return lower.contains('<table') || lower.contains('<html');
}

const _named = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', //
  'rsquo': '’', 'lsquo': '‘', 'rdquo': '”', 'ldquo': '“', 'ndash': '–', 'mdash': '—',
  'rupee': '₹', 'inr': '₹', 'copy': '©', 'reg': '®', 'hellip': '…',
};

final _entity = RegExp(r'&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[a-zA-Z]{2,8});');

String decodeEntities(String s) => s.replaceAllMapped(_entity, (m) {
      final e = m.group(1)!;
      if (e.startsWith('#')) {
        final code = e[1] == 'x' || e[1] == 'X' ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
        if (code == null || code == 0 || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) return '�';
        return String.fromCharCode(code);
      }
      return _named[e.toLowerCase()] ?? m.group(0)!;
    });

final _tagName = RegExp(r'^(/?)([a-zA-Z][a-zA-Z0-9:]*)');
final _colspan = RegExp(r"""colspan\s*=\s*["']?\s*([0-9]+)""", caseSensitive: false);
final _rowspan = RegExp(r"""rowspan\s*=\s*["']?\s*([0-9]+)""", caseSensitive: false);
final _space = RegExp(r'\s+');

/// A tag found by [_tags]: its name (lower case), whether it closes, its
/// attribute text, and where it starts and ends in the text.
typedef _Tag = ({String name, bool closing, String attrs, int start, int end});

/// The tags of [text], scanned by hand in one pass (F4b review: a regex
/// with a lazy comment alternative goes quadratic on many unterminated
/// `<!--`). A comment runs to its `-->` (or the end); `<!…>` and `<?…>`
/// are skipped; a `<` with no `>` after it ends the scan (the rest is
/// text).
Iterable<_Tag> _tags(String text) sync* {
  var i = 0, gt = -1;
  final n = text.length;
  while (i < n) {
    final lt = text.indexOf('<', i);
    if (lt < 0) return;
    if (text.startsWith('<!--', lt)) {
      final close = text.indexOf('-->', lt + 4);
      if (close < 0) return;
      yield (name: '', closing: false, attrs: '', start: lt, end: close + 3);
      i = close + 3;
      continue;
    }
    // The next `>` is found once and reused by every `<` before it, and a
    // `<` with another `<` before that `>` is text: the scan moves on to
    // the second one. Each character is looked at a bounded number of
    // times, so a file of stray `<5` cannot make it quadratic.
    if (gt <= lt) {
      gt = text.indexOf('>', lt + 1);
      if (gt < 0) return;
    }
    final nextLt = text.indexOf('<', lt + 1);
    if (nextLt >= 0 && nextLt < gt) {
      i = nextLt;
      continue;
    }
    final inner = text.substring(lt + 1, gt);
    final m = _tagName.firstMatch(inner);
    if (m == null) {
      // `<!DOCTYPE …>`, `<?xml …?>`: skipped. A stray `<` in text: kept as
      // text.
      if (inner.startsWith('!') || inner.startsWith('?')) {
        yield (name: '', closing: false, attrs: '', start: lt, end: gt + 1);
      }
      i = gt + 1;
      continue;
    }
    yield (name: m.group(2)!.toLowerCase(), closing: m.group(1) == '/', attrs: inner.substring(m.end), start: lt, end: gt + 1);
    i = gt + 1;
  }
}

int _span(RegExp re, String attrs, int max) {
  final v = int.tryParse(re.firstMatch(attrs)?.group(1) ?? '1') ?? 1;
  return v < 1 ? 1 : (v > max ? max : v);
}

final class _Table {
  final rows = <List<(String, int colspan, int rowspan)>>[];
  // The row and cell being read in this table.
  List<(String, int, int)>? row;
  StringBuffer? cell;
  var colspan = 1, rowspan = 1;
}

/// The HTML in [bytes] as a [Grid]: the table with the most rows. A table
/// inside a table's cell is its own table; the outer cell's text goes on
/// after it. Cells are placed by the HTML table algorithm: a `colspan` or
/// `rowspan` reserves the slots it covers (left empty: a value is never
/// copied), so the cells after it stay in their own columns (F4b review
/// I1). Throws [StatementException] (`corrupt`) when there is no table,
/// `tooLarge` past the caps.
Grid readHtml(List<int> bytes) {
  final text = decodeStatementText(bytes);
  final tables = <_Table>[];
  final stack = <_Table>[];
  var skipUntil = ''; // inside <script> or <style>
  var cells = 0;
  var pos = 0;

  void endCell(_Table t) {
    final cell = t.cell;
    if (cell != null) {
      (t.row ??= []).add((collapseHtml(cell.toString()), t.colspan, t.rowspan));
      if (++cells > maxCells) throw const StatementException(StatementError.tooLarge);
    }
    t.cell = null;
  }

  void endRow(_Table t) {
    endCell(t);
    final row = t.row;
    if (row != null) {
      t.rows.add(row);
      if (t.rows.length > maxRows) throw const StatementException(StatementError.tooLarge);
    }
    t.row = null;
  }

  for (final tag in _tags(text)) {
    final between = text.substring(pos, tag.start);
    pos = tag.end;
    if (skipUntil.isNotEmpty) {
      if (tag.closing && tag.name == skipUntil) skipUntil = '';
      continue;
    }
    final top = stack.isEmpty ? null : stack.last;
    top?.cell?.write(between);
    final name = tag.name;
    if (name.isEmpty) continue; // a comment or declaration
    final closing = tag.closing;
    switch (name) {
      case 'script' || 'style':
        if (!closing && !tag.attrs.trimRight().endsWith('/')) skipUntil = name;
      case 'table':
        if (closing) {
          if (top != null) {
            endRow(top);
            tables.add(stack.removeLast());
            // The outer cell's text goes on after the inner table.
            stack.lastOrNull?.cell?.write(' ');
          }
        } else {
          stack.add(_Table());
        }
      case 'tr':
        if (top != null) {
          endRow(top);
          if (!closing) top.row = [];
        }
      case 'td' || 'th':
        if (top != null) {
          endCell(top);
          if (!closing) {
            top.cell = StringBuffer();
            top.colspan = _span(_colspan, tag.attrs, maxColumns);
            top.rowspan = _span(_rowspan, tag.attrs, maxRows);
          }
        }
      case 'br' || 'p' || 'div':
        top?.cell?.write(' ');
    }
  }
  if (stack.isNotEmpty) stack.last.cell?.write(text.substring(pos));
  while (stack.isNotEmpty) {
    endRow(stack.last);
    tables.add(stack.removeLast());
  }
  if (tables.isEmpty) throw const StatementException(StatementError.corrupt);
  var best = tables.first;
  for (final t in tables) {
    if (t.rows.length > best.rows.length) best = t;
  }
  final b = GridBuilder();
  // Rows each column is still covered for by a rowspan from above: only
  // columns under the cap are ever recorded, so the map holds at most
  // [maxColumns] entries and each row's bookkeeping is bounded (F4b
  // re-review R1: unbounded coverage let a 99 KB file stall the reader).
  final covered = <int, int>{};
  for (var r = 0; r < best.rows.length; r++) {
    var c = 0;
    bool taken(int col) => (covered[col] ?? 0) > 0;
    final cellsOfRow = best.rows[r];
    for (var k = 0; k < cellsOfRow.length; k++) {
      final (text, colspan, rowspan) = cellsOfRow[k];
      while (c < maxColumns && taken(c)) {
        c++;
      }
      if (c >= maxColumns) {
        // Past the column cap: this cell and the rest of the row dropped
        // (counted; a shape problem if under the header).
        b.dropped(r, cellsOfRow.skip(k).where((x) => x.$1.isNotEmpty).length);
        break;
      }
      b.set(r, c, TextCell(text));
      if (rowspan > 1) {
        for (var j = c; j < c + colspan && j < maxColumns; j++) {
          covered[j] = rowspan;
        }
      }
      c += colspan;
    }
    // One row of each rowspan used up.
    for (final col in covered.keys.toList()) {
      final left = covered[col]! - 1;
      if (left <= 0) {
        covered.remove(col);
      } else {
        covered[col] = left;
      }
    }
  }
  // Keep blank rows: header detection skips them like a CSV's.
  final g = b.build(StatementFileKind.html);
  if (g.length < best.rows.length) {
    return Grid(StatementFileKind.html, [...g.rows, for (var i = g.length; i < best.rows.length; i++) const <Cell>[]],
        droppedCells: g.droppedCells, droppedLines: g.droppedLines);
  }
  return g;
}

/// A cell's HTML as text: tags already split off, entities decoded,
/// whitespace (and non-breaking spaces) collapsed.
String collapseHtml(String s) => decodeEntities(s).replaceAll('\u00A0', ' ').replaceAll(_space, ' ').trim();
