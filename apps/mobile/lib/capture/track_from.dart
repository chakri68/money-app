import 'dart:convert';

import 'package:flutter/services.dart' show PlatformException;
import 'package:money_ingestion/money_ingestion.dart';

import 'capture_api.dart';

/// "Track from": one date (local midnight) from which messages are imported,
/// read by the model, recorded in the ledger and counted. Messages before it
/// are kept in the capture queue (and their ledger rows, if any, stay) but
/// are ignored. Stored in the capture queue's encrypted key-value store, so
/// the UI and the headless job engines read the same value.

const trackFromKey = 'settings:trackFrom';

/// How far back history can be imported (Kotlin's MAX_HISTORY_DAYS).
const maxHistoryImport = Duration(days: 730);

String trackFromJson(DateTime at) => jsonEncode({'at': at.millisecondsSinceEpoch});

DateTime? _parse(String json) {
  try {
    final at = (jsonDecode(json) as Map<String, Object?>)['at'];
    return at is int ? DateTime.fromMillisecondsSinceEpoch(at) : null;
  } on Object {
    return null;
  }
}

enum TrackFromChoice {
  thisMonth('Start of this month'),
  last3Months('Last 3 months'),
  noPast("Don't import past messages");

  const TrackFromChoice(this.label);
  final String label;
}

/// The date of [c] on [now]: the 1st of this month; the 1st of the month two
/// months back (this month and the two before it); today.
DateTime trackFromFor(TrackFromChoice c, DateTime now) => switch (c) {
  TrackFromChoice.thisMonth => DateTime(now.year, now.month),
  TrackFromChoice.last3Months => DateTime(now.year, now.month - 2),
  TrackFromChoice.noPast => DateTime(now.year, now.month, now.day),
};

/// The choice whose date on [now] is [at], if any.
TrackFromChoice? choiceOf(DateTime at, DateTime now) =>
    TrackFromChoice.values.where((c) => trackFromFor(c, now) == at).firstOrNull;

/// The saved date, or null when none is (saves nothing).
Future<DateTime?> savedTrackFrom(CaptureApi api) async {
  final saved = (await api.aiGet(trackFromKey))[trackFromKey];
  return saved == null ? null : _parse(saved);
}

/// The saved date. When none is saved, the start of the current month, which
/// is saved then, so the date never moves on to next month by itself.
Future<DateTime> loadTrackFrom(CaptureApi api, {DateTime Function() now = DateTime.now}) async {
  final saved = (await api.aiGet(trackFromKey))[trackFromKey];
  final at = saved == null ? null : _parse(saved);
  if (at != null) return at;
  final d = trackFromFor(TrackFromChoice.thisMonth, now());
  await api.aiPut(trackFromKey, trackFromJson(d));
  return d;
}

/// Whether [m] is on or after [from]: only those are read, recorded and
/// counted. The message's sent time, the time its readings carry into the
/// ledger, so the boundary is the same everywhere.
bool isTracked(SourceMessage m, DateTime from) => !m.sentAt.isBefore(from);

/// Imports SMS history from the track-from date (bounded by
/// [maxHistoryImport]).
Future<HistoryImport> importTracked(CaptureApi api, {DateTime Function() now = DateTime.now}) async {
  final from = await loadTrackFrom(api, now: now);
  return api.importHistory(since: _bounded(from, now()));
}

DateTime _bounded(DateTime from, DateTime now) {
  final limit = now.subtract(maxHistoryImport);
  return from.isBefore(limit) ? limit : from;
}

/// Saves [to] (as local midnight). Moving it earlier imports the extra range
/// when SMS can be read and starts a read; the caller then starts the apply
/// job, which records the newly tracked messages already in the queue (the
/// import schedules the queue worker for the new ones). Moving it later only
/// narrows what counts.
Future<({bool earlier, HistoryImport? imported})> changeTrackFrom(
  CaptureApi api,
  DateTime to, {
  DateTime Function() now = DateTime.now,
}) async {
  final day = DateTime(to.year, to.month, to.day);
  final before = await loadTrackFrom(api, now: now);
  await api.aiPut(trackFromKey, trackFromJson(day));
  if (!day.isBefore(before)) return (earlier: false, imported: null);
  // Saved first, so the queue worker records what the import adds.
  final imported = (await api.capabilities()).smsGranted ? await api.importHistory(since: _bounded(day, now())) : null;
  // The model reads the newly tracked range (an import that adds nothing
  // schedules nothing). An auto read: a backlog waits for the charger. False
  // when the model lane is busy; a running read plans with the new date.
  try {
    await api.aiJobStart('read');
  } on PlatformException {
    // No job support here (e.g. the core build): nothing to read with.
  }
  return (earlier: true, imported: imported);
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "1 Dec 2026".
String dayLabel(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
