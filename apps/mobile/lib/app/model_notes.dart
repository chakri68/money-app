/// Notes for the model (F3): the owner's short lines on how payees are named
/// and payments categorised, read by the model's *notes pass* for each new
/// money reading (`packages/ingestion`'s `owner_notes.dart`: a second,
/// narrow call that can only change the display fields, never amounts,
/// direction, accounts or kinds; ADR-003's validation is unchanged).
///
/// The notes themselves are a setting (`Prefs.modelNotes`, F5: backed up
/// like every setting, inside the encrypted container). This file holds
/// what the screens need around them, capture-free (the preview shows it):
/// - trying a draft before saving it: the `notesTry` job (model lane,
///   ADR-002) reads the last [notesTryCount] payments again with the draft
///   and saves, per payment, the shown name and category now and with the
///   draft ([NotesTryRun], `modelNotes:try`, device-only);
/// - "Re-read recent payments with these notes": a request
///   ([NotesReread], `modelNotes:reread`, device-only) that the SMS read job
///   honours for payments of the last [notesRereadDays] days read with other
///   notes, then the read job started (it keeps the owner's choices:
///   categories set for a payment or a payee, labels and payee memory win
///   over the model, as for any reading).
///
/// Notes are owner content: never logged, never in a key; only error types
/// are logged.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:money_ingestion/money_ingestion.dart' show ownerNotesSignature;

import 'kv.dart';
import 'prefs.dart';

/// How many recent payments "Try on recent messages" reads.
const notesTryCount = 10;

/// How far back "Re-read recent payments with these notes" goes.
const notesRereadDays = 30;

/// A request to read the payments received since [since] again with the
/// notes [notes] names (`ownerNotesSignature`): the read job re-reads a
/// money message of that window whose reading was made with other notes.
/// A request for notes since changed does nothing (saving notes applies to
/// new readings only, unless the owner asks again).
@immutable
final class NotesReread {
  const NotesReread({required this.since, required this.notes, this.terms = const []});
  final DateTime since;
  final String notes;

  /// Only messages that mention one of these (lower case: a payee's name or
  /// UPI id, from the payment a note was written on); empty: every message.
  /// A note about one payee re-reads that payee's messages, not a month of
  /// all of them (owner, 2026-12-22: hundreds of payments a month).
  final List<String> terms;

  /// Whether a message received at [receivedAt], read with the notes
  /// [readWith] names, with text [body], is read again.
  bool covers(DateTime receivedAt, String readWith, {String body = ''}) =>
      !receivedAt.isBefore(since) && readWith != notes && (terms.isEmpty || _mentions(body));

  bool _mentions(String body) {
    final b = body.toLowerCase();
    return terms.any(b.contains);
  }

