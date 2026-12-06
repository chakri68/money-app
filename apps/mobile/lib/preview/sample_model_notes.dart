import 'dart:async';
import 'dart:convert';

import '../app/kv.dart';
import '../app/model_notes.dart';
import '../app/prefs.dart';

/// The preview's saved notes for the model (F3): made up.
const sampleModelNotes = [
  'Payments to Zepto are groceries',
  'ravi@okaxis is my rent',
  'Swiggy Instamart is groceries, not food',
];

/// What the sample try finds on the sample payments (the categories as
/// shown): three of four change.
List<NotesTryChange> sampleTryResults() => const [
  NotesTryChange(
    eventId: 1,
    amountMinor: 64000,
    credit: false,
    nameBefore: 'Zepto',
    nameAfter: 'Zepto',
    categoryBefore: 'shopping',
    categoryAfter: 'groceries',
  ),
  NotesTryChange(
    eventId: 2,
    amountMinor: 1800000,
    credit: false,
    nameBefore: 'Ravi',
    nameAfter: 'Ravi',
    categoryBefore: 'transfers',
    categoryAfter: 'bills',
  ),
  NotesTryChange(
    eventId: 3,
    amountMinor: 45000,
    credit: false,
    nameBefore: 'Swiggy',
    nameAfter: 'Swiggy',
    categoryBefore: 'food',
    categoryAfter: 'food',
  ),
  NotesTryChange(
    eventId: 4,
    amountMinor: 112000,
    credit: false,
    nameBefore: 'Swiggy Instamart',
    nameAfter: 'Swiggy Instamart',
    categoryBefore: 'food',
    categoryAfter: 'groceries',
  ),
];

/// The preview's stored entries for `?open=` [open]: the sample notes, and
/// for `modelnotes-try` a finished try of them.
Map<String, String> sampleModelNotesEntries(String? open, DateTime now) => {
  Prefs.modelNotes.key: Prefs.modelNotes.encode(sampleModelNotes)!,
  if (open == 'modelnotes-try')
    NotesTryLog.key: jsonEncode(
      NotesTryRun(
        notes: sampleModelNotes,
        at: now,
        status: NotesTryStatus.done,
        total: 4,
        results: sampleTryResults(),
      ).toJson(),
    ),
};

/// The model jobs for the preview: a try "reads" the sample payments in
/// [delay]; a re-read starts at once (nothing is read).
class SampleNotesJobs implements NotesJobs {
  SampleNotesJobs(this.store, {this.delay = const Duration(seconds: 2), this.done});
  final KeyValueStore store;
  final Duration delay;
  final void Function()? done;
  Timer? _timer;

  @override
  Future<bool> startTry() async {
    _timer ??= Timer(delay, () async {
      _timer = null;
      final log = NotesTryLog(store);
      final run = await log.current();
      if (run == null || run.status != NotesTryStatus.waiting) return;
      var next = run.running(total: sampleTryResults().length);
      for (final r in sampleTryResults()) {
        next = next.withResult(r);
      }
      await log.replace(run, next.done());
      done?.call();
    });
    return true;
  }

  @override
  Future<bool> tryRunning() async => _timer != null;

  @override
  Future<void> cancelTry() async {
    _timer?.cancel();
    _timer = null;
  }

  @override
  Future<bool> startReread() async => true;
}
