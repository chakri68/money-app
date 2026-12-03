// All messages in this file are synthetic test data, not real messages.
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/capture/ai_read.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_app/capture/ledger.dart';
import 'package:money_app/capture/process_queue.dart';
import 'package:money_app/capture/track_from.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'formats_test.dart' show upiA, upiB;
import 'ledger_wiring_test.dart' show WiringApi;

const smallDebit = 'Rs.10.00 debited from a/c 1234';

/// The phone's SMS inbox behind "import history": rows at or after `since`
/// that are not in the capture queue yet are queued as history.
class TrackApi extends WiringApi {
  final phone = <(String, DateTime)>[];
  final sinces = <DateTime>[];
  final jobStarts = <String>[];
  bool smsGranted = true;

  @override
  Future<bool> aiJobStart(String kind, {bool now = false}) async {
    jobStarts.add(now ? '$kind:now' : kind);
    return true;
  }

  @override
  Future<CaptureStatus> capabilities() async => CaptureStatus(supported: true, smsGranted: smsGranted);

  @override
  Future<HistoryImport> importHistory({required DateTime since}) async {
    sinces.add(since);
    var added = 0;
    for (final (body, at) in phone) {
      if (at.isBefore(since)) continue;
      if (inbox.any((r) => r['body'] == body && r['sentAt'] == at.millisecondsSinceEpoch)) continue;
      arrive(100 + inbox.length, body, at);
      inbox.last['source'] = 'sms-history';
      added++;
    }
    return HistoryImport(scanned: phone.length, candidates: phone.length, added: added);
  }
}

void main() {
  moreTests();
  final now = DateTime(2026, 12, 3, 12);
  final dec1 = DateTime(2026, 12);
  final old = DateTime(2026, 11, 20, 9);
  final recent = DateTime(2026, 12, 2, 9);
  late LedgerStore ledger;
  setUp(() => ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => now));
  tearDown(() => ledger.close());

  TrackApi api({DateTime? from}) {
    final a = TrackApi();
    if (from != null) a.store[Prefs.trackFrom.key] = Prefs.trackFrom.encode(from)!;
    return a;
  }

  test('unset, it is the start of this month, saved by the first reader so it never drifts', () async {
    final a = api()..defaultTrackFrom = null;
    expect(await loadTrackFrom(a, now: () => now), dec1);
    expect(a.store[Prefs.trackFrom.key], isNotNull, reason: 'persisted');
    // Next month, the UI or a headless job still sees the same date.
    expect(await loadTrackFrom(a, now: () => DateTime(2027, 1, 5)), dec1);
  });

  test('the choices', () {
    expect(trackFromFor(TrackFromChoice.thisMonth, now), dec1);
    expect(trackFromFor(TrackFromChoice.last3Months, now), DateTime(2026, 10));
    expect(trackFromFor(TrackFromChoice.last3Months, DateTime(2027, 1, 31, 23)), DateTime(2026, 11));
    expect(trackFromFor(TrackFromChoice.noPast, now), DateTime(2026, 12, 3));
    expect(choiceOf(DateTime(2026, 10), now), TrackFromChoice.last3Months);
    expect(choiceOf(DateTime(2026, 9, 14), now), isNull);
  });

  test('import history fetches from the track-from date, bounded by the import limit', () async {
    final a = api(from: dec1);
    await importTracked(a, now: () => now);
    expect(a.sinces, [dec1]);
    a.store[Prefs.trackFrom.key] = Prefs.trackFrom.encode(DateTime(2020))!;
    await importTracked(a, now: () => now);
    expect(a.sinces.last, now.subtract(maxHistoryImport));
  });

  test('the read job never reads messages from before the track-from date', () async {
    final a = api(from: dec1)
      ..arrive(1, upiA, old)
      ..arrive(2, upiB, recent);
    await processPendingQueue(a, now: () => now, ledger: ledger);
    await runReadJob(a, ledger: ledger);
    expect(a.proposeCalls, 1);
    expect(a.store.keys.where((k) => k.startsWith('read:')), [readKey(2)]);
    final s = readStats(await a.events(), await loadReads(a), await loadRuleBook(a), 'm.litertlm', from: dec1);
    expect((s.read, s.total), (1, 1));
  });

  test('messages from before it are completed but never recorded in the ledger', () async {
    final a = api(from: dec1)
      ..arrive(1, upiA, old)
      ..arrive(2, upiB, recent)
      ..arrive(3, smallDebit, dec1); // exactly at the boundary: counts
    await processPendingQueue(a, now: () => now, ledger: ledger);
    expect(a.completed.keys, unorderedEquals([1, 2, 3]), reason: 'capture is unchanged');
    expect(await ledger.observation('sms:1'), isNull);
    expect(await ledger.observation('sms:2'), isNotNull);
    expect(await ledger.observation('sms:3'), isNotNull);

    // A saved model reading of the old message: the apply job rewrites its
    // queue row, but neither the rewrite pass nor reconcile-all records it.
    final e = (await a.events()).firstWhere((e) => e.id == 1);
    final r = await a.llmPropose(smsExtractSystemPrompt, modelInput(e.message));
    await a.aiPut(readKey(1), jsonEncode(AiRead(raw: r.raw, model: 'm.litertlm', prompt: promptVersion, ms: 1).toJson()));
    await runApplyJob(a, ledger: ledger);
    expect(Observation.fromJson(jsonDecode(a.completed[1]!) as Map<String, Object?>).parser, 'ai:m.litertlm');
    expect(await ledger.observation('sms:1'), isNull);
    expect((await ledger.posted()).length, 2);
  });

  test('the summary counts only from the track-from date; older ledger rows stay', () async {
    final a = api(from: dec1)
      ..arrive(1, upiA, old)
      ..arrive(2, upiB, recent);
    // Recorded before there was a track-from date (e.g. a 90-day backfill).
    a.store[Prefs.trackFrom.key] = Prefs.trackFrom.encode(DateTime(2026, 9))!;
    await processPendingQueue(a, now: () => now, ledger: ledger);
    expect((await loadLedgerSummary(a, ledger: ledger))!.posted, 2);

    a.store[Prefs.trackFrom.key] = Prefs.trackFrom.encode(dec1)!;
    final s = (await loadLedgerSummary(a, ledger: ledger))!;
    expect(s.posted, 1);
    expect(s.linkedMessages, 1);
    expect((await ledger.txns()).length, 2, reason: 'nothing deleted');
  });

  test('moving the date earlier imports the extra range and records it; later only narrows', () async {
    final a = api(from: dec1)
      ..phone.addAll([(upiA, old), (upiB, recent)])
      // Captured before (an older import), never recorded.
      ..arrive(1, smallDebit, DateTime(2026, 11, 25));
    await processPendingQueue(a, now: () => now, ledger: ledger);
    await importTracked(a, now: () => now);
    await processPendingQueue(a, now: () => now, ledger: ledger);
    expect(a.inbox.length, 2, reason: 'only the recent message was imported');
    expect((await ledger.posted()).length, 1);

    final change = await changeTrackFrom(a, DateTime(2026, 11), now: () => now);
    expect(change.earlier, isTrue);
    expect(a.sinces.last, DateTime(2026, 11));
    expect(change.imported!.added, 1);
    expect(await loadTrackFrom(a), DateTime(2026, 11));
    expect(a.jobStarts, ['read'], reason: 'an auto read: it waits for the charger if it is a backlog');
    // What the screen starts next: the queue worker (scheduled by the
    // import) and the apply job.
    await processPendingQueue(a, now: () => now, ledger: ledger);
    await runApplyJob(a, ledger: ledger);
    expect((await ledger.posted()).length, 3);
    expect(await ledger.observation('sms:1'), isNotNull, reason: 'the earlier capture is recorded too');
    expect((await loadLedgerSummary(a, ledger: ledger))!.posted, 3);

    final later = await changeTrackFrom(a, dec1, now: () => now);
    expect(later.earlier, isFalse);
    expect(later.imported, isNull);
    expect(a.sinces.length, 2, reason: 'no import when moving later');
    expect(a.jobStarts, ['read'], reason: 'no new read when moving later');
    expect((await loadLedgerSummary(a, ledger: ledger))!.posted, 1);
  });

  test('without SMS access, moving earlier imports nothing but still counts what is stored', () async {
    final a = api(from: dec1)
      ..smsGranted = false
      ..arrive(1, smallDebit, DateTime(2026, 11, 25));
    await processPendingQueue(a, now: () => now, ledger: ledger);
    final change = await changeTrackFrom(a, DateTime(2026, 11), now: () => now);
    expect(change.earlier, isTrue);
    expect(change.imported, isNull);
    expect(a.sinces, isEmpty);
    expect(a.jobStarts, ['read'], reason: 'stored messages from the new range still need reading');
    await runApplyJob(a, ledger: ledger);
    expect(await ledger.observation('sms:1'), isNotNull);
  });
}