  /// [about] cleaned into [terms]: lower case, spaces collapsed, each once,
  /// at least 3 characters; empty when none is left (then every message).
  static List<String> termsOf(Iterable<String?> about) => {
    for (final a in about)
      if (a?.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ') case final t? when t.length >= 3) t,
  }.toList();

  Map<String, Object?> toJson() => {
    'since': since.millisecondsSinceEpoch,
    'notes': notes,
    if (terms.isNotEmpty) 'terms': terms,
  };

  static NotesReread? fromJson(String s) {
    try {
      final j = jsonDecode(s);
      if (j case {'since': final int since, 'notes': final String notes}) {
        final t = j['terms'];
        return NotesReread(
          since: DateTime.fromMillisecondsSinceEpoch(since),
          notes: notes,
          terms: t is List ? [for (final x in t) if (x is String && x.isNotEmpty) x] : const [],
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is NotesReread && other.since == since && other.notes == notes && other.terms.join('\n') == terms.join('\n');
  @override
  int get hashCode => Object.hash(since, notes, terms.join('\n'));
}

/// The re-read request in the shared store (`modelNotes:reread`).
class NotesRereadLog {
  NotesRereadLog(this.store);
  final KeyValueStore store;

  static const key = 'modelNotes:reread';

  /// The request, if it is for the notes [notes] names (the saved ones;
  /// empty: no notes, a request to undo what earlier notes did).
  Future<NotesReread?> current(String notes) async {
    final s = (await store.read(key))[key];
    final r = s == null ? null : NotesReread.fromJson(s);
    return r != null && r.notes == notes ? r : null;
  }

  Future<void> save(NotesReread r) => store.write(key, jsonEncode(r.toJson()));

  /// The request not yet done, whatever notes it was for.
  Future<NotesReread?> pending() async {
    final s = (await store.read(key))[key];
    return s == null ? null : NotesReread.fromJson(s);
  }

  /// A read run went through every message [r] covers: the request is
  /// done (a pass that keeps failing is not tried on every later run).
  /// A newer request saved meanwhile stays.
  Future<void> done(NotesReread r) async {
    final s = (await store.read(key))[key];
    if (s != null && NotesReread.fromJson(s) == r) await store.delete(key);
  }
}

enum NotesTryStatus {
  /// Saved; the job reads it when the model is free.
  waiting,

  /// The job is reading it.
  running,
  done,

  /// Stopped by the owner, or cut before it finished (what it read stays).
  stopped,
  failed,
}

enum NotesTryProblem {
  /// No local model on this phone.
  noModel,

  /// No payment read by the model yet.
  nothingToTry,
}

/// One payment as a try saw it: its amount, and the payee name and
/// category the app shows for it now and would show with the draft notes
/// (as the screens compute them: money received is always income, a
/// spend the model calls "other" gets the keyword table's guess). Never
/// the message text. [failed]: the model could not be asked for it, so
/// nothing is known about the draft.
@immutable
final class NotesTryChange {
  const NotesTryChange({
    required this.eventId,
    required this.amountMinor,
    required this.credit,
    required this.nameBefore,
    required this.nameAfter,
    required this.categoryBefore,
    required this.categoryAfter,
    this.failed = false,
  });

  /// A payment the model could not be asked about (its call failed).
  factory NotesTryChange.unchecked(
    int eventId,
    int amountMinor, {
    required bool credit,
    String? name,
    String? category,
  }) => NotesTryChange(
    eventId: eventId,
    amountMinor: amountMinor,
    credit: credit,
    nameBefore: name,
    nameAfter: name,
    categoryBefore: category,
    categoryAfter: category,
    failed: true,
  );

  final int eventId;
  final int amountMinor;
  final bool credit;

  /// The payee as shown (`displayPayee`), now and with the draft; null when
  /// the payment shows no payee.
  final String? nameBefore;
  final String? nameAfter;

  /// The category shown (a `Category` name), now and with the draft.
  final String? categoryBefore;
  final String? categoryAfter;
  final bool failed;

  bool get nameChanged => !failed && nameBefore != nameAfter;
  bool get categoryChanged => !failed && categoryBefore != categoryAfter;
  bool get changed => nameChanged || categoryChanged;

  Map<String, Object?> toJson() => {
    'event': eventId,
    'amount': amountMinor,
    if (credit) 'credit': true,
    'name': ?nameBefore,
    'nameAfter': ?nameAfter,
    'category': ?categoryBefore,
    'categoryAfter': ?categoryAfter,
    if (failed) 'failed': true,
  };

  static NotesTryChange? fromJson(Object? j) {
    if (j is! Map) return null;
    final (event, amount) = (j['event'], j['amount']);
    if (event is! int || amount is! int) return null;
    String? s(String k) => j[k] is String ? j[k] as String : null;
    return NotesTryChange(
      eventId: event,
      amountMinor: amount,
      credit: j['credit'] == true,
      nameBefore: s('name'),
      nameAfter: s('nameAfter'),
      categoryBefore: s('category'),
      categoryAfter: s('categoryAfter'),
      failed: j['failed'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NotesTryChange &&
      other.eventId == eventId &&
      other.amountMinor == amountMinor &&
      other.credit == credit &&
      other.nameBefore == nameBefore &&
      other.nameAfter == nameAfter &&
      other.categoryBefore == categoryBefore &&
      other.categoryAfter == categoryAfter &&
      other.failed == failed;
  @override
  int get hashCode =>
      Object.hash(eventId, amountMinor, credit, nameBefore, nameAfter, categoryBefore, categoryAfter, failed);
}

/// A try of draft [notes] on recent payments: asked for at [at], its
/// [status], how many payments it reads ([total], once known) and what it
/// found so far ([results], saved as it goes).
@immutable
final class NotesTryRun {
  const NotesTryRun({
    required this.notes,
    required this.at,
    required this.status,
    this.total = 0,
    this.results = const [],
    this.problem,
  });

  factory NotesTryRun.waiting(List<String> notes, DateTime at) =>
      NotesTryRun(notes: List.unmodifiable(notes), at: at, status: NotesTryStatus.waiting);

  final List<String> notes;
  final DateTime at;
  final NotesTryStatus status;
  final int total;
  final List<NotesTryChange> results;
  final NotesTryProblem? problem;

  /// The payments whose name or category the draft changes.
  List<NotesTryChange> get changes => [
    for (final r in results)
      if (r.changed) r,
  ];

  /// The payments the model could not be asked about.
  int get unchecked => results.where((r) => r.failed).length;

  /// Whether this run tried exactly [draft].
  bool tried(List<String> draft) => listEquals(notes, draft);

  NotesTryRun _with({NotesTryStatus? status, int? total, List<NotesTryChange>? results, NotesTryProblem? problem}) =>
      NotesTryRun(
        notes: notes,
        at: at,
        status: status ?? this.status,
        total: total ?? this.total,
        results: results ?? this.results,
        problem: problem ?? this.problem,
      );

  NotesTryRun running({int? total}) => _with(status: NotesTryStatus.running, total: total);
  NotesTryRun withResult(NotesTryChange c) => _with(results: List.unmodifiable([...results, c]));
  NotesTryRun done() => _with(status: NotesTryStatus.done);
  NotesTryRun stopped() => _with(status: NotesTryStatus.stopped);
  NotesTryRun failed(NotesTryProblem p) => _with(status: NotesTryStatus.failed, problem: p);

  Map<String, Object?> toJson() => {
    'notes': notes,
    'at': at.millisecondsSinceEpoch,
    'status': status.name,
    if (total > 0) 'total': total,
    if (results.isNotEmpty) 'results': [for (final r in results) r.toJson()],
    'problem': ?problem?.name,
  };

  static NotesTryRun? fromJson(String s) {
    try {
      final j = jsonDecode(s);
      if (j case {'notes': final List notes, 'at': final int at, 'status': final String status}) {
        final st = NotesTryStatus.values.asNameMap()[status];
        if (st == null) return null;
        final problem = j['problem'];
        return NotesTryRun(
          notes: List.unmodifiable(notes.whereType<String>()),
          at: DateTime.fromMillisecondsSinceEpoch(at),
          status: st,
          total: switch (j['total']) {
            final int n when n >= 0 => n,
            _ => 0,
          },
          results: List.unmodifiable([
            if (j['results'] case final List rs)
              for (final r in rs) ?NotesTryChange.fromJson(r),
          ]),
          problem: problem is String ? NotesTryProblem.values.asNameMap()[problem] : null,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is NotesTryRun &&
      listEquals(other.notes, notes) &&
      other.at == at &&
      other.status == status &&
      other.total == total &&
      listEquals(other.results, results) &&
      other.problem == problem;
  @override
  int get hashCode => Object.hash(Object.hashAll(notes), at, status, total, Object.hashAll(results), problem);
  @override
  String toString() => 'NotesTryRun(${status.name}, ${results.length}/$total)';
}

/// The last try in the shared store (`modelNotes:try`, device-only: it
/// names payees and amounts, and describes one phone's use). Changed by
/// compare-and-set, so the job never overwrites a newer try or a stop.
class NotesTryLog {
  NotesTryLog(this.store);
  final KeyValueStore store;

  static const key = 'modelNotes:try';

  Future<String?> _raw() async => (await store.read(key))[key];

  Future<NotesTryRun?> current() async {
    final s = await _raw();
    return s == null ? null : NotesTryRun.fromJson(s);
  }

  Future<void> save(NotesTryRun r) => store.write(key, jsonEncode(r.toJson()));

  /// Writes [next] only if [expected] is still the saved try.
  Future<bool> replace(NotesTryRun expected, NotesTryRun next) async {
    final s = await _raw();
    if (s == null || NotesTryRun.fromJson(s) != expected) return false;
    return store.update(key, s, jsonEncode(next.toJson()));
  }
}

/// The model jobs notes use: the `notesTry` job (model lane) and the SMS
/// read job.
abstract interface class NotesJobs {
  /// Starts the try job; false when the model lane is busy.
  Future<bool> startTry();
  Future<bool> tryRunning();

  /// Stops the try job, and only it (never an SMS read holding the lane).
  Future<void> cancelTry();

  /// Starts the SMS read job now; false when the model lane is busy (the
  /// request stays saved: the next read honours it).
  Future<bool> startReread();
}

/// How asking the model for something went.
enum NotesStart {
  /// The job reads it now.
  started,

  /// The model is busy (reading messages): it waits, and starts when the
  /// model is free while the app is open.
  busy,

  /// No model jobs here (no capture).
  unavailable,
}

/// Notes for the model, for the screens: the saved notes (through
/// [Prefs]), the last try (saved state only), asking for a try, stopping
/// it, and asking for recent payments to be read again. Notifies when the
/// notes or the try may have changed.
class ModelNotes extends ChangeNotifier {
  ModelNotes({required this.prefs, required KeyValueStore store, this.jobs, DateTime Function()? clock})
    : tries = NotesTryLog(store),
      rereads = NotesRereadLog(store),
      _store = store,
      clock = clock ?? DateTime.now;

  final Prefs prefs;
  final NotesTryLog tries;
  final NotesRereadLog rereads;
  final NotesJobs? jobs;
  final DateTime Function() clock;

  /// Whether trying and re-reading are offered (a phone with capture).
  bool get canRun => jobs != null;

  Future<List<String>> saved() => prefs.read(Prefs.modelNotes);

  /// Set once notes were first saved on this phone (device-only): only
  /// then can readings carry their effect, so only then is a re-read
  /// without notes offered.
  static const hadKey = 'modelNotes:had';
  final KeyValueStore _store;

  /// Whether notes were ever saved on this phone.
  Future<bool> hadNotes() async => (await _store.read(hadKey)).containsKey(hadKey);

  /// Saves [notes] (cleaned) for new readings; returns what was saved.
  Future<List<String>> save(List<String> notes) async {
    final kept = await prefs.setModelNotes(notes);
    if (kept.isNotEmpty) await _store.write(hadKey, '{"v":true}');
    notifyListeners();
    return kept;
  }

  /// The last try. One left waiting or reading while no try job runs (the
  /// app was closed, the job was cut) is started again, or saved as
  /// stopped once reading had begun.
  Future<NotesTryRun?> lastTry() async {
    final run = await tries.current();
    final j = jobs;
    if (run == null || j == null) return run;
    if (run.status != NotesTryStatus.waiting && run.status != NotesTryStatus.running) return run;
    try {
      if (await j.tryRunning()) return run;
    } on Object catch (e) {
      debugPrint('Notes try: job state not read: ${e.runtimeType}');
      return run;
    }
    if (run.status == NotesTryStatus.running) {
      final stopped = run.stopped();
      return await tries.replace(run, stopped) ? stopped : await tries.current();
    }
    await _start(j);
    return tries.current();
  }

  /// Asks for [draft] to be tried on recent payments: saved as waiting,
  /// then the job.
  Future<NotesStart> tryNotes(List<String> draft) async {
    final j = jobs;
    if (j == null) return NotesStart.unavailable;
    await tries.save(NotesTryRun.waiting(draft, clock()));
    notifyListeners();
    return _start(j);
  }

  Future<NotesStart> _start(NotesJobs j) async {
    try {
      return await j.startTry() ? NotesStart.started : NotesStart.busy;
    } on Object catch (e) {
      debugPrint('Notes try: job not started: ${e.runtimeType}');
      return NotesStart.unavailable;
    }
  }

  /// The owner stopped the try: saved as stopped (what it read stays). The
  /// job is cancelled only when it is the try job that runs: never an SMS
  /// read that holds the model while the try waited.
  Future<void> stopTry() async {
    final run = await tries.current();
    if (run != null && (run.status == NotesTryStatus.waiting || run.status == NotesTryStatus.running)) {
      await tries.replace(run, run.stopped());
    }
    try {
      final j = jobs;
      if (j != null && await j.tryRunning()) await j.cancelTry();
    } on Object catch (e) {
      debugPrint('Notes try: job not stopped: ${e.runtimeType}');
    }
    notifyListeners();
  }

  /// Another model job ended: a try that waited for the model starts.
  Future<void> resume() async {
    final j = jobs;
    final run = await tries.current();
    if (j == null || run == null || run.status != NotesTryStatus.waiting) return;
    try {
      if (await j.tryRunning()) return;
    } on Object catch (e) {
      debugPrint('Notes try: job state not read: ${e.runtimeType}');
      return;
    }
    await _start(j);
    notifyListeners();
  }

  /// The try job ended (finished, stopped from its notification, or its
  /// engine failed): a try it was reading is stopped (what it read stays);
  /// one still waiting (asked for during the run) starts once.
  Future<void> jobEnded() async {
    try {
      final j = jobs;
      final run = await tries.current();
      if (j != null && run != null && !await j.tryRunning()) {
        if (run.status == NotesTryStatus.running) {
          await tries.replace(run, run.stopped());
        } else if (run.status == NotesTryStatus.waiting && _restarted.add(run.at)) {
          await _start(j);
        } else if (run.status == NotesTryStatus.waiting) {
          await tries.replace(run, run.stopped());
        }
      }
    } on Object catch (e) {
      debugPrint('Notes try: job end not saved: ${e.runtimeType}');
    }
    notifyListeners();
  }

  /// Tries started again after a run ended (once each).
  final _restarted = <DateTime>{};

  /// Asks for the payments of the last [notesRereadDays] days to be read
  /// again with the saved notes (the read job; the owner's choices still
  /// win). With no notes saved, without them: what earlier notes changed
  /// goes back, with no model call. With [about] (a note written on one
  /// payment: its payee's names), only the messages that mention one of
  /// them; a request still waiting is widened to cover both.
  Future<NotesStart> rereadRecent({Iterable<String?> about = const []}) async {
    final j = jobs;
    if (j == null) return NotesStart.unavailable;
    // With no notes saved this undoes what earlier notes did, with no
    // model call (the stored first readings stand again).
    final sig = ownerNotesSignature(await saved());
    final now = clock();
    var terms = NotesReread.termsOf(about);
    final waiting = await rereads.pending();
    if (waiting != null && terms.isNotEmpty) {
      // A waiting request for every message stays so; else both payees'.
      terms = waiting.terms.isEmpty ? const [] : {...waiting.terms, ...terms}.toList();
    }
    await rereads.save(
      NotesReread(since: DateTime(now.year, now.month, now.day - notesRereadDays), notes: sig, terms: terms),
    );
    return _startReread(j);
  }

  Future<NotesStart> _startReread(NotesJobs j) async {
    try {
      final started = await j.startReread();
      _rereadWaiting = !started;
      return started ? NotesStart.started : NotesStart.busy;
    } on Object catch (e) {
      debugPrint('Notes re-read: job not started: ${e.runtimeType}');
      return NotesStart.unavailable;
    }
  }

  /// A re-read asked for while the model was busy: started when a model
  /// job ends (while the app is open; else the next read honours it).
  var _rereadWaiting = false;

  /// A model job ended: a re-read that found the model busy starts now.
  Future<void> resumeReread() async {
    final j = jobs;
    if (!_rereadWaiting || j == null) return;
    await _startReread(j);
  }

  /// Something changed outside (a job, the app came back).
  void changed() => notifyListeners();
}
