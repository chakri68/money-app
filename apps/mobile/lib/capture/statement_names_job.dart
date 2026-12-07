/// The statement names pass on the phone (F4g): after the read job has
/// read every money message, the model suggests a payee name and a
/// category for statement rows that no message names (payments only
/// statements back, rows waiting in Review), one row at a time.
///
/// - **Model lane, polite**: it is a step of the read job taken only when
///   no money message waits, [backlogRound] rows at a time, so messages
///   that arrive meanwhile are read first (F4g review I1). A backlog (more
///   than [backlogThreshold] rows) runs only while charging with the screen
///   off, whatever "Read now" says: Read now is for messages, never a
///   statement's thousands of rows (I2). Stop ends it between rows.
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

import 'ai_read.dart' show backlogPause, backlogRound, backlogThreshold, loadNotes, maxReadFailures;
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

/// Where the names pass notes it is done for a model, prompt and set of
/// imports: the next read job skips the scan while it holds (F4g review M6).
const statementNamesDoneKey = 'statementNames:done';

/// What one batch of the names pass did: whether the ledger [changed], and
/// whether [more] rows wait (the read job plans its messages again first).
typedef NamesStep = ({bool changed, bool more});

/// What [nameStatementRows] has done for [model]: the model, the prompt,
/// the finished imports (a new import, an undo or a re-import changes it)
/// and the candidate rows' fingerprint (`statementNamesFingerprint`).
Future<String> _namesSignature(LedgerStore ledger, String model) async {
  final done = [
    for (final i in await ledger.statementImports())
      if (i.state == StatementImportState.done) i.id,
  ]..sort();
  // And the rows' own state: a payment that lost its message, a row moved
  // into Review (F4g re-review: no import changes then).
  return '$model|$statementNamesVersion|${done.join(',')}|${await ledger.statementNamesFingerprint()}';
}

/// Names at most [batch] statement rows of [ledger] that still need a name
/// with [model] (see the library comment), then returns so the read job
/// can read any message that arrived meanwhile first (F4g review I1).
/// Polite whatever "Read now" says (I2): more than [backlogThreshold] rows
/// waiting is a backlog, named only while charging with the screen off,
/// with [backlogPause] between rows. Rows in [failed] (this run's
/// failures) are not asked again in this run.
Future<NamesStep> nameStatementRows(
  CaptureApi api,
  LedgerStore ledger, {
  required String model,
  required Future<void> Function(Duration) pause,
  Set<String>? failed,
  int batch = backlogRound,
}) async {
  final signature = jsonEncode(await _namesSignature(ledger, model));
  if ((await api.aiGet(statementNamesDoneKey))[statementNamesDoneKey] == signature) return (changed: false, more: false);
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
    if (failed?.contains(c.messageId) ?? false) continue;
    todo.add(c);
  }
  if (todo.isEmpty) {
    if (failed?.isEmpty ?? true) await api.aiPut(statementNamesDoneKey, signature);
    return (changed: changed, more: false);
  }
  final notes = await loadNotes(api);
  final backlog = todo.length > backlogThreshold;
  var failures = 0;
  for (final c in todo.take(batch)) {
    if (await api.jobCancelled()) return (changed: changed, more: false);
    if (backlog && !(await api.deviceState()).allowsBacklog) {
      // Queued again; saved answers make the next run resume.
      await api.jobDefer();
      return (changed: changed, more: false);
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
      failed?.add(c.messageId);
      if (++failures >= maxReadFailures) return (changed: changed, more: false);
    }
    if (backlog) await pause(backlogPause);
  }
  return (changed: changed, more: true);
}
