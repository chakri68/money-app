import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';

import '../app/categories.dart';
import '../app/money_source.dart';
import '../app/snapshot.dart';
import '../app/txn_detail.dart';
import 'capture_api.dart';
import 'ledger.dart';
import 'track_from.dart';

/// How far back an upcoming item's message may be and still show under
/// Upcoming. The ledger knows when the reminder came, not when the charge is
/// due (dates in message text are not parsed), and an item stays after the
/// charge posts; a reminder usually comes a few days before.
const upcomingWindow = Duration(days: 7);

/// The screens' snapshot from saved ledger state (reads only, ADR-002).
/// Only what happened at or after [trackFrom] counts (the Track-from date);
/// months and days are local to [now]. Amounts are summed in paise from
/// posted transactions only, each once: debits are spend, credits income.
/// "Last month" is like for like: last month up to the same day and time
/// (all of it when this month's day is past its end), and null unless it was
/// tracked from its 1st.
Future<MoneySnapshot> snapshotFromLedger(
  LedgerStore ledger, {
  required DateTime trackFrom,
  required DateTime now,
}) async {
  final month = DateTime(now.year, now.month);
  final lastMonth = DateTime(now.year, now.month - 1);
  final lastEnd = sameTimeLastMonth(now);
  final today = DateTime(now.year, now.month, now.day);
  final posted = await ledger.postedBetween(since: trackFrom);

  var spent = 0;
  var income = 0;
  var spentLast = 0;
  final daily = List<int>.filled(now.day, 0);
  final txns = <Txn>[];
  for (final p in posted) {
    final t = p.txn;
    final at = t.occurredAt.toLocal();
    final credit = t.direction == Direction.credit;
    txns.add(
      Txn(
        id: t.id,
        at: at,
        title: t.counterparty ?? (credit ? 'Money received' : 'Payment'),
        amountMinor: t.amountMinor,
        credit: credit,
        category: categoryOf(t.counterparty, credit: credit),
        account: accountLabel(p.account),
        source: sourceOf(p.readers),
        verified: t.verified,
      ),
    );
    if (!at.isBefore(month)) {
      if (credit) {
        income += t.amountMinor;
      } else {
        spent += t.amountMinor;
        if (at.day <= now.day && at.month == now.month && at.year == now.year) daily[at.day - 1] += t.amountMinor;
      }
    } else if (!at.isBefore(lastMonth) && at.isBefore(lastEnd) && !credit) {
      spentLast += t.amountMinor;
    }
  }

  final upcomingFrom = _later(trackFrom, today.subtract(upcomingWindow));
  final upcoming = [
    for (final u in await ledger.upcoming(since: upcomingFrom))
      UpcomingCharge(
        title: u.counterparty ?? 'Upcoming charge',
        amountMinor: u.amountMinor,
        noticed: u.occurredAt?.toLocal() ?? now,
        via: institutionName(u.institutionId) ?? 'Reminder',
      ),
  ];

  final review = [for (final r in await ledger.inReview(since: trackFrom)) _reviewItem(r)];

  return MoneySnapshot(
    month: month,
    spentMinor: spent,
    // A partly tracked month would make the comparison look like a drop.
    spentLastMonthMinor: trackFrom.isAfter(lastMonth) ? null : spentLast,
    incomeMinor: income,
    dailySpendMinor: daily,
    upcoming: upcoming,
    coverage: null,
    people: const [],
    txns: txns,
    review: review,
    trackedFrom: trackFrom,
  );
}

/// The end (exclusive) of the like-for-like window in last month: the same
/// day of month and time as [now], clamped to last month's end.
DateTime sameTimeLastMonth(DateTime now) {
  final start = DateTime(now.year, now.month - 1);
  final days = DateTime(now.year, now.month, 0).day;
  if (now.day > days) return DateTime(now.year, now.month);
  return DateTime(start.year, start.month, now.day, now.hour, now.minute, now.second, now.millisecond, now.microsecond);
}

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

String? institutionName(String? id) =>
    id == null ? null : institutions.where((i) => i.id == id).firstOrNull?.name;

/// "HDFC Bank ••1234", "••1234", or null without an account.
String? accountLabel(Account? a) {
  final mask = a?.mask;
  if (a == null || mask == null) return null;
  final name = institutionName(a.institutionId);
  return name == null ? '••$mask' : '$name ••$mask';
}

/// The most trusted reader of a transaction: a confirmed format, else the
/// model, else only the basic parser.
TxnSource sourceOf(List<String> readers) {
  if (readers.any((r) => r.startsWith('rule:'))) return TxnSource.rule;
  if (readers.any((r) => r.startsWith('ai:'))) return TxnSource.ai;
  return TxnSource.parser;
}

