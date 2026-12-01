import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';

import 'capture_api.dart';
import 'formats.dart';

/// Drains the native capture queue through the Dart parser.
///
/// Spike behaviour: the parsed observation is written back to the native
/// queue (encrypted). In P1 this becomes: commit observation to the ledger DB,
/// then acknowledge the queue row — in that order.
Future<int> processPendingQueue(
  CaptureApi api, {
  bool notify = false,
  DateTime Function() now = DateTime.now,
}) async {
  const notifyWindow = Duration(minutes: 10);
  const maxIndividualNotifications = 3;
  final fresh = <(PendingEvent, SmsObservation)>[];
  var count = 0;
  final book = await loadRuleBook(api);

  while (true) {
    final batch = await api.pending(limit: 50);
    if (batch.isEmpty) break;
    for (final e in batch) {
      final obs = book.parse(e.body);
      await api.complete(e.id, status: 'processed', resultJson: observationJson(obs, e.body));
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

String notificationTitle(SmsObservation o) {
  if (o.status != ObservationStatus.parsed || o.amountMinor == null) {
    return 'Bank message needs review';
  }
  final verb = o.direction == Direction.debit ? 'spent' : 'received';
  return '${formatInr(o.amountMinor!)} $verb';
}

String notificationText(SmsObservation o) {
  final parts = [
    if (o.counterparty != null) o.counterparty!,
    if (o.accountLast4 != null) 'a/c ••${o.accountLast4}',
    'unverified',
  ];
  return parts.join(' · ');
}
