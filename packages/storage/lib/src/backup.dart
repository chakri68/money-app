/// The backup file (T16, F9): one SQLite3MultipleCiphers database in the
/// SQLCipher 4 format, keyed by the owner's passphrase (SQLCipher's own
/// PBKDF2-HMAC-SHA512 with a random salt per file, 256 000 iterations),
/// holding the ledger's tables as they are plus the backup's own tables:
/// `meta` (format, versions, counts, a SHA-256 of each table), `kv` (the
/// app's settings and feature records), `rules` (confirmed formats), `blobs`
/// (the encrypted files payments use, receipts: each file's bytes as they
/// are on the phone, still encrypted with its own key, which the ledger's
/// `blob_files` copy carries; empty when made without receipts, T19) and,
/// only when the owner asks for it,
/// `messages` (the captured SMS texts). No home-made crypto: sqlite3mc
/// encrypts the whole file, pages and header.
///
/// Pure Dart over `package:sqlite3` (the app's hook builds sqlite3mc): the
/// app hands in paths, keys and records; nothing here logs a value.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show Digest, sha256;
import 'package:sqlite3/sqlite3.dart';

import 'blob_store.dart';

/// The backup file's format. A reader refuses a later one ([BackupTooNew]).
const backupFormat = 1;

/// The backup's own tables; no ledger table may use these names (test).
const backupTables = {'meta', 'kv', 'rules', 'blobs', 'messages'};

/// The shortest passphrase a backup takes.
const minPassphraseLength = 8;

/// A passphrase of this shape (`x'…'`) is taken by sqlite3mc as a raw key,
/// skipping the key derivation: refused ([passphraseRefused]).
final _rawKeyShape = RegExp(r"^[xX]'[0-9a-fA-F]*'$");

/// Why [passphrase] cannot key a backup, or null: shorter than
/// [minPassphraseLength], or shaped like a raw key (`x'…'`). The caller
/// normalises it first (Unicode NFC: the same text typed on two keyboards
/// is one passphrase).
String? passphraseRefused(String passphrase) {
  if (passphrase.length < minPassphraseLength) return 'too short';
  if (_rawKeyShape.hasMatch(passphrase.trim())) return 'raw key shape';
  return null;
}

/// Why a backup cannot be read.
sealed class BackupException implements Exception {
  const BackupException();
}

/// The passphrase does not open the file (or its first page is damaged:
/// SQLCipher cannot tell those apart).
final class WrongPassphrase extends BackupException {
  const WrongPassphrase();
  @override
  String toString() => 'WrongPassphrase';
}

/// Made by a later version of the app: a newer file format, or a ledger
/// schema this build does not know.
final class BackupTooNew extends BackupException {
  const BackupTooNew({required this.format, required this.schema});
  final int format;
  final int schema;
  @override
  String toString() => 'BackupTooNew(format: $format, schema: $schema)';
}

/// The file opens but is not a whole, unchanged backup: truncated, damaged,
/// not a backup, or a table that no longer matches its hash.
final class BackupDamaged extends BackupException {
  const BackupDamaged(this.reason);

  /// What failed (no content: a table name at most).
  final String reason;
  @override
  String toString() => 'BackupDamaged($reason)';
}

/// A confirmed format (`TemplateRule` JSON) kept in the capture queue.
final class BackupRule {
  const BackupRule(this.id, this.json);
  final String id;
  final String json;

  @override
  bool operator ==(Object other) => other is BackupRule && other.id == id && other.json == json;
  @override
  int get hashCode => Object.hash(id, json);
}

/// One captured message with its queue id (the ledger's `sms:<id>`), only
/// in a backup made with "Include message texts".
final class BackupMessage {
  const BackupMessage({
    required this.id,
    required this.source,
    required this.sender,
    required this.body,
    required this.sentAt,
    required this.receivedAt,
    required this.status,
    this.resultJson,
  });
  final int id;
  final String source;
  final String sender;
  final String body;
  final int sentAt;
  final int receivedAt;
  final String status;
  final String? resultJson;

  @override
  bool operator ==(Object other) =>
      other is BackupMessage &&
      other.id == id &&
      other.source == source &&
      other.sender == sender &&
      other.body == body &&
      other.sentAt == sentAt &&
      other.receivedAt == receivedAt &&
      other.status == status &&
      other.resultJson == resultJson;
  @override
  int get hashCode => Object.hash(id, source, sender, body, sentAt, receivedAt, status, resultJson);
}

