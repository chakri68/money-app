/// Row keys (D4), references (D7) and the format signature (plan §3.5).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:money_ingestion/money_ingestion.dart' show Direction, Region, india;

import 'checks.dart' show normalizeHeader;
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

/// Each row's key (D4): SHA-256 of `v1 | account id | day | direction |
/// amount | balance after (or -) | ordinal`, where the ordinal counts
/// identical tuples earlier in [rows] (file order). Narration, file kind
/// and format are not in it, so the same statement as CSV and as XLS, or
/// two overlapping months, give the same keys.
List<String> rowKeys(String accountId, List<StatementRow> rows) {
  final seen = <String, int>{};
  return [
    for (final r in rows)
      () {
        final t = _tuple(accountId, r);
        final ordinal = seen[t] ?? 0;
        seen[t] = ordinal + 1;
        return sha256.convert(utf8.encode('$t|$ordinal')).toString().substring(0, _keyHexLength);
      }(),
  ];
}

/// A UPI RRN: 12 digits standing alone.
final _rrn = RegExp(r'(?<![0-9])[0-9]{12}(?![0-9])');

/// Each row's reference (D7), or null: a UPI RRN (12 digits) in the
/// narration when it has exactly one, else the reference column with
/// leading zeros removed, when it fits the region's `referenceShape`. A
/// value found on two or more rows of [rows] is no row's reference
/// (cheque columns of zeros, a mandate id repeated every month).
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
  final counts = <String, int>{};
  for (final f in found) {
    if (f != null) counts[f] = (counts[f] ?? 0) + 1;
  }
  return [for (final f in found) f != null && counts[f] == 1 ? f : null];
}

/// A statement format's signature: SHA-256 (hex) of the file kind, the
/// header cells lower-cased with whitespace collapsed, and the column
/// count (trailing empty header cells not counted). Like an SMS format
/// signature, it says "this is the same file shape" without any value.
String formatSignature(StatementFileKind kind, List<Cell> header) {
  final cells = [for (final c in header) normalizeHeader(c.text)];
  while (cells.isNotEmpty && cells.last.isEmpty) {
    cells.removeLast();
  }
  return sha256.convert(utf8.encode(['v1', kind.name, cells.length, ...cells].join('\u001f'))).toString();
}
