/// Row keys (D4), references (D7) and the format signature (plan §3.5).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:money_ingestion/money_ingestion.dart' show Direction, Region, india;

import 'checks.dart' show RowOrder, chronologicalOrder, dateOrderOfRows;
import 'grid.dart';
import 'rows.dart';

/// Hex characters of SHA-256 kept in a row key (128 bits).
const _keyHexLength = 32;

/// The message id of a statement row with [key]: `stmt:<key>`.
String statementMessageId(String key) => 'stmt:$key';

/// The key part of a `stmt:<key>` message id, else null.
String? statementRowKey(String messageId) => messageId.startsWith('stmt:') ? messageId.substring(5) : null;

String _tuple(String accountId, StatementRow r) => [
      'v1',
      accountId,
      r.day.iso,
      r.direction == Direction.debit ? 'debit' : 'credit',
      '${r.amountMinor}',
      r.balanceMinor == null ? '-' : '${r.balanceMinor}',
    ].join('|');

/// Each row's key (D4), in [rows]' order: SHA-256 of `v1 | account id |
/// day | direction | amount | balance after (or -) | ordinal`, where the
/// ordinal counts identical tuples **earlier in time**: rows are numbered
/// oldest first, by [order] (the order continuity proved, else the one the
/// dates say), so the oldest-first and newest-first exports of one
/// statement give each row the same key, not just the same set of keys.
/// Narration, file kind and format are not in it, so the same statement
/// as CSV and as XLS, or two overlapping months, give the same keys.
List<String> rowKeys(String accountId, List<StatementRow> rows, {RowOrder? order}) {
  final seen = <String, int>{};
  final keys = List<String>.filled(rows.length, '');
  for (final i in chronologicalOrder(rows, order ?? dateOrderOfRows(rows))) {
    final t = _tuple(accountId, rows[i]);
    final ordinal = seen[t] ?? 0;
    seen[t] = ordinal + 1;
    keys[i] = sha256.convert(utf8.encode('$t|$ordinal')).toString().substring(0, _keyHexLength);
  }
  return keys;
}

/// A UPI RRN: 12 digits standing alone (not part of a word, and not a
/// phone-number UPI id such as `919876543210@bank`).
final _rrn = RegExp(r'(?<![0-9A-Za-z])[0-9]{12}(?![0-9A-Za-z@])');

/// Each row's reference (D7), or null: a UPI RRN (12 digits) in the
/// narration when it has exactly one, else the reference column with
/// leading zeros removed, when it fits the region's `referenceShape`. A
/// value found on two or more rows of [rows] **in the same direction** is
/// no row's reference (cheque columns of zeros, a mandate id repeated
/// every month); a debit and its reversal sharing an RRN keep it (D6b
/// makes the opposite direction safe).
List<String?> rowReferences(List<StatementRow> rows, {Region? region}) {
  final shape = (region ?? india).referenceShape;
  final found = <String?>[
    for (final r in rows)
      () {
        final rrns = {for (final m in _rrn.allMatches(r.narration)) m.group(0)!};
        if (rrns.length == 1) return rrns.single;
        final cell = r.referenceCell?.trim().replaceFirst(RegExp('^0+'), '');
        if (cell != null && cell.isNotEmpty && shape.hasMatch(cell)) return cell;
        return null;
      }(),
  ];
  String keyOf(int i) => '${rows[i].direction.name}|${found[i]}';
  final counts = <String, int>{};
  for (var i = 0; i < rows.length; i++) {
    if (found[i] != null) counts[keyOf(i)] = (counts[keyOf(i)] ?? 0) + 1;
  }
  return [for (var i = 0; i < rows.length; i++) found[i] != null && counts[keyOf(i)] == 1 ? found[i] : null];
}

/// A statement format's signature: SHA-256 (hex) of the file kind, the
/// header cells lower-cased with whitespace collapsed, and the column
/// count (trailing empty header cells not counted). Like an SMS format
/// signature, it says "this is the same file shape" without any value.
String formatSignature(StatementFileKind kind, List<Cell> header) {
  final cells = normalizedCells(header);
  return sha256.convert(utf8.encode(['v1', kind.name, cells.length, ...cells].join('\u001f'))).toString();
}
