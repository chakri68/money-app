import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import '../app/model_notes.dart';
import '../app/prefs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'formats.dart';
import 'ledger.dart';
import 'ledger_snapshot.dart' show notePostedPayees;
import 'statement_names_job.dart' show nameStatementRows;
import 'track_from.dart';

/// ADR-003: the local model reads every money message. Each reading is saved
/// under `read:<eventId>` as soon as it is made, and the message's stored
/// observation is updated from it (see [resolveReading]).

String readKey(int eventId) => 'read:$eventId';

/// Changes whenever the prompt does, so improved prompts re-read messages.
final String promptVersion = formatId(smsExtractSystemPrompt);

class AiRead {
  const AiRead({
    required this.raw,
    required this.model,
    required this.prompt,
    required this.ms,
    this.notes = '',
    this.notesRaw,
    this.notesPending = false,
  });
  final String raw;
  final String model;
  final String prompt;
  final int ms;

  /// The owner's notes it was read with (F3, `ownerNotesSignature`): empty
  /// for none (or a notes pass that failed). Not part of [isCurrent]: new
  /// notes apply to new readings, and to older ones only when the owner
  /// asks ([NotesReread]).
  final String notes;

  /// The notes pass's answer (F3): only its name and category are used
  /// (`withOwnerNotes`); null when there was none.
  final String? notesRaw;

  /// The read was stopped between its first call and its notes pass: the
  /// next read with notes saved makes the pass (the first call is kept).
  final bool notesPending;

  /// The model's fields: [raw]'s, with the notes pass's name and category
  /// when they pass `withOwnerNotes`'s checks. Validated like any reading.
  FieldProposal get proposal => FieldProposal.fromJson(parseModelJson(withOwnerNotes(raw, notesRaw)) ?? const {});
  bool isCurrent(String activeModel) => model == activeModel && prompt == promptVersion;

  /// This reading with the notes pass [answer] made with the notes [notes] names.
  AiRead withNotes(String? answer, String notes) =>
      AiRead(raw: raw, model: model, prompt: prompt, ms: ms, notes: notes, notesRaw: answer);

  /// Without notes, exactly the keys readings always had.
  Map<String, Object?> toJson() => {
    'raw': raw,
    'model': model,
    'prompt': prompt,
    'ms': ms,
    if (notes.isNotEmpty) 'notes': notes,
    'notesRaw': ?notesRaw,
    if (notesPending) 'notesPending': true,
  };
  static AiRead? fromJson(String s) {
    try {
      final j = jsonDecode(s) as Map<String, Object?>;
      return AiRead(
        raw: j['raw'] as String,
        model: j['model'] as String,
        prompt: j['prompt'] as String? ?? '',
        ms: (j['ms'] as num?)?.toInt() ?? 0,
        notes: j['notes'] as String? ?? '',
        notesRaw: j['notesRaw'] as String?,
        notesPending: j['notesPending'] == true,
      );
    } on Object {
      return null;
    }
  }
}

Future<Map<int, AiRead>> loadReads(CaptureApi api) async {
  final out = <int, AiRead>{};
  for (final e in (await api.aiGet('read:')).entries) {
    final id = int.tryParse(e.key.substring(5));
    final r = AiRead.fromJson(e.value);
    if (id != null && r != null) out[id] = r;
  }
  return out;
}

/// The reading to store for [body]: the model's, cross-checked by rules.
/// With the message's [sentAt], a card bill the model agrees with is read
/// too (`cardBillReading`, T11). A model reading the code cannot handle (it
/// throws) counts as no model reading, so one bad stored answer never
/// stalls the read or apply job.
Observation readingFor(String body, RuleBook book, AiRead? read, {DateTime? sentAt}) {
  if (read == null) return resolveReading(body, book, sentAt: sentAt);
  try {
    return resolveReading(body, book, ai: read.proposal, model: read.model, sentAt: sentAt);
  } on Object catch (err) {
    // Never the message: only the kind of error.
    debugPrint('MoneyLlm reading failed: ${err.runtimeType}');
    return resolveReading(body, book);
  }
}

