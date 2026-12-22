import 'package:material_ui/material_ui.dart';

import 'model_notes.dart';
import 'payee_memory.dart' show Undo;
import 'review_actions.dart';
import 'snapshot.dart';
import 'txn_detail.dart';

/// Fixing how a message was read (tester feedback, wave 1): "Something
/// wrong?" on a payment's sheet and on Review. Shared code knows only this
/// interface: on the phone it opens the format fixer over the stored
/// message (`DeviceMessageFixes`, which reaches capture), in the web
/// preview a sample (`SampleMessageFixes`), so the preview never imports
/// capture. Saving a format only writes the rule and asks for the apply
/// job (ADR-002): the screens never re-read messages themselves.
abstract interface class MessageFixes {
  /// Whether [messageId]'s format can be fixed here (a stored SMS).
  bool canFix(String messageId);

  /// Opens "Show it the right words" for the stored message [messageId]
  /// (`sms:<id>`): the owner marks its amount, payee and account, and the
  /// rule is saved for every message like it. Null when nothing was saved
  /// (or the message is no longer stored).
  Future<FormatFixed?> fixFormat(BuildContext context, String messageId);

  /// Notes for the model (F3): "Tell the AI" adds one; null: not offered.
  ModelNotes? get notes;
}

/// A format saved from one message: [messages] stored messages share it
/// (the rule applies to all of them; the apply job re-reads them in the
/// background). [ignored]: saved as "not a payment".
class FormatFixed {
  const FormatFixed({required this.messages, this.ignored = false});
  final int messages;
  final bool ignored;

  /// What the owner is told: only what is known (the apply job does not
  /// count what changed).
  String get said {
    if (ignored) return messages == 1 ? 'Done. Messages like this are skipped from now on.' : 'Done. $messages messages like this are skipped from now on.';
    if (messages <= 1) return 'Saved. Messages like this are read this way from now on.';
    return 'Saved. $messages similar messages are being read again this way.';
  }
}

/// The app's message fixes while it runs, for the payment sheet and Review
/// (opened from many places): set by the device shell and the preview,
/// null in tests that do not set it (then "Show it the right words" and
/// "Tell the AI" are not offered).
MessageFixes? activeFixes;

/// What "What's off?" offers. One vocabulary on the payment sheet, its
/// Delete and Review.
enum OffChoice {
  wrongName('Wrong name', 'Change the name it shows', Icons.edit_outlined),
  wrongCategory('Wrong category', 'Choose a different category', Icons.category_outlined),
  wrongDetails('Wrong amount or details', 'Point out the amount, name and account in the message', Icons.text_fields),
  notPayment('Not a payment', 'Hide this payment. It stays hidden', Icons.block),
  duplicate('Duplicate', 'Already counted in another payment', Icons.copy_all_outlined),
  tellAi('Something else', 'Leave a note for the AI model', Icons.auto_awesome_outlined);

  const OffChoice(this.label, this.detail, this.icon);
  final String label;
  final String detail;
  final IconData icon;
}

/// The message a payment's sheet shows as where it came from: the first
/// linked message that has text and is not the owner's own entry; null
/// when there is none.
LinkedMessage? sourceMessage(List<LinkedMessage> messages) =>
    messages.where((m) => m.kind != MessageKind.manual && m.body != null).firstOrNull;

/// The card's title for [m]: where the payment came from.
String sourceTitle(LinkedMessage m) => switch (m.kind) {
  MessageKind.sms => "From your bank's message",
  MessageKind.email => 'From the email',
  MessageKind.notification => 'From the notification',
  MessageKind.statement => 'From your statement',
  MessageKind.manual => 'Entered by you',
};

/// How a payment was read, in a line under its message.
String howRead(TxnSource source, {required bool verified}) => switch (source) {
  TxnSource.rule => 'Read using a format you set up.',
  TxnSource.ai => verified ? 'Read by the AI model, and checked against the message.' : 'Read by the AI model.',
  TxnSource.parser => verified ? 'Read by the app\'s built-in reader, and checked against the message.' : 'Read by the app\'s built-in reader.',
  TxnSource.statement => 'Read from your statement.',
  TxnSource.manual => 'Entered by you.',
};

/// A part of a message the app read.
enum ReadField { amount, payee, account }

/// Where [field] sits in a message's text: [start] to [end].
class ReadMark {
  const ReadMark(this.field, this.start, this.end);
  final ReadField field;
  final int start;
  final int end;

  @override
  bool operator ==(Object other) => other is ReadMark && other.field == field && other.start == start && other.end == end;
  @override
  int get hashCode => Object.hash(field, start, end);
  @override
  String toString() => 'ReadMark(${field.name}, $start, $end)';
}

final _number = RegExp(r'(?:(?:rs\.?|inr|₹)\s*)?(\d[\d,]*(?:\.\d+)?)', caseSensitive: false);
final _currency = RegExp(r'^(?:rs\.?|inr|₹)', caseSensitive: false);

