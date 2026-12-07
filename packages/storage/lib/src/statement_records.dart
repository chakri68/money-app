/// Statement import records (F4d, schema 11): saved formats, imports, rows
/// and their counts, as `LedgerStore` returns them. No cell, narration or
/// account digits are ever logged; `toString`s say only ids and counts.
library;

import 'dart:convert';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';

/// How an import was checked (plan D3).
enum StatementImportMode {
  /// Balance continuity or the printed totals passed: rows are trusted
  /// evidence (reader `statement:<formatId>`).
  checked,

  /// Nothing checked the amounts: rows attach to payments messages give and
  /// otherwise wait in Review (reader `statement-unchecked:<formatId>`).
  matchOnly,
}

/// Where an import is (plan §7).
enum StatementImportState {
  staged,
  deciding,
  done,
  undoing,
  undone,

  /// Its decide failed [maxImportFailures] times on an unexpected error:
  /// it holds no lane and is not resumed; Undo still works (F4e review I2).
  failed,
}

/// Decide runs in a row an import may fail before it is [StatementImportState.failed].
const maxImportFailures = 3;

/// A saved statement format: one file shape of one account (F4c R1: the
/// institution and the last 4 are fixed per format, so every import of it
/// keys its rows on one account).
final class StatementFormatRecord {
  final int id;
  final String signature;
  final String name;
  final String institutionId;
  final String accountMask;
  final AccountType accountType;

  /// `StatementMapping.toJson()` as saved (JSON `{"v":2,…}`).
  final String mappingJson;

  /// Which date dates its rows (R4).
  final StatementDateColumn dateColumn;
  final DateTime createdAt;
  final DateTime updatedAt;

  const StatementFormatRecord({
    required this.id,
    required this.signature,
    required this.name,
    required this.institutionId,
    required this.accountMask,
    required this.accountType,
    required this.mappingJson,
    this.dateColumn = StatementDateColumn.transaction,
    required this.createdAt,
    required this.updatedAt,
  });

  /// The ledger account of the format's rows.
  String get accountId => accountIdFor(institutionId, accountMask);

  /// The reader of this format's rows in [mode] (`statementParser` in
  /// `packages/statements` gives the same, from the format id).
  String readerFor(StatementImportMode mode) =>
      mode == StatementImportMode.checked ? '$checkedStatementReaderPrefix$id' : '$uncheckedStatementReaderPrefix$id';

  @override
  String toString() => 'StatementFormatRecord($id)';
}

/// One row to stage: the message and reading `statementRow` (in
/// `packages/statements`) built for it, and the columns the reading does
/// not carry.
final class StatementRowInput {
  final SourceMessage message;
  final Observation reading;
  final int? balanceMinor;

  /// The value date, when the file has one.
  final DateTime? valueDay;

  const StatementRowInput({required this.message, required this.reading, this.balanceMinor, this.valueDay});

  @override
  String toString() => 'StatementRowInput(${message.id})';
}

/// The result of an import (counts only).
final class StatementCounts {
  /// Rows in the import.
  final int rows;

  /// Rows on a payment that other evidence (a message, another import's
  /// row) also backs.
  final int matched;

  /// Rows that are their payment's only evidence (new payments).
  final int added;

  /// Rows waiting in Review.
  final int review;

  /// Rows linked to nothing: withdrawn (undone), or a reading that moves no
  /// money.
  final int other;

  const StatementCounts({
    required this.rows,
    required this.matched,
    required this.added,
    required this.review,
    required this.other,
  });

  Map<String, Object?> toJson() => {
    'v': 1,
    'rows': rows,
    'matched': matched,
    'added': added,
    'review': review,
    'other': other,
  };

  /// Null for anything but a v1 object of ints.
  static StatementCounts? fromJson(String? json) {
    if (json == null) return null;
    try {
      final j = jsonDecode(json);
      if (j is! Map || j['v'] != 1) return null;
      int n(String k) => j[k] is int ? j[k] as int : throw const FormatException();
      return StatementCounts(
        rows: n('rows'),
        matched: n('matched'),
        added: n('added'),
        review: n('review'),
        other: n('other'),
      );
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is StatementCounts &&
      other.rows == rows &&
      other.matched == matched &&
      other.added == added &&
      other.review == review &&
      other.other == this.other;

  @override
  int get hashCode => Object.hash(rows, matched, added, review, other);

  @override
  String toString() => 'StatementCounts($rows rows: $matched matched, $added new, $review review, $other other)';
}

/// One statement import.
final class StatementImportRecord {
  final int id;
  final int formatId;
  final String accountId;
  final String fileKind;

  /// `YYYY-MM-DD`.
  final String? periodFrom;
  final String? periodTo;
  final int rows;
  final StatementImportMode mode;

  /// The checks' result as saved (JSON object, counts only).
  final String checksJson;
  final int? openingMinor;
  final int? closingMinor;
  final StatementImportState state;

  /// The next position the job decides (import or undo).
  final int cursor;

  /// The result, once done.
  final StatementCounts? counts;

  /// Decide runs in a row that failed on an unexpected error.
  final int failures;
  final DateTime createdAt;
  final DateTime? finishedAt;
  final DateTime? undoneAt;

  const StatementImportRecord({
    required this.id,
    required this.formatId,
    required this.accountId,
    required this.fileKind,
    this.periodFrom,
    this.periodTo,
    required this.rows,
    required this.mode,
    required this.checksJson,
    this.openingMinor,
    this.closingMinor,
    required this.state,
    required this.cursor,
    this.counts,
    this.failures = 0,
    required this.createdAt,
    this.finishedAt,
    this.undoneAt,
  });

  /// A check that ran failed (continuity, totals or the shape), or the
  /// direction rests on a convention the owner did not confirm, so the
  /// owner chose match-only and the rows' directions are unchecked: "Add
  /// all" must say so (F4e review I1, F4f review I1). From the saved
  /// checks' `failed` flag.
  bool get checksFailed {
    try {
      final j = jsonDecode(checksJson);
      return j is Map && j['failed'] == true;
    } on FormatException {
      return false;
    }
  }

  @override
  String toString() => 'StatementImportRecord($id, ${state.name}, $cursor/$rows)';
}

/// One stored statement row (the message `stmt:<key>`): its fields and its
/// narration (the row's "message text").
final class StatementRowRecord {
  final String messageId;
  final String accountId;

  /// `YYYY-MM-DD`.
  final String day;
  final int amountMinor;
  final Direction direction;
  final int? balanceMinor;
  final String? valueDay;
  final String narration;
  final String? reference;

  /// The imports that have it, oldest first.
  final List<int> importIds;

  const StatementRowRecord({
    required this.messageId,
    required this.accountId,
    required this.day,
    required this.amountMinor,
    required this.direction,
    this.balanceMinor,
    this.valueDay,
    required this.narration,
    this.reference,
    required this.importIds,
  });

  @override
  String toString() => 'StatementRowRecord($messageId)';
}

/// How far a decide or undo run got.
typedef StatementProgress = ({int done, int total});

/// `YYYY-MM-DD` of [t]'s local day.
String statementDay(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year.toString().padLeft(4, '0')}-${two(l.month)}-${two(l.day)}';
}

/// Local noon of the `YYYY-MM-DD` day [day] (plan D1), or null if it is not
/// one.
DateTime? statementNoon(String day) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(day);
  if (m == null) return null;
  final t = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), 12);
  return statementDay(t) == day ? t : null;
}

