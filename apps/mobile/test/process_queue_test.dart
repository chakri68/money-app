import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/process_queue.dart';
import 'package:money_ingestion/money_ingestion.dart';

class FakeCaptureApi implements CaptureApi {
  FakeCaptureApi(this.rows);
  final List<Map<String, Object>> rows;
  final completed = <int, String>{};
  final notifications = <String>[];
  final savedRules = <String, String>{};

  @override
  Future<List<String>> rules() async => savedRules.values.toList();

  @override
  Future<void> saveRule(String id, String json) async => savedRules[id] = json;

  @override
  Future<void> aiDelete(String key) async {}

  @override
  Future<List<PendingEvent>> pending({int limit = 50}) async => [
        for (final r in rows)
          if (!completed.containsKey(r['id'])) PendingEvent.fromMap(r),
      ].take(limit).toList();

  @override
  Future<void> complete(int id, {required String status, required String resultJson}) async =>
      completed[id] = resultJson;

  @override
  Future<void> notify({required int id, required String title, required String text}) async =>
      notifications.add('$title | $text');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Map<String, Object> row(int id, String source, DateTime at, String body, {DateTime? sentAt}) => {
      'id': id,
      'source': source,
      'receivedAt': at.millisecondsSinceEpoch,
      'sender': 'VM-HDFCBK',
      'body': body,
      'sentAt': ?sentAt?.millisecondsSinceEpoch,
    };

void main() {
  final now = DateTime(2026, 12, 1, 12);

  test('processes every pending row and notifies only fresh live SMS', () async {
    final api = FakeCaptureApi([
      row(1, 'sms-live', now, 'Sent Rs.250.00 From A/C *1234 To zomato@hdfcbank Ref 612345678901'),
      row(2, 'sms-history', now.subtract(const Duration(days: 3)), 'Rs 99 debited from a/c 1234'),
      row(3, 'sms-live', now.subtract(const Duration(hours: 2)), 'Rs 10 debited from a/c 1234'),
    ]);
    final n = await processPendingQueue(api, notify: true, now: () => now);
    expect(n, 3);
    expect(api.completed.keys, unorderedEquals([1, 2, 3]));
    expect(api.notifications, hasLength(1));
    expect(api.notifications.single, startsWith('₹250.00 spent'));
    expect(jsonDecode(api.completed[1]!)['amountMinor'], 25000);
  });

  test('many fresh SMS collapse into one summary notification', () async {
    final api = FakeCaptureApi([
      for (var i = 1; i <= 5; i++) row(i, 'sms-live', now, 'Rs $i debited from a/c 1234'),
    ]);
    await processPendingQueue(api, notify: true, now: () => now);
    expect(api.notifications, ['5 new transactions | Open Money to review']);
  });

  test('pending rows carry sentAt (receivedAt for legacy rows) and a source message', () {
    final sent = now.subtract(const Duration(minutes: 3));
    final e = PendingEvent.fromMap(row(4, 'sms-live', now, 'Rs 10 debited from a/c 1234', sentAt: sent));
    expect(e.sentAt, sent);
    expect(e.message.id, 'sms:4');
    expect(e.message.institutionId, 'hdfc');
    expect(e.message.sentAt, sent);
    expect(PendingEvent.fromMap(row(5, 'sms-live', now, 'x')).sentAt, now);
    final s = StoredEvent.fromMap({...row(6, 'sms-live', now, 'x', sentAt: sent), 'result': '{}'});
    expect(s.sentAt, sent);
    expect(s.message.id, 'sms:6');
    expect(StoredEvent.fromMap({...row(7, 'sms-live', now, 'x'), 'result': '{}'}).sentAt, now);
  });

  test('readings are dated by sentAt and attributed to the institution', () async {
    final sent = now.subtract(const Duration(minutes: 3));
    final api = FakeCaptureApi([row(1, 'sms-live', now, 'Rs 10 debited from a/c 1234', sentAt: sent)]);
    await processPendingQueue(api, now: () => now);
    final o = Observation.fromJson(jsonDecode(api.completed[1]!) as Map<String, Object?>);
    expect(o.occurredAt, sent);
    expect(o.institutionId, 'hdfc');
    expect(o.source, MessageSource.sms);
  });

  test('non-transaction kinds are not announced as money spent', () {
    Observation o(ObservationKind k, ObservationStatus s) =>
        Observation(status: s, parser: 'ai:g', kind: k, amountMinor: 500000, direction: Direction.debit);
    expect(notificationTitle(o(ObservationKind.upcoming, ObservationStatus.parsed)), 'Upcoming payment');
    expect(notificationTitle(o(ObservationKind.upcoming, ObservationStatus.needsReview)), 'Upcoming payment');
    expect(notificationTitle(o(ObservationKind.failed, ObservationStatus.parsed)), 'Failed payment');
    expect(notificationTitle(o(ObservationKind.reversal, ObservationStatus.parsed)), 'Reversed payment');
    expect(notificationTitle(o(ObservationKind.transaction, ObservationStatus.needsReview)),
        'Bank message needs review');
    expect(notificationTitle(o(ObservationKind.transaction, ObservationStatus.parsed)), startsWith('₹5,000.00 spent'));
  });
}