ReviewItem _reviewItem(ObservationRecord r) {
  final o = r.observation;
  final n = r.candidateTxnIds.length;
  final (title, why) = switch (r.reason) {
    reviewSameReferenceConflict => (
      'Same reference, different amount',
      'It names the reference of a recorded payment, but the amount or direction differs.',
    ),
    reviewSeveralByReference => ('Several payments share a reference', 'Which one is this message about?'),
    reviewSeveralCandidates => ('Possible duplicate', 'It matches $n recorded payments: which one is it?'),
    _ => ('Needs a look', 'The app could not decide what this message is.'),
  };
  final at = o.occurredAt?.toLocal();
  final who = o.counterparty ?? o.merchantSuggestion ?? 'Unknown payee';
  return ReviewItem(
    id: r.messageId,
    kind: ReviewKind.check,
    title: title,
    detail: '$who${at == null ? '' : ' · ${dayLabel(at)}'}. $why',
    amountMinor: o.amountMinor,
  );
}

/// The ledger behind the screens (device only). Each [load] opens the ledger,
/// reads it and closes it, so the headless jobs' writes are always seen.
/// [changed] tells the screens to load again.
class LedgerMoneySource extends ChangeNotifier implements MoneySource, TxnDetailSource {
  LedgerMoneySource(this.api, {this.now = DateTime.now, this.ledger});
  final CaptureApi api;
  final DateTime Function() now;

  /// A ledger to use instead of opening one (tests); kept open.
  final LedgerStore? ledger;

  static const coreBuild = MoneyUnavailable(
    'No ledger in this build',
    'This build does not read SMS, so it has no payments to show.',
    canRetry: false,
  );
  static const cannotOpen = MoneyUnavailable(
    "Couldn't open your ledger",
    'Nothing is lost: messages stay saved and are recorded later.',
  );

  void changed() => notifyListeners();

  @override
  Future<MoneySnapshot> load() async {
    final CaptureStatus status;
    try {
      status = await api.capabilities();
    } on MissingPluginException {
      throw coreBuild;
    }
    if (!status.supported) throw coreBuild;
    final trackFrom = await loadTrackFrom(api, now: now);
    return _read((store) => snapshotFromLedger(store, trackFrom: trackFrom, now: now()));
  }

  /// The messages linked to transaction [txnId]: the ledger's live evidence,
  /// with each message's sender and text from the capture queue (saved state
  /// only). A message whose text cannot be read is still listed, without it.
  @override
  Future<TxnDetail> detail(String txnId) async {
    final evidence = await _read((store) => store.evidenceOf(txnId));
    return TxnDetail(messages: await linkedMessages(api, evidence));
  }

  /// Runs [body] on the given ledger, or on one opened for it and closed
  /// after.
  Future<T> _read<T>(Future<T> Function(LedgerStore) body) async {
    final given = ledger;
    if (given != null) return body(given);
    final LedgerStore store;
    try {
      store = await openLedger(api);
    } on PlatformException catch (e) {
      if (e.code == 'UNSUPPORTED') throw coreBuild;
      debugPrint('MoneyLedger open failed: ${e.code}');
      throw cannotOpen;
    } on Object catch (e) {
      debugPrint('MoneyLedger open failed: ${e.runtimeType}');
      throw cannotOpen;
    }
    try {
      return await body(store);
    } finally {
      try {
        await store.close();
      } on Object catch (e) {
        debugPrint('MoneyLedger close failed: ${e.runtimeType}');
      }
    }
  }
}

/// [evidence] (one transaction's) as the detail sheet lists it: the sender,
/// text and sent time of each SMS from the capture queue; without the stored
/// message (gone, or not an SMS), the reading's time and institution. Logs
/// no content.
Future<List<LinkedMessage>> linkedMessages(CaptureApi api, List<Evidence> evidence) async {
  int? smsId(String messageId) => messageId.startsWith('sms:') ? int.tryParse(messageId.substring(4)) : null;
  final ids = [for (final e in evidence) ?smsId(e.messageId)];
  var stored = <int, QueuedMessage>{};
  try {
    stored = {for (final m in await api.messages(ids.take(maxLinkedMessages).toList())) m.id: m};
  } on Object catch (e) {
    debugPrint('Linked messages read failed: ${e.runtimeType}');
  }
  return [for (final e in evidence) _linked(e, stored[smsId(e.messageId)])];
}

LinkedMessage _linked(Evidence e, QueuedMessage? q) => LinkedMessage(
  at: q?.sentAt ?? e.observation.occurredAt?.toLocal(),
  sender: q?.sender ?? institutionName(e.observation.institutionId) ?? 'Unknown sender',
  kind: switch (e.source) {
    MessageSource.sms => MessageKind.sms,
    MessageSource.email => MessageKind.email,
    MessageSource.statement => MessageKind.statement,
    MessageSource.notification => MessageKind.notification,
  },
  reader: sourceOf([e.reader]),
  body: q?.body,
);

/// The most messages whose text is fetched for one sheet (the queue's limit).
const maxLinkedMessages = 100;
