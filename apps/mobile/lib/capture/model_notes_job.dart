/// Trying draft notes for the model on the phone (F3): the `notesTry` kind
/// in Kotlin's model lane (one model engine at a time, like Ask's question
/// and a receipt: an SMS read holding the model makes the start return
/// busy, and the try starts when that ends while the app is open). It reads
/// the last payments the model read again, through the notes pass only,
/// with the draft notes, and saves per payment the shown name and category
/// now and with the draft, as it goes. Device only. Logs no note, message,
/// name or amount: error types only.
library;

import 'package:flutter/foundation.dart';
import 'package:money_ingestion/money_ingestion.dart';

import '../app/model_notes.dart';
import '../app/payee.dart' show displayPayee;
import 'ai_jobs.dart';
import 'ai_read.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'formats.dart' show activeModelName, loadRuleBook;
import 'track_from.dart';

/// The job kind (Kotlin `AiJobWorker.LANES`: the model lane).
const notesTryJob = 'notesTry';

/// The model jobs as the notes page starts and stops them.
class DeviceNotesJobs implements NotesJobs {
  DeviceNotesJobs(this.jobs);
  final AiJobs jobs;

  @override
  Future<bool> startTry() => jobs.start(notesTryJob);

  @override
  Future<bool> tryRunning() async {
    await jobs.reload();
    return jobs.runningKind(notesTryJob);
  }

  /// Only the try job: never the SMS read that may hold the lane (Kotlin
  /// cancels by kind, and a stopped model job queues a read itself once its
  /// call is over: nothing is appended to the lane here).
  @override
  Future<void> cancelTry() async {
    await jobs.reload();
    if (jobs.runningKind(notesTryJob)) await jobs.cancel(notesTryJob);
  }

  /// "Read now": the owner asked, so the polite backlog rules do not hold
  /// it back.
  @override
  Future<bool> startReread() => jobs.start('read', now: true);
}

/// The last [notesTryCount] payments the active model read (newest first):
/// money messages from the track-from date on, read with this model and
/// prompt, whose reading moves money or is an upcoming payment.
List<StoredEvent> recentReadPayments(
  List<StoredEvent> events,
  Map<int, AiRead> reads,
  RuleBook book,
  String model, {
  required DateTime from,
  int count = notesTryCount,
}) {
  final out = <StoredEvent>[];
  final newest = [...events]..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
  for (final e in newest) {
    final r = reads[e.id];
    if (r == null || !r.isCurrent(model) || !isTracked(e.message, from) || !needsAiReading(e.body)) continue;
    if (book.match(e.body)?.$1.kind == RuleKind.ignore) continue;
    final o = readingFor(e.body, book, r, sentAt: e.message.sentAt);
    if (o.status == ObservationStatus.needsReview || !(o.movesMoney || o.kind == ObservationKind.upcoming)) continue;
    out.add(e);
    if (out.length == count) break;
  }
  return out;
}

/// What a payment shows now ([before]) and with the draft ([after]).
NotesTryChange tryChange(StoredEvent e, Observation before, Observation after) => NotesTryChange(
  eventId: e.id,
  amountMinor: before.amountMinor ?? 0,
  credit: before.direction == Direction.credit,
  nameBefore: displayPayee(before.counterparty, merchant: before.merchantSuggestion),
  nameAfter: displayPayee(after.counterparty, merchant: after.merchantSuggestion),
  categoryBefore: before.categorySuggestion,
  categoryAfter: after.categorySuggestion,
);

/// The job's body: the saved try, while it waits, read and saved as it
/// goes (a try asked for meanwhile is read next by the same run). Stopped
/// while the model reads: that answer is not saved. A try changed or
/// stopped by the owner meanwhile is never written over ([NotesTryLog]'s
/// compare-and-set). [propose] stands in for the model in tests.
Future<void> runNotesTryJob(CaptureApi api, {Future<String> Function(String system, String message)? propose}) async {
  final log = NotesTryLog(CaptureKeyValueStore(api));
  final ask = propose ?? (system, message) async => (await api.llmPropose(system, message)).raw;
  while (true) {
    final run = await log.current();
    if (run == null || run.status != NotesTryStatus.waiting) return;
    var cur = run.running();
    if (!await log.replace(run, cur)) continue;
    final model = await activeModelName(api);
    if (model == null) {
      await log.replace(cur, cur.failed(NotesTryProblem.noModel));
      continue;
    }
    final reads = await loadReads(api);
    final book = await loadRuleBook(api);
    final todo = recentReadPayments(await api.events(), reads, book, model, from: await loadTrackFrom(api));
    if (todo.isEmpty) {
      await log.replace(cur, cur.failed(NotesTryProblem.nothingToTry));
      continue;
    }
    final total = cur.running(total: todo.length);
    if (!await log.replace(cur, total)) continue;
    cur = total;
    final sig = ownerNotesSignature(run.notes);
    var replaced = false;
    for (final e in todo) {
      if (await _stopped(api)) return;
      await _quietly(() => api.jobProgress(cur.results.length, todo.length));
      final read = reads[e.id]!;
      final before = readingFor(e.body, book, read, sentAt: e.message.sentAt);
      String? answer;
      if (sig.isNotEmpty && wantsOwnerNotes(read.raw)) {
        try {
          answer = await ask(ownerNotesSystemPrompt, ownerNotesInput(run.notes, e.message, read.raw));
        } on Object catch (err) {
          debugPrint('Notes try: model failed: ${err.runtimeType}');
        }
      }
      // Stopped while the model read: nothing saved.
      if (await _stopped(api)) return;
      final after = readingFor(e.body, book, read.withNotes(answer, sig), sentAt: e.message.sentAt);
      final next = cur.withResult(tryChange(e, before, after));
      if (!await log.replace(cur, next)) {
        replaced = true;
        break;
      }
      cur = next;
    }
    if (!replaced) await log.replace(cur, cur.done());
  }
}

Future<bool> _stopped(CaptureApi api) async {
  try {
    return await api.jobCancelled();
  } on Object {
    return false;
  }
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object catch (e) {
    debugPrint('Notes try step failed: ${e.runtimeType}');
  }
}