/// The capture store answers everything but the key-value reads.
class NoSettingsApi extends TrackApi {
  @override
  Future<Map<String, String>> aiGet(String prefix) async => throw PlatformException(code: 'STATE');
}

void moreTests() {
  final now = DateTime(2026, 12, 3, 12);
  final dec1 = DateTime(2026, 12);

  test('the formats card lists only formats seen from the track-from date', () async {
    final a = TrackApi()
      ..store[Prefs.trackFrom.key] = Prefs.trackFrom.encode(dec1)!
      ..arrive(1, upiA, DateTime(2026, 11, 20, 9))
      ..arrive(2, smallDebit, DateTime(2026, 12, 2, 9));
    await processPendingQueue(a, now: () => now);
    final events = await a.events();
    final book = await loadRuleBook(a);
    expect(unconfirmedFormats(events, book).length, 2, reason: 'both formats are stored');
    final shown = formatsToConfirm(events, book, from: dec1);
    expect(shown.single.events.single.id, 2);
  });

  test('if the date cannot be read, the queue job still completes every row and records nothing', () async {
    final ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
    addTearDown(ledger.close);
    final a = NoSettingsApi()
      ..arrive(1, upiA, DateTime(2026, 11, 20, 9))
      ..arrive(2, upiB, DateTime(2026, 12, 2, 9));
    expect(await processPendingQueue(a, now: () => now, ledger: ledger), 2);
    expect(a.completed.keys, unorderedEquals([1, 2]));
    expect(await ledger.txns(), isEmpty);
    expect(await ledger.observation('sms:2'), isNull);
  });
}