/// What a backup says about itself (`meta`): shown before a restore.
/// A [BackupMeta.hints] word.
final _hint = RegExp(r'^[a-z][a-zA-Z]{0,31}$');

final class BackupMeta {
  const BackupMeta({
    required this.format,
    required this.appVersion,
    required this.schemaVersion,
    required this.createdAt,
    required this.counts,
    required this.hashes,
    required this.includesMessages,
    this.installId,
    this.settingsVersion = 0,
    this.hints = const {},
    this.sequence = 0,
  });

  final int format;
  final String appVersion;

  /// The ledger's schema version when it was backed up (`user_version`).
  final int schemaVersion;
  final DateTime createdAt;

  /// Rows per table (ledger tables, `kv`, `rules`, `blobs`, `messages`).
  final Map<String, int> counts;

  /// SHA-256 (hex) of each table's canonical dump ([tableHash]).
  final Map<String, String> hashes;
  final bool includesMessages;

  /// The install that made it (a random id the app keeps on the phone):
  /// a restore onto another install moves the backup's `sms:<id>` message
  /// ids past that phone's capture queue. Null: unknown (treated as another
  /// install).
  final String? installId;

  /// The app's settings schema (`Prefs.version`) when it was made: a later
  /// one is refused ([BackupTooNew]), as this build may misread its settings.
  final int settingsVersion;

  /// What the phone that made it said about itself (words such as `lock`:
  /// its app lock was on). Never restored; a restore may mention them.
  final Set<String> hints;

  /// The phone's backup counter when it was made (one more for each
  /// backup written): which of two backups is newer, whatever the clock
  /// said. 0: unknown.
  final int sequence;

  int count(String table) => counts[table] ?? 0;
}

