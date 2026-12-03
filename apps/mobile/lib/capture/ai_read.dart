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

/// Background job: the model reads every money message from the track-from
/// date on not yet read with the active model and prompt (in [toRead] order), saving each reading and the
/// resulting observation as it goes, then recording it in the ledger
/// ([ledger] if given, else one opened for this run). Picks up messages that
/// arrive meanwhile.
Future<void> runReadJob(CaptureApi api, {LedgerStore? ledger}) async {
  final model = await activeModelName(api);
  if (model == null) return;
  await withLedger(api, ledger, (ledger) => _read(api, model, ledger));
}

Future<void> _read(CaptureApi api, String model, LedgerStore? ledger) async {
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
    for (final e in todo) {
      if (await api.jobCancelled()) return;
      await api.jobProgress(done, total);
      final r = await api.llmPropose(smsExtractSystemPrompt, modelInput(e.message));
      final read = AiRead(raw: r.raw, model: model, prompt: promptVersion, ms: r.ms);
      await api.aiPut(readKey(e.id), jsonEncode(read.toJson()));
      final o = readingFor(e.body, book, read).withMessage(e.message);
      await api.complete(e.id, status: 'processed', resultJson: observationJson(o, e.body));
      await recordInLedger(ledger, e.message, o);
      done++;
    }
  }
  final events = await api.events();
  final s = readStats(events, await loadReads(api), await loadRuleBook(api), model, from: await loadTrackFrom(api));
  await api.jobProgress(s.total, s.total);
}