/// Whether [r], a current reading of [e], still needs its notes pass: a
/// re-read request covers it, or its read was stopped before the pass
/// while notes ([notes], their signature) are saved.
bool notesStale(StoredEvent e, AiRead r, {NotesReread? reread, String notes = ''}) =>
    (reread != null && reread.covers(e.receivedAt, r.notes, body: e.body)) || (r.notesPending && notes.isNotEmpty);

/// Messages the model should (re-)read with [model]: those from a known
/// institution first, then unlabelled senders, each newest first. Formats the
/// user marked "not a payment" are skipped, and so are messages from before
/// the track-from date [from] (kept, never read). With [reread] (F3: the
/// owner asked for recent payments to be read with their notes), a message
/// it covers that was read with other notes is read again too.
List<StoredEvent> toRead(
  List<StoredEvent> events,
  Map<int, AiRead> reads,
  RuleBook book,
  String model, {
  required DateTime from,
  NotesReread? reread,
  String notes = '',
}) {
  final known = <int, bool>{for (final e in events) e.id: e.message.institutionId != null};
  bool stale(StoredEvent e) {
    final r = reads[e.id];
    if (r == null || !r.isCurrent(model)) return true;
    return notesStale(e, r, reread: reread, notes: notes);
  }

  return [
    for (final e in events)
      if (isTracked(e.message, from) &&
          needsAiReading(e.body) &&
          stale(e) &&
          book.match(e.body)?.$1.kind != RuleKind.ignore)
        e,
  ]..sort((a, b) {
    final k = (known[a.id]! ? 0 : 1).compareTo(known[b.id]! ? 0 : 1);
    return k != 0 ? k : b.receivedAt.compareTo(a.receivedAt);
  });
}

class ReadStats {
  const ReadStats(this.read, this.total, {this.unusable = 0});
  final int read;
  final int total;

  /// Read with the current model and prompt, but the answer gave nothing
  /// usable (see [unusableReading]): a rising count means the prompt or
  /// model regressed, even while totals stay right.
  final int unusable;
  int get left => total - read;
}

/// The model's answer for [body] gave nothing usable: it does not parse, or
/// it has no amount in the message, or no direction (the basic reading or a
/// confirmed format stands instead, see `resolveReading`).
bool unusableReading(String body, AiRead read) {
  try {
    final j = parseModelJson(read.raw);
    if (j == null) return true;
    final v = validateProposal(body, FieldProposal.fromJson(j), parserId: 'ai:${read.model}');
    return v.amountRejected || v.directionMissing;
  } on Object {
    return true;
  }
}

/// Read and to-read counts over the money messages from [from] on; with
/// [countUnusable], also the readings that gave nothing usable (validates
/// each, so only where it is shown).
ReadStats readStats(
  List<StoredEvent> events,
  Map<int, AiRead> reads,
  RuleBook book,
  String? model, {
  required DateTime from,
  bool countUnusable = false,
  NotesReread? reread,
  String notes = '',
}) {
  final money = events.where(
    (e) => isTracked(e.message, from) && needsAiReading(e.body) && book.match(e.body)?.$1.kind != RuleKind.ignore,
  );
  if (model == null) return ReadStats(0, money.length);
  // A reading waiting for a re-read with the owner's notes is still to read.
  final current = [
    for (final e in money)
      if ((reads[e.id]?.isCurrent(model) ?? false) && !notesStale(e, reads[e.id]!, reread: reread, notes: notes))
        (e, reads[e.id]!),
  ];
  return ReadStats(
    current.length,
    money.length,
    unusable: countUnusable ? current.where((c) => unusableReading(c.$1.body, c.$2)).length : 0,
  );
}

/// The owner's saved notes (F3) as a read sees them, and the re-read
/// request for them, if any.
typedef ReadNotes = ({List<String> notes, String signature, NotesReread? reread});

