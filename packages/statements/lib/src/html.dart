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

final _tag = RegExp(r'<(/?)([a-zA-Z][a-zA-Z0-9:]*)([^>]*)>|<!--[\s\S]*?-->|<![^>]*>');
final _colspan = RegExp(r'''colspan\s*=\s*["']?\s*([0-9]+)''', caseSensitive: false);
final _space = RegExp(r'\s+');

final class _Table {
  final rows = <List<(String, int)>>[];
  // The row and cell being read in this table.
  List<(String, int)>? row;
  StringBuffer? cell;
  var span = 1;
}

/// The HTML in [bytes] as a [Grid]: the table with the most rows. A table
/// inside a table's cell is its own table; the outer cell's text goes on
/// after it. Throws [StatementException] (`corrupt`) when there is no
/// table, `tooLarge` past the caps.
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
      (t.row ??= []).add((collapseHtml(cell.toString()), t.span));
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

  for (final m in _tag.allMatches(text)) {
    final between = text.substring(pos, m.start);
    pos = m.end;
    if (skipUntil.isNotEmpty) {
      if (m.group(1) == '/' && m.group(2)?.toLowerCase() == skipUntil) skipUntil = '';
      continue;
    }
    final top = stack.isEmpty ? null : stack.last;
    top?.cell?.write(between);
    final name = m.group(2)?.toLowerCase();
    if (name == null) continue; // a comment or declaration
    final closing = m.group(1) == '/';
    switch (name) {
      case 'script' || 'style':
        if (!closing && !(m.group(3) ?? '').trimRight().endsWith('/')) skipUntil = name;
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
            final span = int.tryParse(_colspan.firstMatch(m.group(3) ?? '')?.group(1) ?? '1') ?? 1;
            top.span = span < 1 ? 1 : (span > maxColumns ? maxColumns : span);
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
  for (var r = 0; r < best.rows.length; r++) {
    var c = 0;
    for (final (text, span) in best.rows[r]) {
      b.set(r, c, TextCell(text));
      c += span;
      if (c > maxColumns) throw const StatementException(StatementError.tooLarge);
    }
  }
  // Keep blank rows: header detection skips them like a CSV's.
  final g = b.build(StatementFileKind.html);
  if (g.length < best.rows.length) {
    return Grid(StatementFileKind.html, [...g.rows, for (var i = g.length; i < best.rows.length; i++) const <Cell>[]]);
  }
  return g;
}

/// A cell's HTML as text: tags already split off, entities decoded,
/// whitespace (and non-breaking spaces) collapsed.
String collapseHtml(String s) => decodeEntities(s.replaceAll(RegExp(r'<[^>]*>'), ' ')).replaceAll(' ', ' ').replaceAll(_space, ' ').trim();
