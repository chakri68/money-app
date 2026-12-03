import 'dart:convert';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'capture_api.dart';
import 'formats.dart';
import 'ledger.dart';
import 'track_from.dart';

/// ADR-003: the local model reads every money message. Each reading is saved
/// under `read:<eventId>` as soon as it is made, and the message's stored
/// observation is updated from it (see [resolveReading]).

String readKey(int eventId) => 'read:$eventId';

/// Changes whenever the prompt does, so improved prompts re-read messages.
final String promptVersion = formatId(smsExtractSystemPrompt);

class AiRead {
  const AiRead({required this.raw, required this.model, required this.prompt, required this.ms});
  final String raw;
  final String model;
  final String prompt;
  final int ms;

  FieldProposal get proposal => FieldProposal.fromJson(parseModelJson(raw) ?? const {});
  bool isCurrent(String activeModel) => model == activeModel && prompt == promptVersion;

  Map<String, Object?> toJson() => {'raw': raw, 'model': model, 'prompt': prompt, 'ms': ms};
  static AiRead? fromJson(String s) {
    try {
      final j = jsonDecode(s) as Map<String, Object?>;
      return AiRead(
        raw: j['raw'] as String,
        model: j['model'] as String,
        prompt: j['prompt'] as String? ?? '',
        ms: (j['ms'] as num?)?.toInt() ?? 0,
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
Observation readingFor(String body, RuleBook book, AiRead? read) =>
    resolveReading(body, book, ai: read?.proposal, model: read?.model ?? 'model');

/// Messages the model should (re-)read with [model]: those from a known
/// institution first, then unlabelled senders, each newest first. Formats the
/// user marked "not a payment" are skipped, and so are messages from before
/// the track-from date [from] (kept, never read).
List<StoredEvent> toRead(
  List<StoredEvent> events,
  Map<int, AiRead> reads,
  RuleBook book,
  String model, {
  required DateTime from,
}) {
  final known = <int, bool>{for (final e in events) e.id: e.message.institutionId != null};
  return [
    for (final e in events)
      if (isTracked(e.message, from) &&
          needsAiReading(e.body) &&
          !(reads[e.id]?.isCurrent(model) ?? false) &&
          book.match(e.body)?.$1.kind != RuleKind.ignore)
        e,
  ]..sort((a, b) {
      final k = (known[a.id]! ? 0 : 1).compareTo(known[b.id]! ? 0 : 1);
      return k != 0 ? k : b.receivedAt.compareTo(a.receivedAt);
    });
}

class ReadStats {
  const ReadStats(this.read, this.total);
  final int read;
  final int total;
  int get left => total - read;
}

/// Read and to-read counts over the money messages from [from] on.
ReadStats readStats(
  List<StoredEvent> events,
  Map<int, AiRead> reads,
  RuleBook book,
  String? model, {
  required DateTime from,
}) {
  final money = events.where((e) =>
      isTracked(e.message, from) && needsAiReading(e.body) && book.match(e.body)?.$1.kind != RuleKind.ignore);
  final read = model == null ? 0 : money.where((e) => reads[e.id]?.isCurrent(model) ?? false).length;
  return ReadStats(read, money.length);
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
Future<void> runReadJob(
  CaptureApi api, {
  LedgerStore? ledger,
  bool now = false,
  Future<void> Function(Duration) pause = _sleep,
  DateTime Function() clock = DateTime.now,
}) async {
  final model = await activeModelName(api);
  if (model == null) return;
  await withLedger(api, ledger, (ledger) => _read(api, model, ledger, now: now, pause: pause, clock: clock));
}

/// Reads the live captures from the last [liveWindow] still to read (at most
/// [backlogThreshold]), planned afresh: some may have arrived during the run.
Future<void> _readFresh(
  CaptureApi api,
  String model,
  DateTime Function() clock,
  Future<void> Function(StoredEvent) readOne,
) async {
  final since = clock().subtract(liveWindow);
  final todo = toRead(await api.events(), await loadReads(api), await loadRuleBook(api), model,
      from: await loadTrackFrom(api));
  final fresh = todo.where((e) => e.source == 'sms-live' && e.receivedAt.isAfter(since)).take(backlogThreshold);
  for (final e in fresh) {
    if (await api.jobCancelled()) return;
    await readOne(e);
  }
}

Future<void> _read(
  CaptureApi api,
  String model,
  LedgerStore? ledger, {
  required bool now,
  required Future<void> Function(Duration) pause,
  required DateTime Function() clock,
}) async {
  while (true) {
    final events = await api.events();
    final reads = await loadReads(api);
    final book = await loadRuleBook(api);
    // Re-read each round: the user may move the date while the job runs.
    final from = await loadTrackFrom(api);
    final todo = toRead(events, reads, book, model, from: from);
    if (todo.isEmpty) break;
    final total = readStats(events, reads, book, model, from: from).total;
    var done = total - todo.length;
    final backlog = readPace(todo.length, now: now) == ReadPace.backlog;

    Future<void> readOne(StoredEvent e) async {
      await api.jobProgress(done, total);
      final r = await api.llmPropose(smsExtractSystemPrompt, modelInput(e.message));
      final read = AiRead(raw: r.raw, model: model, prompt: promptVersion, ms: r.ms);
      await api.aiPut(readKey(e.id), jsonEncode(read.toJson()));
      final o = readingFor(e.body, book, read).withMessage(e.message);
      await api.complete(e.id, status: 'processed', resultJson: observationJson(o, e.body));
      await recordInLedger(ledger, e.message, o);
      done++;
    }

    // A backlog reads [backlogRound] messages, then plans again.
    final round = backlog ? todo.take(backlogRound) : todo;
    for (final e in round) {
      if (await api.jobCancelled()) return;
      // In use or off the charger (now, or since the last message): read only
      // fresh live captures, then wait again.
      if (backlog && !(await api.deviceState()).allowsBacklog) {
        await _readFresh(api, model, clock, readOne);
        await api.jobDefer();
        return;
      }
      await readOne(e);
      if (backlog) await pause(backlogPause);
    }
  }
  final events = await api.events();
  final s = readStats(events, await loadReads(api), await loadRuleBook(api), model, from: await loadTrackFrom(api));
  await api.jobProgress(s.total, s.total);
}