/// Writes a backup of the ledger at [ledgerPath] (opened with its raw
/// [ledgerHexKey]; other engines may be using it: one read transaction
/// gives a consistent copy) and [kv], [rules] and [messages] to [outPath],
/// keyed by [passphrase]. With [blobDirectory], the files of the blobs a
/// payment uses go in too (`blobs`: the encrypted bytes as stored; a file
/// missing on the phone is left out). Replaces a file at [outPath]. Checks the result
/// (`integrity_check`) before returning its meta. Throws [ArgumentError] on a
/// passphrase shorter than [minPassphraseLength], [StateError] without
/// cipher support (never writes a plaintext backup).
BackupMeta writeBackup({
  required String ledgerPath,
  required String ledgerHexKey,
  required String outPath,
  required String passphrase,
  required Map<String, String> kv,
  List<BackupRule> rules = const [],
  List<BackupMessage>? messages,
  required String appVersion,
  required DateTime now,
  String? installId,
  int settingsVersion = 0,
  Set<String> hints = const {},
  int sequence = 0,
  String? blobDirectory,
}) {
  if (sequence < 0) throw ArgumentError('bad sequence');
  if (hints.any((h) => !_hint.hasMatch(h))) throw ArgumentError('bad hint');
  if (passphraseRefused(passphrase) case final why?) throw ArgumentError('passphrase refused: $why');
  if (!_hexKey.hasMatch(ledgerHexKey)) throw ArgumentError('ledger key must be 64 lowercase hex characters');
  if (!File(ledgerPath).existsSync()) throw StateError('no ledger file');
  _deleteDb(outPath);
  final db = sqlite3.open(outPath);
  var ok = false;
  try {
    _keyWithPassphrase(db, _passphraseBytes(passphrase));
    db.execute('PRAGMA temp_store = MEMORY');
    db.execute('PRAGMA busy_timeout = 5000');
    db.execute('ATTACH DATABASE ? AS src KEY ?', [ledgerPath, "x'$ledgerHexKey'"]);
    db.execute('BEGIN');
    final schema = db.select('PRAGMA src.user_version').first.values.first as int;
    final tables = [
      for (final r in db.select(
        "SELECT name, sql FROM src.sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
      ))
        (r['name'] as String, r['sql'] as String),
    ];
    for (final (name, sql) in tables) {
      if (backupTables.contains(name)) throw StateError('ledger table named like a backup table');
      db.execute(sql);
      db.execute('INSERT INTO main.${_q(name)} SELECT * FROM src.${_q(name)}');
    }
    // Indexes, then triggers and views (after the rows, so no trigger fires
    // on the copy).
    for (final r in db.select(_schemaObjects('src'))) {
      db.execute(r['sql'] as String);
    }
    _copySequence(db, from: 'src', to: 'main');
    db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    db.execute('CREATE TABLE kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    db.execute('CREATE TABLE rules (id TEXT PRIMARY KEY, json TEXT NOT NULL)');
    // Receipts (T19): content hash, the file's encrypted bytes.
    db.execute('CREATE TABLE blobs (hash TEXT PRIMARY KEY, size INTEGER NOT NULL, bytes BLOB NOT NULL)');
    if (blobDirectory != null && tables.any((t) => t.$1 == 'blob_files') && tables.any((t) => t.$1 == 'attachments')) {
      final insert = db.prepare('INSERT INTO blobs (hash, size, bytes) VALUES (?, ?, ?)');
      for (final r in db.select(
        'SELECT hash, key FROM src.blob_files b WHERE EXISTS (SELECT 1 FROM src.attachments a '
        'WHERE a.blob_hash = b.hash AND a.removed_at IS NULL) ORDER BY hash',
      )) {
        final file = File('$blobDirectory/${blobFileName(r['hash'] as String, r['key'] as String)}');
        if (!file.existsSync()) continue;
        final bytes = file.readAsBytesSync();
        insert.execute([r['hash'], bytes.length, bytes]);
      }
      insert.close();
    }
    final kvInsert = db.prepare('INSERT INTO kv (key, value) VALUES (?, ?)');
    for (final e in kv.entries) {
      kvInsert.execute([e.key, e.value]);
    }
    kvInsert.close();
    final ruleInsert = db.prepare('INSERT OR REPLACE INTO rules (id, json) VALUES (?, ?)');
    for (final r in rules) {
      ruleInsert.execute([r.id, r.json]);
    }
    ruleInsert.close();
    if (messages != null) {
      db.execute(
        'CREATE TABLE messages (id INTEGER PRIMARY KEY, source TEXT NOT NULL, sender TEXT NOT NULL, '
        'body TEXT NOT NULL, sent_at INTEGER NOT NULL, received_at INTEGER NOT NULL, status TEXT NOT NULL, '
        'result TEXT)',
      );
      final insert = db.prepare(
        'INSERT OR REPLACE INTO messages (id, source, sender, body, sent_at, received_at, status, result) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      );
      for (final m in messages) {
        insert.execute([m.id, m.source, m.sender, m.body, m.sentAt, m.receivedAt, m.status, m.resultJson]);
      }
      insert.close();
    }
    final hashed = [for (final (name, _) in tables) name, 'kv', 'rules', 'blobs', if (messages != null) 'messages'];
    final meta = BackupMeta(
      format: backupFormat,
      appVersion: appVersion,
      schemaVersion: schema,
      createdAt: now,
      counts: {for (final t in hashed) t: _count(db, 'main', t)},
      hashes: {for (final t in hashed) t: tableHash(db, t)},
      includesMessages: messages != null,
      installId: installId,
      settingsVersion: settingsVersion,
      hints: hints,
      sequence: sequence,
    );
    final metaInsert = db.prepare('INSERT INTO meta (key, value) VALUES (?, ?)');
    for (final e in _metaRows(meta).entries) {
      metaInsert.execute([e.key, e.value]);
    }
    metaInsert.close();
    db.execute('COMMIT');
    db.execute('DETACH DATABASE src');
    _integrity(db);
    ok = true;
    return meta;
  } finally {
    // Closing rolls back an open transaction; a half-written file goes.
    db.close();
    if (!ok) _deleteDb(outPath);
  }
}

/// An open backup file: what it says about itself ([meta]), a check that
/// it is whole and unchanged ([verify]), its records, and the ledger copy
/// for a restore ([restoreLedger]). [close] when done.
final class BackupReader {
  BackupReader._(this._db, this._path, this._key, this.meta);

  final Database _db;
  final String _path;

  /// The passphrase's bytes (for the restore's ATTACH); never logged.
  final Uint8List _key;
  final BackupMeta meta;

  /// Opens [path] with [passphrase] and reads its meta. Throws
  /// [WrongPassphrase], [BackupDamaged] (truncated, not a backup) or
  /// [BackupTooNew] (a format after [backupFormat], or a ledger schema after
  /// [currentSchema]). Takes a moment: the passphrase goes through
  /// SQLCipher's key derivation (run it off the UI isolate).
  static BackupReader open(
    String path,
    String passphrase, {
    required int currentSchema,
    int currentSettingsVersion = 1 << 30,
  }) {
    // Never one a backup could have been made with (and a raw-key shape
    // would skip the key derivation).
    if (passphraseRefused(passphrase) != null) throw const WrongPassphrase();
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() < 1024) throw const BackupDamaged('too short');
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    final key = _passphraseBytes(passphrase);
    try {
      _keyWithPassphrase(db, key);
      // Sorting and checks stay in memory, whatever the build's default:
      // nothing decrypted is ever written to a temporary file.
      db.execute('PRAGMA temp_store = MEMORY');
      try {
        db.select('SELECT count(*) FROM sqlite_master');
      } on SqliteException catch (e) {
        // 26: not a database (the key does not decrypt page 1).
        if (e.resultCode == 26) throw const WrongPassphrase();
        throw const BackupDamaged('unreadable');
      }
      final meta = _readMeta(db);
      if (meta.format > backupFormat ||
          meta.schemaVersion > currentSchema ||
          meta.settingsVersion > currentSettingsVersion) {
        throw BackupTooNew(format: meta.format, schema: meta.schemaVersion);
      }
      return BackupReader._(db, path, key, meta);
    } on Object {
      db.close();
      rethrow;
    }
  }

  /// Checks the file is whole and unchanged: `integrity_check`, then each
  /// table in [BackupMeta.hashes] against its row count and hash. Throws
  /// [BackupDamaged].
  void verify() {
    try {
      _integrity(_db);
      final present = {
        for (final r in _db.select("SELECT name FROM sqlite_master WHERE type = 'table'")) r['name'] as String,
      };
      for (final e in meta.hashes.entries) {
        if (!present.contains(e.key)) throw BackupDamaged('missing ${e.key}');
        if (_count(_db, 'main', e.key) != meta.count(e.key)) throw BackupDamaged('count ${e.key}');
        if (tableHash(_db, e.key) != e.value) throw BackupDamaged('hash ${e.key}');
      }
      for (final t in ['kv', 'rules', 'blobs']) {
        if (!meta.hashes.containsKey(t)) throw BackupDamaged('unhashed $t');
      }
    } on SqliteException {
      throw const BackupDamaged('unreadable');
    }
  }

  /// The ledger tables in the backup (every table but [backupTables]).
  List<String> get ledgerTables => [
    for (final r in _db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
    ))
      if (!backupTables.contains(r['name'])) r['name'] as String,
  ];

  Map<String, String> kv() => {
    for (final r in _db.select('SELECT key, value FROM kv ORDER BY key')) r['key'] as String: r['value'] as String,
  };

  List<BackupRule> rules() => [
    for (final r in _db.select('SELECT id, json FROM rules ORDER BY id'))
      BackupRule(r['id'] as String, r['json'] as String),
  ];

  /// The messages, or null when the backup was made without them.
  List<BackupMessage>? messages() {
    if (!meta.includesMessages) return null;
    return [
      for (final r in _db.select(
        'SELECT id, source, sender, body, sent_at, received_at, status, result FROM messages ORDER BY id',
      ))
        BackupMessage(
          id: r['id'] as int,
          source: r['source'] as String,
          sender: r['sender'] as String,
          body: r['body'] as String,
          sentAt: r['sent_at'] as int,
          receivedAt: r['received_at'] as int,
          status: r['status'] as String,
          resultJson: r['result'] as String?,
        ),
    ];
  }

  /// The highest capture-queue id the ledger names (`sms:<id>` in
  /// observations and evidence) or a message has; 0 when none. A restore
  /// keeps the queue's next ids above it, so a new SMS never takes the id
  /// of one the restored ledger already knows.
  int maxSmsEventId() {
    var max = 0;
    final tables = ledgerTables.toSet();
    for (final t in ['observations', 'evidence', 'user_decisions']) {
      if (!tables.contains(t)) continue;
      final r = _db.select(
        "SELECT max(CAST(substr(message_id, 5) AS INTEGER)) AS m FROM ${_q(t)} WHERE message_id LIKE 'sms:%'",
      );
      final m = r.first['m'];
      if (m is int && m > max) max = m;
    }
    if (meta.includesMessages) {
      final m = _db.select('SELECT max(id) AS m FROM messages').first['m'];
      if (m is int && m > max) max = m;
    }
    return max;
  }

  /// Writes the backed-up ledger to a new file at [path], encrypted with
  /// the raw [hexKey] (SQLCipher 4, as `prepareLedgerConnection` opens
  /// it), at the backup's schema version (`user_version`): opening it with
  /// the app's `LedgerDatabase` then migrates it to the current schema.
  /// [smsOffset] moves every `sms:<n>` message id (each table's
  /// `message_id`) to `sms:<n + smsOffset>`: a backup from another install
  /// names messages of that phone's queue, which this phone's queue uses
  /// for others. Refuses a [path] that exists (never overwrites a file: the
  /// caller picks a new name for each attempt). Checks the copy
  /// (`integrity_check`, row counts); a failed copy is deleted. Never
  /// touches any other file.
  void restoreLedger(String path, {required String hexKey, int smsOffset = 0}) {
    if (!_hexKey.hasMatch(hexKey)) throw ArgumentError('ledger key must be 64 lowercase hex characters');
    if (smsOffset < 0) throw ArgumentError('negative offset');
    for (final p in [path, '$path-journal', '$path-wal', '$path-shm']) {
      if (File(p).existsSync()) throw StateError('a file is already there');
    }
    final tables = ledgerTables;
    final out = sqlite3.open(path);
    var ok = false;
    try {
      _cipher(out);
      out.execute('PRAGMA key = "x\'$hexKey\'"');
      out.execute('PRAGMA temp_store = MEMORY');
      out.execute('ATTACH DATABASE ? AS src KEY ?', [_path, _key]);
      out.execute('BEGIN');
      for (final t in tables) {
        final sql = out.select("SELECT sql FROM src.sqlite_master WHERE type = 'table' AND name = ?", [t]).first;
        out.execute(sql['sql'] as String);
        out.execute('INSERT INTO main.${_q(t)} SELECT * FROM src.${_q(t)}');
      }
      if (smsOffset > 0) _moveSmsIds(out, tables, smsOffset);
      for (final r in out.select(_schemaObjects('src'))) {
        if (r['type'] == 'view' || tables.contains(r['tbl_name'])) out.execute(r['sql'] as String);
      }
      _copySequence(out, from: 'src', to: 'main');
      out.execute('PRAGMA main.user_version = ${meta.schemaVersion}');
      out.execute('COMMIT');
      for (final t in tables) {
        if (_count(out, 'main', t) != meta.count(t)) throw BackupDamaged('restored count $t');
      }
      out.execute('DETACH DATABASE src');
      _integrity(out);
      ok = true;
    } finally {
      out.close();
      if (!ok) _deleteDb(path);
    }
  }

  /// Writes the backup's blob files (receipts) into [directory] (the
  /// phone's blob directory), before its ledger is switched in. A file of
  /// the same name already there is the same content under the same key
  /// ([blobFileName]): kept, its time renewed so the clean-up's orphan
  /// sweep leaves it until the restored ledger names it. Each file is
  /// written beside its place, checked (it decrypts with its row's key to
  /// its hash) and renamed in, so a run cut off is run again. A blob that
  /// does not check out is left out. Idempotent.
  ({int written, int kept, int damaged}) restoreBlobs(String directory, {DateTime? now}) {
    var written = 0;
    var kept = 0;
    var damaged = 0;
    if (!ledgerTables.contains('blob_files') || meta.count('blobs') == 0) {
      return (written: 0, kept: 0, damaged: 0);
    }
    Directory(directory).createSync(recursive: true);
    final statement = _db.prepare(
      'SELECT b.hash AS hash, f.key AS key, b.bytes AS bytes FROM blobs b JOIN blob_files f ON f.hash = b.hash '
      'ORDER BY b.hash',
    );
    try {
      final cursor = statement.selectCursor();
      while (cursor.moveNext()) {
        final row = cursor.current;
        final hash = row['hash'] as String;
        final key = row['key'] as String;
        final bytes = row['bytes'] as Uint8List;
        final String path;
        try {
          path = '$directory/${blobFileName(hash, key)}';
        } on ArgumentError {
          damaged++;
          continue;
        }
        final file = File(path);
        if (file.existsSync()) {
          file.setLastModifiedSync(now ?? DateTime.now());
          kept++;
          continue;
        }
        final part = File('$path.part');
        try {
          part.writeAsBytesSync(bytes, flush: true);
          readBlobFile(part.path, key, hash: hash);
          part.renameSync(path);
          written++;
        } on BlobUnreadable {
          if (part.existsSync()) part.deleteSync();
          damaged++;
        }
      }
    } finally {
      statement.close();
    }
    // The renames made durable before the ledger that names them is switched in.
    if (written > 0) syncDirectory(directory);
    return (written: written, kept: kept, damaged: damaged);
  }

  void close() => _db.close();
}

