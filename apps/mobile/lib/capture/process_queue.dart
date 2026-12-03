import 'package:flutter/foundation.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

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
Future<int> processPendingQueue(
  CaptureApi api, {
  bool notify = false,
  DateTime Function() now = DateTime.now,
  LedgerStore? ledger,
}) =>
    withLedger(api, ledger, (ledger) => _process(api, notify, now, ledger));

Future<int> _process(CaptureApi api, bool notify, DateTime Function() now, LedgerStore? ledger) async {
  const notifyWindow = Duration(minutes: 10);
  const maxIndividualNotifications = 3;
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

  if (notify && fresh.isNotEmpty) {
    if (fresh.length > maxIndividualNotifications) {
      await api.notify(
          id: 0,
          title: '${fresh.length} new transactions',
          text: 'Open Money to review');
    } else {
      for (final (e, o) in fresh) {
        await api.notify(id: e.id, title: notificationTitle(o), text: notificationText(o));
      }
    }
  }
  return count;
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
