/// Ask's model job on the phone (T18): the `question` kind in Kotlin's model
/// lane (one model engine at a time: a read holding it makes the sheet's
/// start return busy). It reads the saved waiting question, asks the model
/// for a query only, checks it, and saves the run; the sheet shows it.
/// Device only. Logs no question, answer or payee.
library;

import 'package:flutter/foundation.dart';
import 'package:money_storage/money_storage.dart' show LedgerStore;

import '../app/own_categories.dart' show useCategoryPrefs;
import '../app/ask.dart';
import '../app/insights.dart' show AskVocabulary;
import 'ai_jobs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'ledger.dart';
import 'ledger_snapshot.dart';
import 'track_from.dart';

/// The job kind (Kotlin `AiJobWorker.LANES`: the model lane).
const questionJob = 'question';

/// The local model as Ask uses it on the phone.
class DeviceAskModel implements AskModel {
  DeviceAskModel(this.api, this.jobs);
  final CaptureApi api;
  final AiJobs jobs;

  @override
  Future<bool> available() => modelInstalled(api);

  @override
  Future<bool> start() => jobs.start(questionJob);

  @override
  Future<void> cancel() => jobs.cancel(questionJob);

  @override
  Future<bool> running() async {
    await jobs.reload();
    return jobs.runningKind(questionJob);
  }
}

/// Runs the saved waiting question through the model (the job's body).
/// Nothing waits, or another question was asked meanwhile: nothing saved.
/// A run stopped while the model reads saves nothing, so the next run (or
/// the sheet opening) reads the question again.
Future<void> runQuestionJob(
  CaptureApi api, {
  LedgerStore? ledger,
  DateTime Function() clock = DateTime.now,
  Future<bool> Function()? modelReady,
  Future<String> Function(String system, String message)? propose,
}) async {
  final log = AskLog(CaptureKeyValueStore(api));
  final run = await log.current();
  if (run == null || run.status != AskStatus.waiting) return;
  final vocab = await withLedger(api, ledger, (store) async {
    if (store == null) return const AskVocabulary();
    final from = await loadTrackFrom(api, now: clock);
    // Labelled payments by their label (T20): "Rapido last month".
    final (:labels, quickLabels: _, ownUpiId: _) = await quickLabelState(api);
    await useCategoryPrefs(prefsOf(api));
    return askVocabularyOf(await snapshotFromLedger(store, trackFrom: from, now: clock(), labels: labels));
  });
  final AskRun next;
  if (!await (modelReady ?? () => modelInstalled(api))()) {
    next = run.byRules(vocab, AskNote.noModel);
  } else {
    next = await answerQuestion(
      run,
      vocab,
      now: clock(),
      propose: propose ?? (system, message) async => (await api.llmPropose(system, message)).raw,
    );
    if (await _stopped(api)) return;
  }
  if (!await log.replace(run, next)) debugPrint('Ask: a newer question was asked; this answer is dropped');
}

Future<bool> _stopped(CaptureApi api) async {
  try {
    return await api.jobCancelled();
  } on Object {
    return false;
  }
}
