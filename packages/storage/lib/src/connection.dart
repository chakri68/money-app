/// Connection setup for the ledger file: encryption key, WAL, busy timeout.
library;

import 'package:sqlite3/common.dart';

final _hexKey = RegExp(r'^[0-9a-f]{64}$');

/// Prepares a raw connection to the ledger file. With [hexKey] (32 bytes as
/// 64 lowercase hex characters, from the Keystore) the file is encrypted in
/// the SQLCipher 4 format by SQLite3MultipleCiphers (ADR-004); throws if this
/// SQLite has no cipher support rather than open the ledger unencrypted, and
/// throws on a wrong key. Then WAL and a 5 s busy timeout, since the UI and
/// the headless worker may both open the file.
///
/// Pass it as drift's `NativeDatabase(..., setup: ...)`.
void prepareLedgerConnection(CommonDatabase db, {String? hexKey}) {
  if (hexKey != null) {
    if (!_hexKey.hasMatch(hexKey)) throw ArgumentError('ledger key must be 64 lowercase hex characters');
    if (db.select('PRAGMA cipher').isEmpty) {
      throw StateError('SQLite without cipher support: refusing to open the ledger unencrypted');
    }
    db.execute("PRAGMA cipher = 'sqlcipher'");
    db.execute('PRAGMA legacy = 4');
    db.execute("PRAGMA key = '$hexKey'");
    // Fails here (not at first use) when the key is wrong.
    db.select('SELECT count(*) FROM sqlite_master');
  }
  db.execute('PRAGMA busy_timeout = 5000');
  db.execute('PRAGMA journal_mode = WAL');
}
