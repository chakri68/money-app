/// Ask in the web preview (T18): a made-up model that "reads" three sample
/// questions (its job is faked: no model, no job system), and saved runs for
/// screenshots. Made-up questions only.
library;

import 'dart:convert';

import '../app/ask.dart';
import '../app/insights.dart' show AskVocabulary;
import '../app/kv.dart';

/// The sample questions and the query the fake model picks for each.
const sampleAskReadings = {
  'How much did I spend on food this month?': '{"measure":"spent","period":"this_month","categories":["food"]}',
  'Top payees this month': '{"measure":"spent","period":"this_month","group_by":"payee","limit":5}',
  'How much on Swigy last week?': '{"measure":"spent","period":"last_week","payees":["Swigy"]}',
};

/// The preview's model: answers the saved question at once with
/// [sampleAskReadings] (anything else is "unusable", so the rules answer).
class SampleAskModel implements AskModel {
  SampleAskModel(this.store, {required this.now, required this.vocab, required this.done});
  final KeyValueStore store;
  final DateTime now;
  final Future<AskVocabulary> Function() vocab;

  /// Called once the faked job saved its answer.
  final void Function() done;

  @override
  Future<bool> available() async => true;

  @override
  Future<bool> running() async => false;

  @override
  Future<void> cancel() async {}

  @override
  Future<bool> start() async {
    final log = AskLog(store);
    final run = await log.current();
    if (run == null) return true;
    final next = await answerQuestion(
      run,
      await vocab(),
      now: now,
      propose: (_, _) async => sampleAskReadings[run.question] ?? 'Sorry, I cannot help with that.',
    );
    await log.replace(run, next);
    done();
    return true;
  }
}

/// Saved runs for `?open=ask` (an answer with its chips), `askunknown` (a
/// payee the ledger does not know, asked back) and `askfresh` (no answer
/// yet: the suggestions and recent questions).
Map<String, String> sampleAskRuns(String? open, DateTime now) {
  final question = switch (open) {
    'ask' => sampleAskReadings.keys.first,
    'askunknown' => sampleAskReadings.keys.last,
    _ => null,
  };
  return {
    AskLog.recentKey: jsonEncode([...sampleAskReadings.keys, 'Uber last month']),
    if (question != null)
      AskLog.runKey: jsonEncode(
        AskRun(
          id: now.microsecondsSinceEpoch,
          question: question,
          askedAt: now,
          status: AskStatus.answered,
          spec: readModelSpec(sampleAskReadings[question]!),
          reader: AskReader.model,
        ).toJson(),
      ),
  };
}
