import 'dart:io';

import 'package:drift/native.dart';
import 'package:money_storage/money_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'capture_api.dart';

/// File name of the ledger in the app documents directory.
const ledgerFileName = 'ledger.db';

/// Opens the ledger: an encrypted file (SQLCipher format, key from the
/// Keystore via [CaptureApi.ledgerKey]; see ADR-004) in the app documents
/// directory, with WAL and a 5 s busy timeout so the UI and the headless
/// worker engines can both open it. Refuses to open it unencrypted.
/// [directory] overrides the documents directory (tests).
Future<LedgerStore> openLedger(CaptureApi api, {Directory? directory}) async {
  final key = await api.ledgerKey();
  final dir = directory ?? await getApplicationDocumentsDirectory();
  final file = File('${dir.path}/$ledgerFileName');
  return LedgerStore.open(
    NativeDatabase.createInBackground(file, setup: (db) => prepareLedgerConnection(db, hexKey: key)),
  );
}
