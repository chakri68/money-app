/// The prompt for Ask (T18): the local model turns a question about the
/// owner's payments into a query (insights' `QuerySpec` JSON) and nothing
/// else; the app checks it and insights computes every figure. A second,
/// narrow call, apart from the SMS prompt and far below its length cap
/// (decisions.md: longer prompts garble the on-device model's answers).
library;

/// The most characters the system prompt and the message may have together.
const askPromptMaxChars = 3500;

/// The most payee names a message lists, and their longest length.
const askPromptMaxPayees = 40;
const askPromptMaxPayeeLength = 28;

/// The most of the owner's payment notes a message lists, and their
/// longest length.
const askPromptMaxNotes = 6;
const askPromptMaxNoteLength = 24;

/// The longest question sent.
const askQuestionMaxChars = 200;

const askSystemPrompt = r'''You turn a question about the user's own payments into a query, as one JSON object. Never answer the question and never compute an amount: the app runs the query. Reply with the JSON only.

Fields (leave out what the question does not say):
- measure: "spent" (default), "received", "count" (how many), "average", "list" (show the payments).
- period: "today", "yesterday", "this_week", "last_week", "this_month", "last_month", "this_year", "last_year"; or {"month": 1-12, "year": 2026} (year only if said); or {"last_days": N}; or {"from": "YYYY-MM-DD", "to": "YYYY-MM-DD"}. Default "this_month".
- payees: names from the Payees line, written as listed; a name not listed as the user wrote it.
- categories: keys from the Categories line.
- direction: "out", "in" or "transfer" (card bill payments and the transfers category), only for count, average or list.
- person: who a payment was split with.
- account: a card's or account's last digits.
- min, max: rupee amounts the question gives ("over 500" is min 500).
- group: a group or trip name.
- note: words from the Notes line (the user's notes on payments) the question asks about ("goa trip").
- group_by: "payee", "category", "month" or "day" (for "top", "which", "by", "per").
- limit: how many ("top 3").

Examples:
Q: How much did I spend on Acme Foods last month?
{"measure":"spent","period":"last_month","payees":["Acme Foods"]}
Q: food in march
{"measure":"spent","period":{"month":3},"categories":["food"]}
Q: how many cab rides this week
{"measure":"count","period":"this_week","categories":["transport"]}
Q: top 3 shops this year
{"measure":"spent","period":"this_year","group_by":"payee","limit":3}
Q: what did Ravi send me in the last 30 days
{"measure":"received","period":{"last_days":30},"payees":["Ravi"]}''';

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// The message for [question] asked on [today]: the date, the category
/// keys, up to [askPromptMaxPayees] payee names (most frequent first; long
/// ones cut), up to [askPromptMaxNotes] of the owner's payment [notes]
/// (newest first; long ones cut; none: no Notes line) and the question
/// (cut to [askQuestionMaxChars]).
String askMessage(
  String question, {
  required DateTime today,
  required List<String> categories,
  required List<String> payees,
  List<String> notes = const [],
}) {
  String two(int n) => n.toString().padLeft(2, '0');
  String clean(String s, int max) {
    final t = s.replaceAll(RegExp(r'[\r\n,]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= max ? t : t.substring(0, max).trimRight();
  }

  final names = <String>[];
  for (final p in payees) {
    final n = clean(p, askPromptMaxPayeeLength);
    if (n.isNotEmpty && !names.contains(n)) names.add(n);
    if (names.length == askPromptMaxPayees) break;
  }
  final noted = <String>[];
  for (final x in notes) {
    final n = clean(x.replaceAll(';', ' '), askPromptMaxNoteLength);
    if (n.isNotEmpty && !noted.contains(n)) noted.add(n);
    if (noted.length == askPromptMaxNotes) break;
  }
  return 'Today: ${today.year}-${two(today.month)}-${two(today.day)} (${_weekdays[today.weekday - 1]})\n'
      'Categories: ${categories.join(', ')}\n'
      'Payees: ${names.join(', ')}\n'
      '${noted.isEmpty ? '' : 'Notes: ${noted.join('; ')}\n'}'
      'Q: ${clean(question, askQuestionMaxChars)}';
}
