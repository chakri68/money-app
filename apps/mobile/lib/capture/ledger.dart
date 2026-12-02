import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'capture_api.dart';

/// File name of the ledger in the app documents directory.
const ledgerFileName = 'ledger.db';

/// Opens the ledger: an encrypted file (SQLCipher format, key from the
/// Keystore via [CaptureApi.ledgerKey]; see ADR-004) in the app documents
/// directory (from Kotlin, [CaptureApi.ledgerDirectory], so it works in the
/// headless engines too), with WAL and a 5 s busy timeout so the UI and the
/// worker engines can both open it. Refuses to open it unencrypted.
/// [directory] overrides the documents directory (tests).
Future<LedgerStore> openLedger(CaptureApi api, {Directory? directory}) async {
  final key = await api.ledgerKey();
  final dir = directory?.path ?? await api.ledgerDirectory();
  final file = File('$dir/$ledgerFileName');
  return LedgerStore.openReady(
    () => NativeDatabase.createInBackground(file, setup: (db) => prepareLedgerConnection(db, hexKey: key)),
  );
}

/// The ledger for a job or a screen, or null when there is none to use: the
/// core build has no ledger (UNSUPPORTED), or it cannot be opened now. Never
/// throws; logs no content. Jobs then skip recording, and the apply job's
/// reconcile-all pass catches up later.
Future<LedgerStore?> tryOpenLedger(CaptureApi api) async {
  try {
    return await openLedger(api);
  } on PlatformException catch (e) {
    if (e.code != 'UNSUPPORTED') debugPrint('MoneyLedger open failed: ${e.code}');
  } on MissingPluginException {
    // No platform side (tests, previews).
  } on Object catch (e) {
    debugPrint('MoneyLedger open failed: ${e.runtimeType}');
  }
  return null;
}

/// Runs [body] with [ledger] if given (the caller keeps it open), else with a
/// ledger opened for this run and closed after it (null if there is none).
Future<T> withLedger<T>(CaptureApi api, LedgerStore? ledger, Future<T> Function(LedgerStore?) body) async {
  if (ledger != null) return body(ledger);
  final opened = await tryOpenLedger(api);
  try {
    return await body(opened);
  } finally {
    try {
      await opened?.close();
    } on Object catch (e) {
      debugPrint('MoneyLedger close failed: ${e.runtimeType}');
    }
  }
}

/// Records [o], the current reading of [m], in [ledger]. Called after the
/// reading is saved to the capture queue, so a ledger failure never loses
/// capture: it is logged (no content) and the reconcile-all pass of the apply
/// job records the message later (recording is idempotent).
Future<void> recordInLedger(LedgerStore? ledger, SourceMessage m, Observation o) async {
  if (ledger == null) return;
  try {
    await ledger.record(m, o);
  } on Object catch (e) {
    debugPrint('MoneyLedger record failed: ${e.runtimeType}');
  }
}

/// Reconcile all: records every stored message's current reading, oldest
/// first. Readings already recorded are skipped by the ledger, so this is
/// cheap to repeat and an interrupted run is finished by the next.
/// [onItem] is called before each message with (done, total); returning true
/// stops the pass.
Future<void> reconcileAll(
  LedgerStore ledger,
  List<StoredEvent> events, {
  Future<bool> Function(int done, int total)? onItem,
}) async {
  final ordered = [...events]..sort((a, b) {
      final t = a.sentAt.compareTo(b.sentAt);
      return t != 0 ? t : a.id.compareTo(b.id);
    });
  for (var i = 0; i < ordered.length; i++) {
    if (onItem != null && await onItem(i, ordered.length)) return;
    final e = ordered[i];
    final Observation o;
    try {
      o = Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>);
    } on Object {
      continue; // An unreadable stored reading is left for the apply job to rewrite.
    }
    await recordInLedger(ledger, e.message, o);
  }
}

/// The ledger's counts for the Activity screen (saved state only), or null
/// when there is no ledger.
Future<LedgerSummary?> loadLedgerSummary(CaptureApi api) => withLedger(api, null, (l) async {
      try {
        return await l?.summary();
      } on Object catch (e) {
        debugPrint('MoneyLedger summary failed: ${e.runtimeType}');
        return null;
      }
    });

String ledgerSummaryLine(LedgerSummary s) =>
    '${s.posted} transactions · ${s.linkedMessages} messages linked · ${s.review} to review · '
    '${s.upcoming} upcoming · ${s.posted - s.verified} unverified';