/// The owner's notes for [api]'s readings; none when they cannot be read
/// (a reading is never held up by them).
Future<ReadNotes> loadNotes(CaptureApi api) async {
  try {
    final store = CaptureKeyValueStore(api);
    final notes = await Prefs(store).read(Prefs.modelNotes);
    final sig = ownerNotesSignature(notes);
    return (notes: notes, signature: sig, reread: await NotesRereadLog(store).current(sig));
  } on Object catch (e) {
    debugPrint('MoneyLlm notes unreadable: ${e.runtimeType}');
    return (notes: const <String>[], signature: '', reread: null);
  }
}

/// [first] (a reading of [m]) with the notes pass for [notes] (F3): a
/// second, narrow call, only with notes and only for a money reading, whose
/// answer can change the name and category alone. Without notes, [first]
/// as it is (nothing changes for owners without notes). A notes pass that
/// fails leaves the reading without notes (a later re-read tries again).
Future<AiRead> withNotesPass(CaptureApi api, AiRead first, SourceMessage m, List<String> notes) async {
  if (notes.isEmpty) return first.notes.isEmpty && first.notesRaw == null ? first : first.withNotes(null, '');
  final sig = ownerNotesSignature(notes);
  if (!wantsOwnerNotes(first.raw)) return first.withNotes(null, sig);
  try {
    final r = await api.llmPropose(ownerNotesSystemPrompt, ownerNotesInput(notes, m, first.raw));
    return first.withNotes(r.raw, sig);
  } on Object catch (err) {
    // Never the notes or the message: only the kind of error.
    debugPrint('MoneyLlm notes pass failed: ${err.runtimeType}');
    return first.withNotes(null, '');
  }
}

/// More messages to read than this is a *backlog*: it reads only while the
/// phone is charging with the screen off. Up to this many (a few new
/// messages) is a *live* read, which runs at once.
const backlogThreshold = 5;

/// Rest between messages in a backlog, so the phone does not heat up and
/// throttle.
const backlogPause = Duration(milliseconds: 1500);

/// A backlog re-plans after this many messages, so messages that arrive
/// meanwhile (newest first) get to the front within about a minute and a half.
const backlogRound = 10;

/// A message captured live this recently is read at once even while a
/// backlog waits (at most [backlogThreshold] of them per run).
const liveWindow = Duration(hours: 1);

enum ReadPace { live, backlog }

/// How to read [toRead] messages; [now] is "Read now", which is never a
/// backlog.
ReadPace readPace(int toRead, {bool now = false}) =>
    !now && toRead > backlogThreshold ? ReadPace.backlog : ReadPace.live;

Future<void> _sleep(Duration d) => Future<void>.delayed(d);

/// Background job: the model reads every money message from the track-from
/// date on not yet read with the active model and prompt (in [toRead] order), saving each reading and the
/// resulting observation as it goes, then recording it in the ledger
/// ([ledger] if given, else one opened for this run). Picks up messages that
/// arrive meanwhile.
///
/// A backlog ([readPace]) reads only while [DeviceState.allowsBacklog],
/// checked before every message, with [backlogPause] after each. When the
/// phone is in use or off the charger it reads only fresh live captures
/// ([liveWindow]), then asks to be queued again ([CaptureApi.jobDefer]) and
/// ends; saved readings make the next run resume. [now] ("Read now") skips
/// these rules.
///
/// Before it re-reads a message read before (a new prompt or model), the
/// payee memory upkeep runs (`notePostedPayees`), so a re-read that renames
/// a payee keeps the user's choice even if the app was not opened since an
/// upgrade. Returns whether it recorded any reading (the ledger may have
/// changed: the caller chains the insights job).
Future<bool> runReadJob(
  CaptureApi api, {
  LedgerStore? ledger,
  bool now = false,
  Future<void> Function(Duration) pause = _sleep,
  DateTime Function() clock = DateTime.now,
}) async {
  final model = await activeModelName(api);
  if (model == null) return false;
  return withLedger(api, ledger, (ledger) => _read(api, model, ledger, now: now, pause: pause, clock: clock));
}

