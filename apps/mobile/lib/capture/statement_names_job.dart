/// The statement names pass on the phone (F4g): after the read job has
/// read every money message, the model suggests a payee name and a
/// category for statement rows that no message names (payments only
/// statements back, rows waiting in Review), one row at a time.
///
/// - **Model lane, polite**: it is a phase of the read job (never blocking
///   SMS reads, which come first), under the same rules: a backlog (more
///   than [backlogThreshold] rows) only while charging with the screen off,
///   unless "Read now"; Stop ends it between rows.
/// - **Resumable, saved per row**: each answer is saved under
///   `stmtname:<message id>` with the model and prompt that made it, then
///   applied to the ledger (`nameStatementRow`: the row's display fields,
///   the same payment). A row named with the current model and prompt is
///   never asked again; a saved answer the ledger lost (an undo and
///   re-import) is applied again without a call.
/// - **Display fields only** (ADR-003): `statementNameFrom` validates the
///   answer (a name grounded in the narration, a reading category, never
///   income for money out). The owner's choices and payee memory still
///   win (`shownCategory`), and a message's name wins over a statement's
///   (storage's reader rank).
/// - **Owner notes** (F3) go in the same slot as the notes pass: one call,
///   no extra pass. Saving new notes renames only rows not named yet, as
///   notes apply to new readings only.
///
/// Never logs a narration, a name or an answer: error types only.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'ai_read.dart' show backlogPause, backlogThreshold, loadNotes, maxReadFailures, readPace, ReadPace;
import 'capture_api.dart';

/// Where a row's answer is saved: `stmtname:<message id>`.
const statementNameKey = 'stmtname:';

/// A row's saved answer: what the model and prompt gave (nulls: nothing
/// usable), with the owner's notes' signature it was asked with.
@immutable
class StatementNameRecord {
  const StatementNameRecord({required this.model, required this.version, this.merchant, this.category, this.notes = ''});
  final String model;
  final String version;
  final String? merchant;
  final String? category;
  final String notes;

  bool isCurrent(String activeModel) => model == activeModel && version == statementNamesVersion;

  Map<String, Object?> toJson() => {
    'model': model,
    'version': version,
    'merchant': ?merchant,
    'category': ?category,
    if (notes.isNotEmpty) 'notes': notes,
  };

  static StatementNameRecord? fromJson(String json) {
    try {
      final j = jsonDecode(json);
      if (j is! Map) return null;
      return StatementNameRecord(
        model: j['model'] as String,
        version: j['version'] as String,
        merchant: j['merchant'] as String?,
        category: j['category'] as String?,
        notes: j['notes'] as String? ?? '',
      );
    } on Object {
      return null;
    }
  }
}

/// The saved answers, by message id.
Future<Map<String, StatementNameRecord>> loadStatementNames(CaptureApi api) async => {
  for (final MapEntry(:key, :value) in (await api.aiGet(statementNameKey)).entries)
    key.substring(statementNameKey.length): ?StatementNameRecord.fromJson(value),
};

/// Names the statement rows of [ledger] that still need a name with
/// [model] (see the library comment). [now]: "Read now", never a backlog.
/// Returns whether the ledger changed.
Future<bool> nameStatementRows(
  CaptureApi api,
  LedgerStore ledger, {
  required String model,
  required bool now,
  required Future<void> Function(Duration) pause,
}) async {
  var changed = false;
  final saved = await loadStatementNames(api);
  final todo = <StatementNameCandidate>[];
  for (final c in await ledger.statementRowsToName()) {
    final r = saved[c.messageId];
    if (r != null && r.isCurrent(model)) {
      // Asked already: the ledger has the answer, or gets it again.
      if ((r.merchant != null || r.category != null) && (c.merchant != r.merchant || c.category != r.category)) {
        await ledger.nameStatementRow(c.messageId, merchant: r.merchant, category: r.category);
        changed = true;
      }
      continue;
    }
    todo.add(c);
  }
  if (todo.isEmpty) return changed;
  final notes = await loadNotes(api);
  final backlog = readPace(todo.length, now: now) == ReadPace.backlog;
  var failures = 0;
  for (final c in todo) {
    if (await api.jobCancelled()) return changed;
    if (backlog && !(await api.deviceState()).allowsBacklog) {
      // Queued again; saved answers make the next run resume.
      await api.jobDefer();
      return changed;
    }
    try {
      var answer = (merchant: null as String?, category: null as String?);
      if (wantsStatementName(c.narration)) {
        final r = await api.llmPropose(
          statementNamesSystemPrompt,
          statementNamesInput(c.narration, c.direction, notes: notes.notes),
        );
        answer = statementNameFrom(r.raw, c.narration, c.direction);
      }
      final record = StatementNameRecord(
        model: model,
        version: statementNamesVersion,
        merchant: answer.merchant,
        category: answer.category,
        notes: notes.signature,
      );
      await api.aiPut('$statementNameKey${c.messageId}', jsonEncode(record.toJson()));
      if (answer.merchant != c.merchant || answer.category != c.category) {
        await ledger.nameStatementRow(c.messageId, merchant: answer.merchant, category: answer.category);
        changed = true;
      }
      failures = 0;
    } on Object catch (e) {
      // Never the narration or the answer: only the kind of error.
      debugPrint('Statement name failed: ${e.runtimeType}');
      if (++failures >= maxReadFailures) return changed;
    }
    if (backlog) await pause(backlogPause);
  }
  return changed;
}