/// Every `sms:<n>` in [tables]' `message_id` columns becomes
/// `sms:<n + offset>`, in two passes (through `sms~`), so a moved id never
/// meets one not moved yet in a primary key.
void _moveSmsIds(Database db, List<String> tables, int offset) {
  for (final t in tables) {
    final hasColumn = db.select("SELECT 1 FROM pragma_table_info(?) WHERE name = 'message_id'", [t]).isNotEmpty;
    if (!hasColumn) continue;
    db.execute(
      "UPDATE main.${_q(t)} SET message_id = 'sms~' || (CAST(substr(message_id, 5) AS INTEGER) + ?) "
      "WHERE message_id GLOB 'sms:[0-9]*'",
      [offset],
    );
    db.execute("UPDATE main.${_q(t)} SET message_id = 'sms:' || substr(message_id, 5) WHERE message_id GLOB 'sms~*'");
  }
}

/// Indexes, triggers and views of schema [schema], in that order (each
/// table they name must exist first).
String _schemaObjects(String schema) =>
    "SELECT sql, tbl_name, type FROM $schema.sqlite_master WHERE type IN ('index', 'trigger', 'view') "
    "AND sql IS NOT NULL AND name NOT LIKE 'sqlite_%' "
    "ORDER BY CASE type WHEN 'index' THEN 0 WHEN 'view' THEN 1 ELSE 2 END, name";