/// A read run ends after this many messages in a row fail (an exception from
/// the model or the store): the model is probably not loading.
const maxReadFailures = 3;

/// Reads the live captures from the last [liveWindow] still to read, planning
/// again after each read (more may arrive meanwhile: the busy lane refuses
/// their own trigger), at most [backlogThreshold] in total. [readOne] returns
/// false when the run must end.
Future<void> _readFresh(
  CaptureApi api,
  String model,
  DateTime Function() clock,
  Set<int> skipped,
  Future<bool> Function(StoredEvent) readOne,
) async {
  for (var n = 0; n < backlogThreshold; n++) {
    if (await api.jobCancelled()) return;
    final since = clock().subtract(liveWindow);
    final todo = toRead(
      await api.events(),
      await loadReads(api),
      await loadRuleBook(api),
      model,
      from: await loadTrackFrom(api),
      reread: (await loadNotes(api)).reread,
      notes: (await loadNotes(api)).signature,
    );
    final next = todo
        .where((e) => !skipped.contains(e.id) && e.source == 'sms-live' && e.receivedAt.isAfter(since))
        .firstOrNull;
    if (next == null || !await readOne(next)) return;
  }
}

Future<bool> _read(
  CaptureApi api,
  String model,
  LedgerStore? ledger, {
  required bool now,
  required Future<void> Function(Duration) pause,
  required DateTime Function() clock,
}) async {
  // Messages that failed in this run: skipped until the next run.
  final skipped = <int>{};
  var failures = 0;
  var readAny = false;
  var payeesNoted = false;
  // The re-read request this run honoured (F3): done once the run is,
  // unless one of its messages failed for another reason than its notes
  // pass (it is tried again on the next run).
  NotesReread? reread;
  final errored = <int>{};
  final covered = <int>{};
  // Statement rows the names pass failed on in this run (F4g).
  final namesFailed = <String>{};
  while (true) {
    final events = await api.events();
    final reads = await loadReads(api);
    final book = await loadRuleBook(api);
    // Re-read each round: the user may move the date while the job runs.
    final from = await loadTrackFrom(api);
    // And the owner's notes (F3), which may change too.
    final notes = await loadNotes(api);
    reread = notes.reread;
    final todo = toRead(
      events,
      reads,
      book,
      model,
      from: from,
      reread: notes.reread,
      notes: notes.signature,
    ).where((e) => !skipped.contains(e.id)).toList();
    if (todo.isEmpty) {
      // Every money message is read: statement rows no message names get
      // the names pass (F4g), one batch at a time, then the loop plans
      // again, so an SMS that arrived meanwhile is read first (F4g review
      // I1). Polite whatever "Read now" says (I2).
      if (ledger == null || await api.jobCancelled()) break;
      final step = await nameStatementRows(api, ledger, model: model, pause: pause, failed: namesFailed);
      if (step.changed) readAny = true;
      if (step.more) continue;
      break;
    }
    // A re-read may rename payees: note their raw keys first (once a run).
    if (ledger != null && !payeesNoted && todo.any((e) => reads.containsKey(e.id))) {
      payeesNoted = true;
      await notePostedPayees(ledger, trackFrom: from);
    }
    final total = readStats(events, reads, book, model, from: from).total;
    var done = total - todo.length;
    // Messages read already that need only their notes pass (a re-read the
    // owner asked for, or a pass a stop cut). A few are read at once; more
    // than [backlogThreshold] keep the backlog's pace like everything else
    // (owner, 2026-12-22: a month of re-reads made the phone lag): only
    // while charging with the screen off, unless "Read now".
    bool notesOnly(StoredEvent e) {
      final r = reads[e.id];
      return r != null && r.isCurrent(model) && notesStale(e, r, reread: notes.reread, notes: notes.signature);
    }

    final again = todo.where(notesOnly).toList();
    covered.addAll(again.map((e) => e.id));
    final rest = todo.where((e) => !notesOnly(e)).toList();
    final backlog = readPace(rest.length, now: now) == ReadPace.backlog;

    /// Reads [e]; false when [maxReadFailures] in a row failed.
    Future<bool> readOne(StoredEvent e) async {
      try {
        await api.jobProgress(done, total);
        // Read with this model and prompt already: only the notes pass is
        // new (the owner asked for recent payments with their notes).
        final had = reads[e.id];
        final first = had != null && had.isCurrent(model)
            ? had
            : await () async {
                final r = await api.llmPropose(smsExtractSystemPrompt, modelInput(e.message));
                return AiRead(raw: r.raw, model: model, prompt: promptVersion, ms: r.ms);
              }();
        // Stopped after the first call: the notes pass waits for the next
        // run (no second call now).
        final stop = notes.notes.isNotEmpty && wantsOwnerNotes(first.raw) && await api.jobCancelled();
        final read = stop
            ? AiRead(raw: first.raw, model: first.model, prompt: first.prompt, ms: first.ms, notesPending: true)
            : await withNotesPass(api, first, e.message, notes.notes);
        await api.aiPut(readKey(e.id), jsonEncode(read.toJson()));
        final o = readingFor(e.body, book, read, sentAt: e.message.sentAt).withMessage(e.message);
        await api.complete(e.id, status: 'processed', resultJson: observationJson(o, e.body));
        await recordInLedger(ledger, e.message, o);
        // A notes pass that failed is not tried again in this run (a
        // re-read request would otherwise pick it up each round).
        if (read.notes != notes.signature || read.notesPending) skipped.add(e.id);
        done++;
        failures = 0;
        readAny = true;
      } on Object catch (err) {
        // Never the message: only the kind of error.
        debugPrint('MoneyLlm read failed: ${err.runtimeType}');
        skipped.add(e.id);
        errored.add(e.id);
        failures++;
      }
      return failures < maxReadFailures;
    }

    final againBacklog = readPace(again.length, now: now) == ReadPace.backlog;
    for (final e in again) {
      if (await api.jobCancelled()) return readAny;
      if (againBacklog && !(await api.deviceState()).allowsBacklog) {
        await _readFresh(api, model, clock, skipped, readOne);
        await api.jobDefer();
        return readAny;
      }
      if (!await readOne(e)) {
        if (againBacklog && readAny) await api.jobDefer();
        return readAny;
      }
      if (againBacklog) await pause(backlogPause);
    }
    // A backlog reads [backlogRound] messages, then plans again.
    final round = backlog ? rest.take(backlogRound) : rest;
    for (final e in round) {
      if (await api.jobCancelled()) return readAny;
      // In use or off the charger (now, or since the last message): read only
      // fresh live captures, then wait again.
      if (backlog && !(await api.deviceState()).allowsBacklog) {
        await _readFresh(api, model, clock, skipped, readOne);
        await api.jobDefer();
        return readAny;
      }
      if (!await readOne(e)) {
        // Give up for now. A backlog that made progress waits again (at
        // least REQUEUE_MIN_DELAY_MINUTES); otherwise the next trigger retries.
        if (backlog && readAny) await api.jobDefer();
        return readAny;
      }
      if (backlog) await pause(backlogPause);
    }
  }
  // Every message the request covers was read (or failed this run): it is
  // done, so a pass that keeps failing is not made on every later run.
  if (reread != null && !errored.any(covered.contains)) await NotesRereadLog(CaptureKeyValueStore(api)).done(reread);
  final events = await api.events();
  final s = readStats(events, await loadReads(api), await loadRuleBook(api), model, from: await loadTrackFrom(api));
  await api.jobProgress(s.total, s.total);
  return readAny;
}