/// The parts of [body] that hold what the app read of [txn]: its amount
/// (with its currency word), its payee as written (else its name) and its
/// account's last 4 digits. Display only (on screen, never logged); a
/// part not found in the text is left out. Sorted, never overlapping.
List<ReadMark> readMarks(String body, Txn txn) {
  final marks = <ReadMark>[];
  // The amount: the first number equal to it, one with a currency word
  // first.
  ReadMark? amount;
  for (final m in _number.allMatches(body)) {
    final digits = m.group(1)!.replaceAll(',', '');
    final value = double.tryParse(digits);
    if (value == null || (value * 100).round() != txn.amountMinor) continue;
    // Not inside a longer run of digits or letters ("A1234").
    if (m.start > 0 && RegExp(r'[\w.]').hasMatch(body[m.start - 1])) continue;
    final mark = ReadMark(ReadField.amount, m.start, m.end);
    if (_currency.hasMatch(m.group(0)!)) {
      amount = mark;
      break;
    }
    amount ??= mark;
  }
  if (amount != null) marks.add(amount);

  // The payee as the message wrote it, else the name shown.
  final lower = body.toLowerCase();
  for (final name in [txn.payee, txn.merchant, txn.title]) {
    final n = name?.trim().toLowerCase();
    if (n == null || n.length < 3) continue;
    final at = lower.indexOf(n);
    if (at < 0) continue;
    marks.add(ReadMark(ReadField.payee, at, at + n.length));
    break;
  }

  // The account's last 4 digits, with the mask before them ("x2391",
  // "**2391", "XX2391").
  final last4 = RegExp(r'(\d{4})\s*$').firstMatch(txn.account ?? '')?.group(1);
  if (last4 != null) {
    final m = RegExp('(?<![\\d])[xX*•]*$last4(?![\\d])').firstMatch(body);
    if (m != null) marks.add(ReadMark(ReadField.account, m.start, m.end));
  }

  marks.sort((a, b) => a.start.compareTo(b.start));
  final kept = <ReadMark>[];
  for (final m in marks) {
    if (kept.isNotEmpty && m.start < kept.last.end) continue;
    kept.add(m);
  }
  return kept;
}

/// Payments [txn] may be a duplicate of, closest in time first: the same
/// amount and direction, within [window], not itself.
List<Txn> duplicateCandidates(Txn txn, List<Txn> all, {Duration window = const Duration(days: 3)}) {
  final out = [
    for (final t in all)
      if (t.id != null &&
          t.id != txn.id &&
          t.amountMinor == txn.amountMinor &&
          t.credit == txn.credit &&
          t.at.difference(txn.at).abs() <= window)
        t,
  ];
  out.sort((a, b) {
    final d = a.at.difference(txn.at).abs().compareTo(b.at.difference(txn.at).abs());
    return d != 0 ? d : a.id!.compareTo(b.id!);
  });
  return out;
}

/// The ledger messages behind a payment that a decision can settle: every
/// linked message with an id but the owner's own entry (a hand entry has
/// its own Delete).
List<String> settleableMessages(TxnDetail detail) => [
  for (final m in detail.messages)
    if (m.messageId case final id? when !id.startsWith('manual:')) id,
];

/// Settles every message of payment [txnId] ([detail]) as [settlement]
/// ("Not a payment", or "Same as" the payment it duplicates): a decision
/// no later reading overrides, so it never comes back on a re-read.
/// Completes with the Undo, which puts back what the owner had decided
/// before (or nothing). A failure part way puts back what was done, then
/// throws.
Future<Undo> settleMessages(ReviewActions actions, String txnId, TxnDetail detail, Settlement settlement) async {
  final before = {
    for (final d in detail.decisions)
      d.messageId: switch (d.kind) {
        SettleKind.payment => const Settlement.payment(),
        SettleKind.sameAs => Settlement.sameAs(txnId),
        SettleKind.notPayment => const Settlement.notPayment(),
      },
  };
  final done = <String>[];
  Future<void> putBack() async {
    for (final id in done.reversed) {
      final was = before[id];
      if (was == null) {
        await actions.undo(id);
      } else {
        await actions.settle(id, was);
      }
    }
  }

  try {
    for (final id in settleableMessages(detail)) {
      await actions.settle(id, settlement);
      done.add(id);
    }
  } on Object {
    try {
      await putBack();
    } on Object catch (e) {
      debugPrint('Settle rollback failed: ${e.runtimeType}');
    }
    rethrow;
  }
  return putBack;
}

/// The note "Tell the AI" starts from: who the payment was to or from, for
/// the owner to finish ("Payments to Zepto are ").
String notePrefill({String? payee, bool credit = false, String? sender}) {
  final who = payee?.trim();
  if (who != null && who.isNotEmpty) return '${credit ? 'Payments from' : 'Payments to'} $who are ';
  final from = sender?.trim();
  if (from != null && from.isNotEmpty) return 'Messages from $from like this are ';
  return '';
}

/// What "Tell the AI" says once the note is saved and the re-read asked
/// for.
String noteSaidFor(NotesStart started, {String? about}) => switch (started) {
  NotesStart.started when about != null =>
    'Saved. Messages about $about from the last $notesRereadDays days are read again with your note.',
  NotesStart.busy when about != null =>
    'Saved. Recent messages about $about are read again with your note once the AI model is free.',
  NotesStart.started => 'Saved. Payments from the last $notesRereadDays days are read again with your note.',
  NotesStart.busy => 'Saved. Recent payments are read again with your note once the AI model is free.',
  NotesStart.unavailable => 'Saved. The AI model uses your note when it reads messages.',
};