/// SHA-256 (hex) of a file's bytes (what was written to a backup place is
/// read back and compared).
String fileSha256(String path) => sha256.convert(File(path).readAsBytesSync()).toString();

/// SHA-256 (hex) of table [table]'s canonical dump in [db]: every row, its
/// columns in table order, as a JSON array (blobs as `{"b": base64}`), one
/// per line, rows sorted by every column. The same rows give the same hash
/// whatever order they were written in.
String tableHash(Database db, String table) {
  final columns = [
    for (final r in db.select('SELECT name FROM pragma_table_info(?)', [table])) r['name'] as String,
  ];
  if (columns.isEmpty) throw StateError('no such table');
  final order = [for (var i = 1; i <= columns.length; i++) '$i'].join(', ');
  final digest = _Digest();
  final sink = sha256.startChunkedConversion(digest);
  final statement = db.prepare('SELECT ${columns.map(_q).join(', ')} FROM ${_q(table)} ORDER BY $order');
  final cursor = statement.selectCursor();
  while (cursor.moveNext()) {
    final row = cursor.current;
    final line = jsonEncode([
      for (final c in columns)
        switch (row[c]) {
          final Uint8List b => {'b': base64Encode(b)},
          final v => v,
        },
    ]);
    sink.add(utf8.encode('$line\n'));
  }
  statement.close();
  sink.close();
  return digest.value.toString();
}