/// The owner settled a statement row that no longer waits in Review: it was
/// decided again first (a late SMS or another import recorded it). Nothing
/// was settled. [txnId] is the payment it is on now ("Already recorded"
/// when not null: key on it, not on [decision], the last decision's name,
/// which reads `skip` for a row kept where it was).
final class StatementRowNotWaiting implements Exception {
  final String decision;
  final String? txnId;
  const StatementRowNotWaiting(this.decision, this.txnId);

  @override
  String toString() => 'StatementRowNotWaiting($decision)';
}

/// Another import is being decided or undone: imports and undos run one at
/// a time, in one lane (F4d review M1). [importId] is the one running.
final class StatementLaneBusy implements Exception {
  final int importId;
  const StatementLaneBusy(this.importId);

  @override
  String toString() => 'StatementLaneBusy($importId)';
}

/// Which of a statement's dates its rows are dated by (F4c re-review R4):
/// stored per format. Two formats of one account dated by different
/// columns put one movement on two days, which the overlap check flags.
enum StatementDateColumn {
  /// The transaction (or posting) date: the default, and preferred when a
  /// file has both.
  transaction,

  /// The value date.
  value,
}

/// How a file's rows differ from what earlier live imports of its account
/// hold where their periods overlap (plan §3.6.4, F4a review Minor 5),
/// counts only. Rows the same (same key, same narration) are not counted:
/// importing them again changes nothing.
final class StatementOverlap {
  const StatementOverlap({
    required this.from,
    required this.to,
    required this.importIds,
    this.added = 0,
    this.missing = 0,
    this.changed = 0,
    this.otherKeys = 0,
    this.dateColumnsDiffer = false,
  });

  /// The overlap's first and last day, `YYYY-MM-DD`.
  final String from;
  final String to;

  /// The earlier live imports it overlaps, oldest first.
  final List<int> importIds;

  /// Rows of the new file in the overlap that no earlier import has.
  final int added;

  /// Rows earlier imports have in the overlap that the new file does not.
  final int missing;

  /// Rows with the same key whose narration differs.
  final int changed;

  /// Of [added], rows matching a [missing] one on day, direction and
  /// amount: probably the same movements under other keys (an export with
  /// and one without a balance column). The matcher counts them once (F4c
  /// I2); shown so the owner knows why.
  final int otherKeys;

  /// An overlapping import's format dates its rows by another column (R4).
  final bool dateColumnsDiffer;

  @override
  String toString() =>
      'StatementOverlap($from..$to, imports $importIds: +$added -$missing ~$changed, $otherKeys other keys, '
      'dates ${dateColumnsDiffer ? 'differ' : 'agree'})';
}

/// A statement row the names pass may name (F4g): its narration (the
/// pass's only input besides the owner's notes), its direction, and the
/// display fields its reading has now.
final class StatementNameCandidate {
  const StatementNameCandidate({
    required this.messageId,
    required this.narration,
    required this.direction,
    this.merchant,
    this.category,
  });
  final String messageId;
  final String narration;
  final Direction direction;
  final String? merchant;
  final String? category;

  /// Never the narration.
  @override
  String toString() => 'StatementNameCandidate($messageId)';
}

/// An account's balance as a statement printed it on [day] (`yyyy-mm-dd`):
/// held, or owed for a card (F4g). Never today's balance.
final class StatementBalance {
  const StatementBalance({
    required this.accountId,
    required this.day,
    required this.balanceMinor,
    required this.importId,
    this.checked = true,
  });
  final String accountId;
  final String day;
  final int balanceMinor;
  final int importId;

  /// From a checked import whose balances followed; false: as printed by
  /// a file whose checks failed or could not run (F4g review M4).
  final bool checked;

  @override
  String toString() => 'StatementBalance($accountId, $day)';
}
