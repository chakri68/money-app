import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/ai_read.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_ingestion/money_ingestion.dart';

import 'formats_test.dart' show JobApi, stored, upiA, upiB;

/// Polite long reads: a backlog (more than [backlogThreshold] messages to
/// read) runs only while charging with the screen off, pausing between
/// messages; a live read (a few new messages) runs at once; "Read now"
/// overrides the rules for one run.

const idle = DeviceState(screenOn: false, charging: true);
const inUse = DeviceState(screenOn: true, charging: false);

List<StoredEvent> backlog(int n, {int from = 1}) => [for (var i = from; i < from + n; i++) stored(i, upiA)];

void main() {
  final now = DateTime(2026, 12, 3, 12);
  late List<Duration> pauses;
  Future<void> pause(Duration d) async => pauses.add(d);
  setUp(() => pauses = []);

  Future<void> run(JobApi api, {bool readNow = false}) =>
      runReadJob(api, now: readNow, pause: pause, clock: () => now);

  test('more than the threshold to read is a backlog; Read now never is', () {
    expect(readPace(1), ReadPace.live);
    expect(readPace(backlogThreshold), ReadPace.live);
    expect(readPace(backlogThreshold + 1), ReadPace.backlog);
    expect(readPace(500, now: true), ReadPace.live);
  });

  test('only a backlog needs charging with the screen off', () {
    expect(idle.allowsBacklog, isTrue);
    expect(const DeviceState(screenOn: true, charging: true).allowsBacklog, isFalse);
    expect(const DeviceState(screenOn: false, charging: false).allowsBacklog, isFalse);
  });

  test('a live read runs at once, in use and on battery, without pauses', () async {
    final api = JobApi(backlog(backlogThreshold));
    await run(api);
    expect(api.proposeCalls, backlogThreshold);
    expect(pauses, isEmpty);
    expect(api.defers, 0);
  });

  test('a backlog waits while the phone is in use: nothing read, the job re-queues itself', () async {
    final api = JobApi(backlog(backlogThreshold + 1));
    await run(api);
    expect(api.proposeCalls, 0);
    expect(api.defers, 1);
  });

  test('a backlog on battery with the screen off still waits', () async {
    final api = JobApi(backlog(8))..device = () => const DeviceState(screenOn: false, charging: false);
    await run(api);
    expect(api.proposeCalls, 0);
    expect(api.defers, 1);
  });

  test('a backlog reads everything while charging with the screen off, pausing after each message', () async {
    final api = JobApi(backlog(8))..device = () => idle;
    await run(api);
    expect(api.proposeCalls, 8);
    expect(pauses, List.filled(8, backlogPause));
    expect(api.defers, 0);
    expect(api.deviceChecks, greaterThanOrEqualTo(8), reason: 'checked before every message');
  });

  test('the screen coming on stops a backlog between messages; the next run resumes it', () async {
    final events = backlog(8);
    final api = JobApi(events);
    var calls = 0;
    api.device = () => ++calls <= 3 ? idle : inUse;
    await run(api);
    expect(api.proposeCalls, 3);
    expect(api.defers, 1);

    final again = JobApi(events)
      ..store.addAll(api.store)
      ..device = () => idle;
    await run(again);
    expect(again.proposeCalls, 5, reason: 'only what was not read yet');
    expect(again.defers, 0);
  });

  test('Read now reads a backlog at once, in use, without pauses', () async {
    final api = JobApi(backlog(8));
    await run(api, readNow: true);
    expect(api.proposeCalls, 8);
    expect(pauses, isEmpty);
    expect(api.defers, 0);
    expect(api.deviceChecks, 0);
  });

  StoredEvent live(int id, DateTime at) => StoredEvent.fromMap({
        'id': id,
        'source': 'sms-live',
        'receivedAt': at.millisecondsSinceEpoch,
        'sender': 'VM-HDFCBK',
        'body': upiA,
        'result': observationJson(parseGenericSms(upiA), upiA),
      });

  List<int> readOrder(JobApi api) =>
      [for (final k in api.store.keys) if (k.startsWith('read:')) int.parse(k.substring(5))];

  test('a live SMS that arrives during a backlog run is read before the run waits again', () async {
    final events = backlog(8);
    final api = JobApi(events);
    var checks = 0;
    api.device = () {
      if (++checks <= 3) return idle;
      // Arrived while the 3rd message was being read; then the screen came on.
      if (checks == 4) events.add(live(100, now.subtract(const Duration(seconds: 5))));
      return inUse;
    };
    await run(api);
    expect(readOrder(api), hasLength(4));
    expect(readOrder(api).last, 100, reason: 'read before waiting again');
    expect(api.defers, 1);
  });

  test('a backlog re-plans every round, so a new message goes to the front', () async {
    final events = backlog(25);
    final api = JobApi(events);
    var checks = 0;
    api.device = () {
      if (++checks == 3) events.add(live(100, now));
      return idle;
    };
    await run(api);
    expect(api.proposeCalls, 26);
    expect(readOrder(api).indexOf(100), backlogRound, reason: 'first in the next round');
  });

  test('a new live SMS is read at once even while a backlog waits', () async {
    final api = JobApi([
      ...backlog(8),
      live(100, now.subtract(const Duration(minutes: 2))),
      live(101, now.subtract(liveWindow + const Duration(minutes: 1))),
    ]);
    await run(api);
    expect(api.proposeCalls, 1, reason: 'only the fresh live capture');
    expect(api.store.keys.where((k) => k.startsWith('read:')), [readKey(100)]);
    expect(api.defers, 1);
    expect(pauses, isEmpty);
  });

  test('a message that always fails is skipped; the others are read and the backlog waits again', () async {
    // The newest message, so it comes first in every plan.
    final failing = StoredEvent.fromMap({
      'id': 50,
      'source': 'sms-history',
      'receivedAt': now.millisecondsSinceEpoch,
      'sender': 'VM-HDFCBK',
      'body': upiB,
      'result': observationJson(parseGenericSms(upiB), upiB),
    });
    final api = JobApi([...backlog(8), failing])..failOn = {upiB};
    var checks = 0;
    api.device = () => ++checks <= 6 ? idle : inUse;
    await run(api);
    expect(api.store.containsKey(readKey(50)), isFalse);
    expect(readOrder(api), hasLength(5), reason: 'read past the failing message');
    expect(api.defers, 1);
  });

  test('three failures in a row end the run; a backlog that read something still waits again', () async {
    final api = JobApi(backlog(8))
      ..failOn = {upiA}
      ..device = () => idle;
    await run(api);
    expect(api.proposeCalls, 3);
    expect(api.defers, 0, reason: 'nothing read: no re-queue (the next trigger tries again)');

    final mixed = [stored(1, upiB), ...backlog(8, from: 2)];
    final api2 = JobApi(mixed)
      ..failOn = {upiA}
      ..device = () => idle;
    await run(api2);
    expect(readOrder(api2), [1]);
    expect(api2.proposeCalls, 4);
    expect(api2.defers, 1);
  });

  test('a second live SMS that arrives while fresh ones are read is read too', () async {
    final events = [...backlog(8), live(100, now.subtract(const Duration(minutes: 1)))];
    final api = JobApi(events);
    var added = false;
    api.device = () => inUse;
    // After the first fresh read lands, a second SMS arrives.
    api.onRead = () {
      if (!added) {
        added = true;
        events.add(live(101, now));
      }
    };
    await run(api);
    expect(readOrder(api), unorderedEquals([100, 101]));
    expect(api.defers, 1);
  });
}
