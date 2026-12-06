import 'package:flutter/foundation.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import '../app/nudges/nudge.dart';
import '../app/nudges/nudge_center.dart';
import '../app/routes.dart';
import 'capture_api.dart';
import 'formats.dart';
import 'ledger.dart';
import 'track_from.dart';

/// Drains the native capture queue through the Dart parser.
///
/// Each reading is first written back to the native queue (encrypted), which
/// completes the row, and then recorded in the ledger. A ledger failure never
/// loses capture: the apply job's reconcile-all pass records it later.
/// [ledger] is used if given (the caller closes it); otherwise one is opened
/// for this run, or recording is skipped where there is none (core build).
/// With [nudges] (the queue worker's engine), fresh live payments are posted
/// as [NudgeKind.newPayment] nudges. [sameIsolate]: an opened ledger runs
/// SQLite on this isolate (a worker isolate, `runOffUiOrHere`).
Future<int> processPendingQueue(
  CaptureApi api, {
  NudgeCenter? nudges,
  DateTime Function() now = DateTime.now,
  LedgerStore? ledger,
  bool sameIsolate = false,
}) => withLedger(api, ledger, (ledger) => _process(api, nudges, now, ledger), sameIsolate: sameIsolate);

Future<int> _process(CaptureApi api, NudgeCenter? nudges, DateTime Function() now, LedgerStore? ledger) async {
  const notifyWindow = Duration(minutes: 10);
  final fresh = <(PendingEvent, Observation)>[];
  var count = 0;
  final book = await loadRuleBook(api);
  // Messages before the track-from date are completed as usual but not
  // recorded. If the date cannot be read, nothing is recorded this run
  // (reconcile-all catches up); capture itself never depends on it.
  DateTime? from;
  if (ledger != null) {
    try {
      from = await loadTrackFrom(api, now: now);
    } on Object catch (e) {
      debugPrint('MoneyLedger track-from failed: ${e.runtimeType}');
      ledger = null;
    }
  }

  while (true) {
    final batch = await api.pending(limit: 50);
    if (batch.isEmpty) break;
    for (final e in batch) {
      final obs = book.parse(e.body).withMessage(e.message);
      await api.complete(e.id, status: 'processed', resultJson: observationJson(obs, e.body));
      if (from != null && isTracked(e.message, from)) await recordInLedger(ledger, e.message, obs);
      count++;
      // History imports must not produce a notification storm.
      if (e.source == 'sms-live' &&
          now().difference(e.receivedAt) < notifyWindow &&
          obs.status != ObservationStatus.ignored) {
        fresh.add((e, obs));
      }
    }
  }

  if (nudges != null && fresh.isNotEmpty) {
    try {
      for (final n in newPaymentNudges(fresh, now())) {
        await nudges.post(n);
      }
    } on Object catch (e) {
      // Capture never depends on a notification. No content in logs.
      debugPrint('MoneyCapture nudge failed: ${e.runtimeType}');
    }
  }
  return count;
}

/// The nudges for fresh live payments: one each, or one summary when there
/// are more than three (no storms).
List<Nudge> newPaymentNudges(List<(PendingEvent, Observation)> fresh, DateTime now) {
  const maxIndividual = 3;
  if (fresh.length > maxIndividual) {
    return [
      Nudge(
        kind: NudgeKind.newPayment,
        title: '${fresh.length} new transactions',
        body: 'Open Money to review',
        route: ActivityRoute(),
        dedupeKey: 'sms:batch:${fresh.first.$1.id}-${fresh.last.$1.id}',
        // Each summary replaces the last one on screen.
        tag: 'sms:summary',
        createdAt: now,
      ),
    ];
  }
  return [
    for (final (e, o) in fresh)
      Nudge(
        kind: NudgeKind.newPayment,
        title: notificationTitle(o),
        body: notificationText(o),
        route: o.status == ObservationStatus.needsReview ? const ReviewRoute() : ActivityRoute(),
        dedupeKey: 'sms:${e.id}',
        createdAt: now,
      ),
  ];
}

String notificationTitle(Observation o) {
  // Not money moved, whatever the status: never "spent" or "received".
  switch (o.kind) {
    case ObservationKind.upcoming:
      return 'Upcoming payment';
    case ObservationKind.failed:
      return 'Failed payment';
    case ObservationKind.reversal:
      return 'Reversed payment';
    case ObservationKind.transaction || ObservationKind.balance || ObservationKind.other:
      break;
  }
  if (!o.movesMoney || o.amountMinor == null) {
    return 'Bank message needs review';
  }
  final verb = o.direction == Direction.debit ? 'spent' : 'received';
  return '${formatInr(o.amountMinor!)} $verb';
}

/// Short label for a kind that is not money moved, or null for a transaction.
String? kindLabel(ObservationKind k) => switch (k) {
      ObservationKind.transaction => null,
      ObservationKind.upcoming => 'upcoming',
      ObservationKind.failed => 'failed',
      ObservationKind.reversal => 'reversed',
      ObservationKind.balance => 'balance',
      ObservationKind.other => 'not a payment',
    };

String notificationText(Observation o) {
  final parts = [
    if (o.kind != ObservationKind.transaction && o.amountMinor != null) formatInr(o.amountMinor!),
    if (o.counterparty != null) o.counterparty!,
    if (o.accountLast4 != null) 'a/c ••${o.accountLast4}',
    'unverified',
  ];
  return parts.join(' · ');
}