final class _Digest implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

final _hexKey = RegExp(r'^[0-9a-f]{64}$');

String _q(String name) => '"${name.replaceAll('"', '""')}"';

int _count(Database db, String schema, String table) =>
    db.select('SELECT count(*) AS n FROM $schema.${_q(table)}').first['n'] as int;

void _cipher(Database db) {
  if (db.select('PRAGMA cipher').isEmpty) {
    throw StateError('SQLite without cipher support: refusing to write or read a backup unencrypted');
  }
  db.execute("PRAGMA cipher = 'sqlcipher'");
  db.execute('PRAGMA legacy = 4');
}

Uint8List _passphraseBytes(String passphrase) => Uint8List.fromList(utf8.encode(passphrase));

/// SQLCipher 4 keyed by a passphrase's UTF-8 [bytes] through its key
/// derivation (in hex, so nothing the owner typed is quoted into SQL).
/// `ATTACH … KEY <the same bytes>` opens it the same way.
void _keyWithPassphrase(Database db, Uint8List bytes) {
  _cipher(db);
  db.execute("PRAGMA hexkey = '${_hex(bytes)}'");
}

String _hex(List<int> bytes) => [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

/// Carries AUTOINCREMENT counters over (a counter above the highest id
/// left after deletes keeps ids from being reused).
void _copySequence(Database db, {required String from, required String to}) {
  final has = db.select("SELECT 1 FROM $from.sqlite_master WHERE name = 'sqlite_sequence'").isNotEmpty;
  if (!has) return;
  for (final r in db.select('SELECT name, seq FROM $from.sqlite_sequence')) {
    final updated = db.select('SELECT 1 FROM $to.sqlite_sequence WHERE name = ?', [r['name']]).isNotEmpty;
    if (updated) {
      db.execute('UPDATE $to.sqlite_sequence SET seq = max(seq, ?) WHERE name = ?', [r['seq'], r['name']]);
    } else {
      db.execute('INSERT INTO $to.sqlite_sequence (name, seq) VALUES (?, ?)', [r['name'], r['seq']]);
    }
  }
}

void _integrity(Database db) {
  final r = db.select('PRAGMA integrity_check');
  if (r.length != 1 || r.first.values.first != 'ok') throw const BackupDamaged('integrity');
}

Map<String, String> _metaRows(BackupMeta m) => {
  'format': '${m.format}',
  'appVersion': m.appVersion,
  'schemaVersion': '${m.schemaVersion}',
  'createdAt': '${m.createdAt.millisecondsSinceEpoch}',
  'counts': jsonEncode(m.counts),
  'hashes': jsonEncode(m.hashes),
  'messages': m.includesMessages ? '1' : '0',
  'installId': ?m.installId,
  'settingsVersion': '${m.settingsVersion}',
  if (m.hints.isNotEmpty) 'hints': (m.hints.toList()..sort()).join(','),
  if (m.sequence > 0) 'sequence': '${m.sequence}',
};

BackupMeta _readMeta(Database db) {
  try {
    final rows = {for (final r in db.select('SELECT key, value FROM meta')) r['key'] as String: r['value'] as String};
    int number(String k) => int.parse(rows[k] ?? (throw const BackupDamaged('meta')));
    Map<String, Object?> object(String k) =>
        jsonDecode(rows[k] ?? (throw const BackupDamaged('meta'))) as Map<String, Object?>;
    return BackupMeta(
      format: number('format'),
      appVersion: rows['appVersion'] ?? '',
      schemaVersion: number('schemaVersion'),
      createdAt: DateTime.fromMillisecondsSinceEpoch(number('createdAt')),
      counts: {for (final e in object('counts').entries) e.key: e.value as int},
      hashes: {for (final e in object('hashes').entries) e.key: e.value as String},
      includesMessages: rows['messages'] == '1',
      installId: rows['installId'],
      settingsVersion: int.tryParse(rows['settingsVersion'] ?? '') ?? 0,
      hints: {
        for (final h in (rows['hints'] ?? '').split(','))
          if (_hint.hasMatch(h)) h,
      },
      sequence: switch (int.tryParse(rows['sequence'] ?? '')) {
        final int n when n > 0 => n,
        _ => 0,
      },
    );
  } on BackupException {
    rethrow;
  } on Object {
    // No meta table, or one this build cannot read: not a backup.
    throw const BackupDamaged('meta');
  }
}

/// Deletes [path] and its journal files (a partial write, an old copy).
void _deleteDb(String path) {
  for (final p in [path, '$path-journal', '$path-wal', '$path-shm']) {
    final f = File(p);
    if (f.existsSync()) f.deleteSync();
  }
}
